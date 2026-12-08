# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # A client allowed to read position events receives only public position facts
    # issued by Signal, never a general feed of Prism records. Which client that is
    # lives in the database (the capability it was given), not here. The cursor
    # belongs to the consumer.
    class ReadPositionEvents
      KIND = "exchange.position".freeze
      ORIGIN = "prism-signal".freeze
      EVENTS = %w[issued superseded resolved].freeze
      MAX_LIMIT = 10
      # Changes looked at per call. Other records share the change order, so a page is filled from
      # up to this many of them; `limit` bounds the events returned, not the changes scanned.
      SCAN = 100
      MAX_CURSOR = (2**63) - 1

      def initialize(state:)
        @state = state
      end

      def call(context:, document:)
        unless context.allows_capability?(Domain::Capabilities::POSITION_EVENTS_READ)
          raise AuthorisationError.new("hub.position_events.denied", "position events are unavailable for this client")
        end
        unless document.is_a?(Hash) && (document.keys - %w[after limit]).empty?
          invalid!
        end
        after = document.fetch("after", 0)
        limit = document.fetch("limit", MAX_LIMIT)
        invalid! unless after.is_a?(Integer) && after.between?(0, MAX_CURSOR) && limit.is_a?(Integer) && limit.between?(1, MAX_LIMIT)

        entries = @state.changes(after: after, limit: SCAN)
        unavailable! unless entries.is_a?(Array) && entries.size <= SCAN
        cursor = after
        events = []
        full = false
        entries.each do |entry|
          # The cursor stops at the last change this page accounts for, so a full page leaves the rest unread.
          break full = true if events.size == limit

          unavailable! unless entry.is_a?(Hash) && entry["seq"].is_a?(Integer) && entry["seq"] > cursor
          cursor = entry.fetch("seq")
          next unless entry["kind"] == KIND && EVENTS.include?(entry["event"])

          unavailable! unless entry["id"].is_a?(Integer) && entry["id"].positive? && entry["number"].is_a?(Integer) && entry["number"].positive?
          event = project(entry, @state.read_version(id: entry.fetch("id"), number: entry.fetch("number")))
          events << event if event
        end
        {"events" => events, "next_after" => cursor, "more" => full || entries.size == SCAN}
      rescue StateRefusal, KeyError
        unavailable!
      end

      private

      def project(entry, answer)
        unavailable! unless answer.is_a?(Hash) && answer["kind"] == KIND && answer["id"] == entry["id"]
        return unless answer["issued_by"] == ORIGIN

        version = answer["version"]
        unavailable! unless version.is_a?(Hash) && version["number"] == entry["number"] && version["event"] == entry["event"]
        return unless version["by"] == ORIGIN

        body = version["body"]
        unavailable! unless body.is_a?(Hash) && body["venue"] == "OKX"
        {"seq" => entry.fetch("seq"), "record_id" => entry.fetch("id"), "subject" => answer.fetch("subject"),
         "number" => version.fetch("number"), "event" => version.fetch("event"), "body" => body}
      end

      def invalid!
        raise InputError.new("hub.position_events.request.invalid", "after and limit must be bounded integer cursors")
      end

      def unavailable!
        raise StateUnavailableError.new("hub.position_events.unavailable", "the position feed cannot be read consistently")
      end
    end
  end
end
