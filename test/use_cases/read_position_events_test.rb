# © 2026 aiaiaiai · aiaiaiai.org

require_relative "../test_helper"

class ReadPositionEventsTest < Minitest::Test
  CAP = PrismHub::Domain::Capabilities::POSITION_EVENTS_READ

  class State
    attr_accessor :entries, :versions
    attr_reader :reads

    def initialize
      @reads = []
      @entries = []
      @versions = {}
    end

    def changes(after:, limit:)
      @reads << [after, limit]
      @entries
    end

    def read_version(id:, number:)
      @reads << [id, number]
      @versions.fetch([id, number])
    end
  end

  def setup
    @state = State.new
    @reader = PrismHub::UseCases::ReadPositionEvents.new(state: @state)
  end

  def context(id = "market", capabilities = [CAP])
    PrismHub::Domain::AuthorisationContext.new(principal_id: id, capabilities: capabilities, allowed_channel_ids: [])
  end

  def entry(seq, kind: "exchange.position", event: "issued", id: 4, number: 1)
    {"seq" => seq, "id" => id, "kind" => kind, "number" => number, "event" => event}
  end

  def version(number: 1, event: "issued", issuer: "prism-signal", by: issuer, body: {"venue" => "OKX", "size" => "1"})
    {"id" => 4, "kind" => "exchange.position", "subject" => "okx/trader/12", "issued_by" => issuer,
     "version" => {"number" => number, "event" => event, "by" => by, "body" => body}}
  end

  def test_exact_versions_in_order_and_unrelated_entries_advance_the_cursor
    @state.entries = [entry(5), entry(6, kind: "private.message"), entry(7, event: "superseded", number: 2)]
    @state.versions = {[4, 1] => version, [4, 2] => version(number: 2, event: "superseded", body: {"venue" => "OKX", "size" => "2"})}
    page = @reader.call(context: context, document: {"after" => 4, "limit" => 3})
    assert_equal [[4, 100], [4, 1], [4, 2]], @state.reads
    assert_equal 7, page.fetch("next_after")
    refute page.fetch("more"), "three changes scanned of up to a hundred: nothing is left"
    assert_equal [5, 7], page.fetch("events").map { |item| item.fetch("seq") }
    assert_equal %w[1 2], page.fetch("events").map { |item| item.dig("body", "size") }
  end

  def test_only_signal_records_are_exposed
    @state.entries = [entry(1), entry(2, kind: "private.message")]
    @state.versions = {[4, 1] => version(issuer: "client-other")}
    page = @reader.call(context: context, document: {})
    assert_empty page.fetch("events")
    assert_equal 2, page.fetch("next_after")
    refute page.fetch("more")
  end

  def test_inconsistent_version_fails_the_page
    @state.entries = [entry(1)]
    @state.versions = {[4, 1] => version(number: 2)}
    assert_raises(PrismHub::StateUnavailableError) { @reader.call(context: context, document: {}) }
  end

  def test_a_full_page_stops_the_cursor_at_its_last_event_and_reads_nothing_beyond
    @state.entries = [entry(5), entry(6, kind: "private.message"), entry(7, event: "superseded", number: 2), entry(8, number: 3)]
    @state.versions = {[4, 1] => version, [4, 2] => version(number: 2, event: "superseded")}
    page = @reader.call(context: context, document: {"after" => 4, "limit" => 2})
    assert_equal [5, 7], page.fetch("events").map { |item| item.fetch("seq") }
    assert_equal 7, page.fetch("next_after")
    assert page.fetch("more")
    refute_includes @state.reads, [4, 3]
  end

  def test_the_capability_decides_not_the_clients_name
    @state.entries = []
    assert_empty @reader.call(context: context("any-registered-client"), document: {}).fetch("events")
    @state.reads.clear
  end

  def test_unauthorized_or_invalid_request_never_reads_state
    assert_raises(PrismHub::AuthorisationError) { @reader.call(context: context("market", []), document: {}) }
    assert_raises(PrismHub::InputError) { @reader.call(context: context, document: {"after" => -1}) }
    assert_raises(PrismHub::InputError) { @reader.call(context: context, document: {"limit" => 11}) }
    assert_empty @state.reads
  end
end
