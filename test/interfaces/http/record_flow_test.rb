# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../config/environment"
require_relative "../../test_helper"
require "tmpdir"

# A client brings a record into Prism through the real composition and database; the state service
# is a stand-in on a real Unix socket.
class RecordFlowTest < Minitest::Test
  WRITE = [PrismHub::Domain::Capabilities::RECORDS_WRITE].freeze

  class StandInState
    attr_reader :requests

    def initialize(path)
      @requests = []
      @server = UNIXServer.new(path)
      @thread = Thread.new do
        loop do
          client = @server.accept
          head = +""
          head << client.readpartial(1) until head.end_with?("\r\n\r\n")
          length = head[/content-length: (\d+)/i, 1].to_i
          body = length.zero? ? "" : client.read(length)
          @requests << [head.lines.first.strip, body.empty? ? nil : JSON.parse(body)]
          status, document = answer(@requests.last)
          payload = JSON.generate(document)
          client.write("HTTP/1.1 #{status} X\r\ncontent-length: #{payload.bytesize}\r\n\r\n#{payload}")
          client.close
        end
      rescue IOError, Errno::EBADF
        nil
      end
    end

    def stop
      @server.close
      @thread.join(2)
    end

    private

    def answer((line, body))
      case line
      when %r{\APOST /v1/records HTTP}
        [201, {"id" => 7, "record" => {"kind" => body["kind"], "subject" => body["subject"], "versions" => [{"by" => body["by"]}]},
               "current" => {"version" => 1, "status" => "open", "offers" => body["offers"]}}]
      when %r{\AGET /v1/records\?}
        subject = URI.decode_www_form(line.split(" ")[1].split("?", 2)[1]).to_h["subject"]
        owner = (subject == "mine") ? @owner : "client-somebody-else"
        [200, {"id" => 7, "record" => {"kind" => "example.position", "subject" => subject, "versions" => [{"by" => owner}]},
               "current" => {"version" => 1, "status" => "open", "body" => {"page" => 1}, "keys" => ["t-1"], "offers" => [{"id" => "more"}]}}]
      when %r{\APOST /v1/records/7/versions HTTP}
        [200, {"id" => 7, "version" => {"number" => body["expected"] + 1}}]
      end
    end

    public

    attr_writer :owner
  end

  def setup
    clear_tables
    @dir = Dir.mktmpdir
    @state = StandInState.new(File.join(@dir, "state.sock"))
    @app = PrismHub::Bootstrap.build(env: {"PRISM_STATE_SOCKET" => File.join(@dir, "state.sock")}, logger: Logger.new(StringIO.new))
    @token = credential("market-bot", WRITE)
    @state.owner = "client-market-bot"
  end

  def teardown
    @state.stop
    FileUtils.remove_entry(@dir)
    clear_tables
  end

  def issue_body
    {"kind" => "example.position", "subject" => "t-1/p-7", "body" => {"side" => "long"}, "keys" => ["t-1"], "offers" => [{"id" => "follow"}]}
  end

  def test_a_client_issues_a_record_and_the_hub_stamps_who_brought_it
    response = call("POST", "/api/v1/records", issue_body, @token)

    assert_equal 200, response.status
    assert_equal({"kind" => "example.position", "subject" => "t-1/p-7", "version" => 1, "status" => "open", "offers" => [{"id" => "follow"}]}, body(response))
    sent = @state.requests.first.last
    assert_equal "client-market-bot", sent["by"]
    assert_equal %w[body by keys kind offers subject], sent.keys.sort
  end

  def test_a_client_cannot_forge_who_it_is_nor_issue_without_the_capability
    forged = call("POST", "/api/v1/records", issue_body.merge("by" => "client-other"), @token)
    assert_equal 400, forged.status
    assert_equal "hub.records.request.invalid", body(forged).dig("error", "code")

    denied = call("POST", "/api/v1/records", issue_body, credential("no-grant", [PrismHub::Domain::Capabilities::ACTORS_RESOLVE]))
    assert_equal [403, "hub.records.denied"], [denied.status, body(denied).dig("error", "code")]
    assert_equal 401, call("POST", "/api/v1/records", issue_body, nil).status
    assert_empty @state.requests
  end

  def test_a_client_revises_its_own_record_but_another_clients_is_not_found
    own = call("POST", "/api/v1/records/revise", {"kind" => "example.position", "subject" => "mine", "expected" => 1, "event" => "resolved"}, @token)
    assert_equal 200, own.status
    assert_equal 2, body(own)["version"]

    other = call("POST", "/api/v1/records/revise", {"kind" => "example.position", "subject" => "theirs", "expected" => 1, "event" => "resolved"}, @token)
    assert_equal [404, "hub.records.not_found"], [other.status, body(other).dig("error", "code")]

    taking = call("POST", "/api/v1/records/revise", {"kind" => "example.position", "subject" => "mine", "expected" => 1, "event" => "acted"}, @token)
    assert_equal 422, taking.status
  end

  def test_a_client_reports_that_a_person_took_an_offer_and_the_version_is_the_hubs
    taken = call("POST", "/api/v1/records/act", {"kind" => "example.position", "subject" => "mine", "offer" => "follow", "actor" => "owner-ref-1"}, @token)
    assert_equal [200, 2], [taken.status, body(taken)["version"]]
    sent = @state.requests.last.last
    assert_equal ["prism-hub", "acted", 1, {"offer" => "follow", "actor" => "owner-ref-1"}], [sent["by"], sent["event"], sent["expected"], sent["action"]]

    theirs = call("POST", "/api/v1/records/act", {"kind" => "example.position", "subject" => "theirs", "offer" => "follow", "actor" => "owner-ref-1"}, @token)
    assert_equal [404, "hub.records.not_found"], [theirs.status, body(theirs).dig("error", "code")]
    assert_equal 400, call("POST", "/api/v1/records/act", {"kind" => "example.position", "subject" => "mine", "offer" => "follow"}, @token).status
  end

  def test_a_client_reads_back_its_own_record_but_another_clients_is_not_found
    own = call("POST", "/api/v1/records/read", {"kind" => "example.position", "subject" => "mine"}, @token)
    assert_equal 200, own.status
    assert_equal({"kind" => "example.position", "subject" => "mine", "version" => 1, "status" => "open", "offers" => [{"id" => "more"}],
                  "body" => {"page" => 1}, "keys" => ["t-1"]}, body(own))
    assert_match %r{\AGET /v1/records\?}, @state.requests.last.first

    theirs = call("POST", "/api/v1/records/read", {"kind" => "example.position", "subject" => "theirs"}, @token)
    assert_equal [404, "hub.records.not_found"], [theirs.status, body(theirs).dig("error", "code")]
    assert_equal 400, call("POST", "/api/v1/records/read", {"kind" => "example.position"}, @token).status
  end

  def test_without_the_state_socket_the_routes_do_not_exist_and_an_unreachable_state_is_503
    bare = PrismHub::Bootstrap.build(env: {}, logger: Logger.new(StringIO.new))
    assert_equal 404, call("POST", "/api/v1/records", issue_body, @token, app: bare).status

    gone = PrismHub::Bootstrap.build(env: {"PRISM_STATE_SOCKET" => File.join(@dir, "missing.sock")}, logger: Logger.new(StringIO.new))
    response = call("POST", "/api/v1/records", issue_body, @token, app: gone)
    assert_equal [503, "hub.state.unavailable"], [response.status, body(response).dig("error", "code")]
  end

  private

  def call(method, path, payload, token, app: @app)
    headers = {method: method, "CONTENT_TYPE" => "application/json"}
    headers[:input] = JSON.generate(payload) if payload
    headers["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    status, response_headers, response_body = app.call(Rack::MockRequest.env_for(path, headers))
    Rack::MockResponse.new(status, response_headers, response_body)
  end

  def body(response)
    JSON.parse(response.body)
  end

  def credential(principal_id, capabilities)
    PrismHub::UseCases::ProvisionServicePrincipal
      .new(repository: PrismHub::Adapters::ActiveRecordServicePrincipalRepository.new)
      .call(principal_id: principal_id, capabilities: capabilities, channel_ids: [])
    PrismHub::UseCases::IssueClientCredential.new(
      repository: PrismHub::Adapters::ActiveRecordClientCredentialRepository.new,
      token_generator: PrismHub::Adapters::SecureClientCredentialGenerator.new
    ).call(principal_id: principal_id).token
  end

  def clear_tables
    connection = ActiveRecord::Base.connection
    %w[capability_grants channel_grants client_credentials service_principals].each { |table| connection.execute("DELETE FROM #{table}") }
  end
end
