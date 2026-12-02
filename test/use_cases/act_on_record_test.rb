# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class ActOnRecordTest < Minitest::Test
  WRITE = [PrismHub::Domain::Capabilities::RECORDS_WRITE].freeze

  class FakeState < PrismHub::Ports::StateGateway
    attr_reader :calls
    attr_accessor :found

    def initialize
      @calls = []
    end

    def find(kind:, subject:)
      @calls << [:find, kind, subject]
      @found
    end

    def append(**arguments)
      @calls << [:append, arguments]
      {"id" => arguments[:id], "version" => {"number" => arguments[:expected] + 1}}
    end
  end

  def context(capabilities = WRITE)
    PrismHub::Domain::AuthorisationContext.new(principal_id: "market-bot", capabilities: capabilities, allowed_channel_ids: [])
  end

  def setup
    @state = FakeState.new
    @state.found = {"id" => 9, "record" => {"versions" => [{"by" => "client-market-bot"}]}, "current" => {"version" => 3}}
    @act = PrismHub::UseCases::ActOnRecord.new(state: @state)
  end

  def document(extra = {})
    {"kind" => "example.position", "subject" => "t-1/p-7", "offer" => "follow", "actor" => "owner-ref-1"}.merge(extra)
  end

  def test_taking_an_offer_adds_a_version_that_belongs_to_the_hub_at_the_version_just_read
    view = @act.call(context: context, document: document)

    assert_equal({"kind" => "example.position", "subject" => "t-1/p-7", "version" => 4}, view)
    assert_equal [:append, {id: 9, expected: 3, event: "acted", by: "prism-hub", change: {"action" => {"offer" => "follow", "actor" => "owner-ref-1"}}}], @state.calls.last
  end

  def test_another_clients_or_a_missing_record_is_not_found
    @state.found = {"id" => 9, "record" => {"versions" => [{"by" => "client-someone-else"}]}, "current" => {"version" => 1}}
    assert_equal 404, assert_raises(PrismHub::StateRefusal) { @act.call(context: context, document: document) }.status
    @state.found = nil
    assert_equal 404, assert_raises(PrismHub::StateRefusal) { @act.call(context: context, document: document) }.status
    refute(@state.calls.any? { |name, _| name == :append })
  end

  def test_without_the_capability_or_with_a_malformed_request_nothing_reaches_the_state
    denied = assert_raises(PrismHub::AuthorisationError) { @act.call(context: context([PrismHub::Domain::Capabilities::ACTORS_RESOLVE]), document: document) }
    assert_equal "hub.records.denied", denied.code
    [document("actor" => "has space"), document("offer" => "Follow"), document("by" => "x"), document.reject { |key, _| key == "actor" }, "text"].each do |bad|
      assert_raises(PrismHub::InputError, bad.inspect) { @act.call(context: context, document: bad) }
    end
    assert_empty @state.calls
  end
end
