# © 2026 aiaiaiai · aiaiaiai.org

require_relative "../test_helper"

class ObserveOkxPositionsTest < Minitest::Test
  CODE = "B43249AE7107E26C"

  class State
    attr_reader :records, :events

    def initialize
      @records = {}
      @events = []
    end

    def find(kind:, subject:)
      @records[[kind, subject]]
    end

    def issue(kind:, subject:, by:, body:, keys:, offers:)
      @events << "issued"
      @records[[kind, subject]] = {"id" => @records.size + 1,
                                   "record" => {"versions" => [{"by" => by}]},
                                   "current" => {"status" => "open", "version" => 1, "body" => body, "keys" => keys, "offers" => offers}}
    end

    def append(id:, expected:, event:, by:, change:)
      record = @records.values.find { |item| item.fetch("id") == id }
      current = record.fetch("current")
      raise "stale" unless expected == current.fetch("version")

      @events << event
      current["version"] += 1
      current["body"] = change.fetch("body")
      current["status"] = "resolved" if event == "resolved"
      record
    end
  end

  def setup
    @state = State.new
    @service = PrismHub::UseCases::ObserveOkxPositions.new(state: @state)
  end

  def row(**fields)
    {"uniqueCode" => CODE, "subPosId" => "12", "instId" => "ETH-USDT-SWAP", "posSide" => "long",
     "subPos" => "2", "openTime" => "1796731200000"}.merge(fields.transform_keys(&:to_s))
  end

  def apply(rows, minute: 1, kind: "current", complete: true)
    page = {"schema" => "prism-signal.okx-position-page.v1", "trader" => CODE, "kind" => kind,
            "observed_at" => Time.utc(2026, 12, 8, 12, minute).iso8601, "rows" => rows}
    page[kind == "current" ? "complete" : "older_available"] = kind == "current" && complete
    @service.call(page: page, trader: CODE, kind: kind)
  end

  def test_open_update_close_and_replay
    apply([row])
    apply([row], minute: 2)
    apply([row(subPos: "2.00")], minute: 3)
    apply([row(subPos: "3")], minute: 4)
    apply([row(closeTime: "1796731320000")], minute: 5, kind: "history")
    apply([row(closeTime: "1796731320000")], minute: 5, kind: "history")
    apply([row], minute: 6)

    assert_equal %w[issued superseded resolved], @state.events
    current = @state.records.values.first.fetch("current")
    assert_equal "resolved", current.fetch("status")
    assert_equal "2026-12-08T12:01:00.000000Z", current.dig("body", "first_observed_at")
  end

  def test_absence_and_unrelated_history_never_close_or_create
    apply([row])
    apply([], minute: 2)
    apply([], minute: 3, complete: false)
    apply([row(subPosId: "99", closeTime: "1796731320000")], minute: 4, kind: "history")
    apply([row], minute: 5, kind: "history")

    assert_equal ["issued"], @state.events
  end

  def test_hidden_fields_can_be_revealed_and_remain_known
    apply([row(instId: "", subPos: "", openTime: "")])
    apply([row], minute: 2)
    apply([row(instId: "", subPos: "", openTime: "")], minute: 3)

    assert_equal %w[issued superseded], @state.events
    assert_equal "ETH-USDT-SWAP", @state.records.values.first.dig("current", "body", "instrument")
  end

  def test_malformed_page_cannot_partially_write
    assert_raises(PrismHub::InputError) { apply([row, row(subPosId: "13", uniqueCode: "not-the-trader")]) }
    assert_raises(PrismHub::InputError) { apply([row, row]) }
    assert_raises(PrismHub::InputError) { apply([row(subPos: "NaN")]) }
    assert_empty @state.events
  end

  def test_older_page_cannot_replace_a_newer_version
    apply([row], minute: 2)
    apply([row(subPos: "3")], minute: 4)
    apply([row(subPos: "4")], minute: 3)

    assert_equal %w[issued superseded], @state.events
  end

  def test_an_opening_a_little_after_our_clock_is_skew_not_a_bad_page
    observed_ms = Time.utc(2026, 12, 8, 12, 1).to_i * 1000
    apply([row(openTime: (observed_ms + 5_000).to_s)])
    assert_equal ["issued"], @state.events
    assert_raises(PrismHub::InputError) { apply([row(subPosId: "13", openTime: (observed_ms + 61_000).to_s)], minute: 1) }
  end

  def test_first_sight_records_the_previous_complete_read_only_when_it_is_earlier
    previous = Time.utc(2026, 12, 8, 12, 0)
    page = {"schema" => "prism-signal.okx-position-page.v1", "trader" => CODE, "kind" => "current", "complete" => true,
            "observed_at" => Time.utc(2026, 12, 8, 12, 1).iso8601, "rows" => [row]}
    @service.call(page: page, trader: CODE, kind: "current", previous_complete_at: previous)
    body = @state.records.values.first.dig("current", "body")
    assert_equal "2026-12-08T12:00:00.000000Z", body.fetch("previous_complete_at")

    other = row(subPosId: "13")
    later = page.merge("rows" => [other])
    @service.call(page: later, trader: CODE, kind: "current", previous_complete_at: Time.utc(2026, 12, 8, 12, 1))
    refute @state.records.values.last.dig("current", "body").key?("previous_complete_at")
  end
end
