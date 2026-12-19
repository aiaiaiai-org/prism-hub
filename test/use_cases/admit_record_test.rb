# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class AdmitRecordTest < Minitest::Test
  WRITE = [PrismHub::Domain::Capabilities::RECORDS_WRITE].freeze

  class FakeState < PrismHub::Ports::StateGateway
    attr_reader :calls
    attr_accessor :found

    def initialize
      @calls = []
      @found = nil
    end

    def issue(**arguments)
      @calls << [:issue, arguments]
      {"id" => 1, "record" => {"kind" => arguments[:kind], "subject" => arguments[:subject], "versions" => [{"by" => arguments[:by]}]},
       "current" => {"version" => 1, "status" => "open", "offers" => arguments[:offers]}}
    end

    def find(kind:, subject:)
      @calls << [:find, {kind: kind, subject: subject}]
      @found
    end

    def append(**arguments)
      @calls << [:append, arguments]
      {"id" => arguments[:id], "version" => {"number" => arguments[:expected] + 1}}
    end
  end

  def context(principal_id = "5a1f0d9e-0000-4000-8000-00000000abcd", capabilities = WRITE)
    PrismHub::Domain::AuthorisationContext.new(principal_id: principal_id, capabilities: capabilities, allowed_channel_ids: [])
  end

  def setup
    @state = FakeState.new
    @admit = PrismHub::UseCases::AdmitRecord.new(state: @state)
    @by = "client-5a1f0d9e-0000-4000-8000-00000000abcd"
  end

  def issue_document(extra = {})
    {"kind" => "example.position", "subject" => "t-1/p-7", "body" => {"side" => "long"}, "keys" => ["t-1"],
     "offers" => [{"id" => "follow"}]}.merge(extra)
  end

  def test_an_issued_record_is_stamped_with_who_brought_it_and_the_caller_cannot_choose
    view = @admit.issue(context: context, document: issue_document)

    assert_equal [:issue, {kind: "example.position", subject: "t-1/p-7", by: @by, body: {"side" => "long"}, keys: ["t-1"], offers: [{"id" => "follow"}]}], @state.calls.first
    assert_equal({"kind" => "example.position", "subject" => "t-1/p-7", "version" => 1, "status" => "open", "offers" => [{"id" => "follow"}]}, view)
    assert_raises(PrismHub::InputError) { @admit.issue(context: context, document: issue_document("by" => "client-someone-else")) }
    assert_equal 1, @state.calls.size
  end

  def test_without_the_capability_or_a_nameable_principal_nothing_reaches_the_state
    other = PrismHub::Domain::Capabilities::ACTORS_RESOLVE
    assert_equal "hub.records.denied", assert_raises(PrismHub::AuthorisationError) { @admit.issue(context: context("x", [other]), document: issue_document) }.code
    assert_equal "hub.records.denied", assert_raises(PrismHub::AuthorisationError) { @admit.issue(context: context("Market:Bot"), document: issue_document) }.code
    assert_empty @state.calls
  end

  def test_missing_or_extra_fields_are_refused_before_the_state_is_asked
    assert_raises(PrismHub::InputError) { @admit.issue(context: context, document: issue_document.reject { |key, _| key == "body" }) }
    assert_raises(PrismHub::InputError) { @admit.issue(context: context, document: "text") }
    assert_empty @state.calls
  end

  def revise_document(extra = {})
    {"kind" => "example.position", "subject" => "t-1/p-7", "expected" => 1, "event" => "resolved"}.merge(extra)
  end

  def found_by(by)
    {"id" => 9, "record" => {"versions" => [{"by" => by}]}}
  end

  def test_a_client_revises_only_what_it_issued_and_only_with_its_own_kinds_of_event
    @state.found = found_by(@by)
    view = @admit.revise(context: context, document: revise_document("body" => {"side" => "long", "size" => 2}))

    assert_equal({"kind" => "example.position", "subject" => "t-1/p-7", "version" => 2}, view)
    assert_equal [:append, {id: 9, expected: 1, event: "resolved", by: @by, change: {"body" => {"side" => "long", "size" => 2}}}], @state.calls.last
    %w[acted issued bogus].each do |event|
      assert_equal "hub.records.event.invalid", assert_raises(PrismHub::InputError) { @admit.revise(context: context, document: revise_document("event" => event)) }.code
    end
  end

  def test_another_clients_record_is_not_found_and_so_is_a_missing_one
    @state.found = found_by("client-another")
    error = assert_raises(PrismHub::StateRefusal) { @admit.revise(context: context, document: revise_document) }
    assert_equal ["not_found", 404], [error.code, error.status]
    @state.found = nil
    assert_equal 404, assert_raises(PrismHub::StateRefusal) { @admit.revise(context: context, document: revise_document) }.status
    refute(@state.calls.any? { |name, _| name == :append })
  end

  def test_the_hubs_own_kinds_are_closed_to_clients
    issue = {"kind" => "exchange.position", "subject" => "okx/B43249AE7107E26C/12", "body" => {}}
    revise = {"kind" => "exchange.position", "subject" => "okx/B43249AE7107E26C/12", "expected" => 1, "event" => "retracted"}
    error = assert_raises(PrismHub::AuthorisationError) { @admit.issue(context: context, document: issue) }
    assert_equal "hub.records.kind.reserved", error.code
    assert_raises(PrismHub::AuthorisationError) { @admit.revise(context: context, document: revise) }
    assert_empty @state.calls
  end

  def test_a_client_reads_back_where_its_own_record_stands_and_nothing_of_anyone_elses
    @state.found = {"id" => 9, "record" => {"kind" => "example.list", "subject" => "o-1/t-1/f", "versions" => [{"by" => @by}]},
                    "current" => {"version" => 3, "status" => "open", "body" => {"page" => 2}, "keys" => ["t-1"], "offers" => [{"id" => "more"}]}}
    view = @admit.read(context: context, document: {"kind" => "example.list", "subject" => "o-1/t-1/f"})
    assert_equal({"kind" => "example.list", "subject" => "o-1/t-1/f", "version" => 3, "status" => "open", "offers" => [{"id" => "more"}],
                  "body" => {"page" => 2}, "keys" => ["t-1"]}, view)

    @state.found = found_by("client-someone-else")
    refused = assert_raises(PrismHub::StateRefusal) { @admit.read(context: context, document: {"kind" => "example.list", "subject" => "o-1/t-1/f"}) }
    assert_equal [404, "not_found"], [refused.status, refused.code]
    @state.found = nil
    assert_raises(PrismHub::StateRefusal) { @admit.read(context: context, document: {"kind" => "example.list", "subject" => "x"}) }
  end

  def test_reading_needs_the_capability_and_exactly_a_kind_and_a_subject
    calls = @state.calls.size
    other = PrismHub::Domain::Capabilities::ACTORS_RESOLVE
    assert_raises(PrismHub::AuthorisationError) { @admit.read(context: context("x", [other]), document: {"kind" => "a.b", "subject" => "s"}) }
    assert_raises(PrismHub::InputError) { @admit.read(context: context, document: {"kind" => "a.b"}) }
    assert_raises(PrismHub::InputError) { @admit.read(context: context, document: {"kind" => "a.b", "subject" => "s", "body" => {}}) }
    assert_equal calls, @state.calls.size
  end
end
