# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require "bigdecimal"

module PrismHub
  module UseCases
    # A complete or partial public page is evidence, never an instruction to close a
    # missing position. Prism holds the position lifecycle; only the product decides
    # whether a first observation is fresh enough to notify someone.
    class ObserveOkxPositions
      KIND = "exchange.position".freeze
      ORIGIN = "prism-signal".freeze
      SCHEMA = "prism-signal.okx-position-page.v1".freeze
      TRADER = /\A(?:[a-zA-Z0-9]{16}|\d{18})\z/
      ID = /\A\d{1,24}\z/
      DECIMAL = /\A-?\d+(?:\.\d+)?(?:[eE][-+]?\d{1,2})?\z/
      FIELDS = {"instId" => "instrument", "posSide" => "side", "openTime" => "opened_at_ms",
                "openAvgPx" => "open_price", "lever" => "leverage", "subPos" => "size", "margin" => "margin"}.freeze
      DECIMALS = %w[openAvgPx lever subPos margin closeAvgPx].freeze
      # OKX stamps a position with its own clock and the collector stamps the page with ours. A time
      # a little after the read is clock skew, not a bad page; only one beyond this is refused.
      CLOCK_SKEW_MS = 60_000

      def initialize(state:)
        @state = state
      end

      # A caller must serialize observations per trader and keep its cursor until
      # this call succeeds. Already committed rows can safely be replayed.
      def call(page:, trader:, kind:, previous_complete_at: nil)
        invalid! unless trader.is_a?(String) && TRADER.match?(trader) && %w[current history].include?(kind)
        invalid! unless page.is_a?(Hash) && page.values_at("schema", "trader", "kind") == [SCHEMA, trader, kind]
        at = page["observed_at"]
        invalid! unless at.is_a?(String) && at.match?(/Z\z/) && at.length <= 40
        observed_at = Time.iso8601(at)
        rows = page["rows"]
        flag = kind == "current" ? "complete" : "older_available"
        invalid! unless rows.is_a?(Array) && rows.size <= 100 && [true, false].include?(page[flag])
        invalid! if rows.size == 100 && page[flag] != (kind == "history")

        # Validate the entire page before touching Prism. A malformed row is not
        # allowed to turn a successful prefix into a trustworthy observation.
        positions = rows.map { |row| position(row, trader, kind, observed_at) }
        invalid! unless positions.map { |row| row.fetch("position_id") }.uniq.size == positions.size

        positions.filter_map { |position| apply(trader, kind, position, observed_at, previous_complete_at) }
      rescue ArgumentError
        invalid!
      end

      private

      def position(row, trader, kind, observed_at)
        invalid! unless row.is_a?(Hash) && row["uniqueCode"] == trader && row["subPosId"].is_a?(String) && ID.match?(row["subPosId"])
        facts = {"venue" => "OKX", "trader" => trader, "position_id" => row.fetch("subPosId")}
        fields = kind == "history" ? FIELDS.merge("closeTime" => "closed_at_ms", "closeAvgPx" => "close_price") : FIELDS
        fields.each do |source, target|
          value = row[source]
          next if value.nil? || value == ""

          invalid! unless value.is_a?(String) && value.length <= 64
          facts[target] = normalize(source, value, observed_at)
        end
        if kind == "history" && facts["closed_at_ms"]
          invalid! if facts["opened_at_ms"] && facts["closed_at_ms"] < facts["opened_at_ms"]
        end
        facts
      end

      def normalize(field, value, observed_at)
        if DECIMALS.include?(field)
          invalid! unless DECIMAL.match?(value)
          number = BigDecimal(value)
          invalid! if %w[openAvgPx closeAvgPx lever].include?(field) && !number.positive?
          number.to_s("F")
        elsif %w[openTime closeTime].include?(field)
          invalid! unless /\A\d{13}\z/.match?(value) && value.to_i <= (observed_at.to_r * 1000).to_i + CLOCK_SKEW_MS
          value.to_i
        elsif field == "posSide"
          invalid! unless %w[long short net].include?(value)
          value
        else
          invalid! unless /\A[A-Z0-9-]{1,64}\z/.match?(value)
          value
        end
      end

      def apply(trader, kind, facts, at, previous_complete_at)
        subject = "okx/#{trader}/#{facts.fetch("position_id")}"
        record = @state.find(kind: KIND, subject: subject)
        if record.nil?
          # Old historical closes are not new live positions.
          return if kind == "history"

          if previous_complete_at && previous_complete_at < at
            facts = facts.merge("previous_complete_at" => previous_complete_at.utc.iso8601(6))
          end
          return @state.issue(kind: KIND, subject: subject, by: ORIGIN,
            body: facts.merge("first_observed_at" => at.utc.iso8601(6), "observed_at" => at.utc.iso8601(6)),
            keys: ["okx/#{trader}"], offers: [])
        end
        unless record.dig("record", "versions", 0, "by") == ORIGIN
          raise StateRefusal.new("subject_taken", "position record belongs to another origin", status: 409)
        end

        current = record.fetch("current")
        return unless current.fetch("status") == "open"

        previous = current.fetch("body")
        return if at <= Time.iso8601(previous.fetch("observed_at"))
        return if kind == "history" && !facts.key?("closed_at_ms")
        if kind == "history" && previous["opened_at_ms"] && facts.fetch("closed_at_ms") < previous["opened_at_ms"]
          invalid!
        end

        # A concealed field is unknown, not a change. Do not rewrite first sight
        # or produce a new version just because the poll timestamp changed.
        body = previous.merge(facts)
        return if body == previous && kind == "current"

        event = kind == "history" ? "resolved" : "superseded"
        @state.append(id: record.fetch("id"), expected: current.fetch("version"), event: event, by: ORIGIN,
          change: {"body" => body.merge("observed_at" => at.utc.iso8601(6))})
      end

      def invalid!
        raise InputError.new("hub.okx.page.invalid", "unusable OKX position page")
      end
    end
  end
end
