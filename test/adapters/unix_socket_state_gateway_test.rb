# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"
require "tmpdir"

class UnixSocketStateGatewayTest < Minitest::Test
  # A stand-in for the state service: answers each connection with the next canned response and
  # remembers the request it received.
  class FakeService
    attr_reader :requests

    def initialize(path, responses)
      @requests = []
      @server = UNIXServer.new(path)
      @thread = Thread.new do
        responses.each do |response|
          client = @server.accept
          @requests << read_request(client)
          client.write(response)
          client.close
        end
      end
    end

    def finish
      @thread.join(5)
      @server.close
    end

    private

    def read_request(client)
      head = +""
      head << client.readpartial(1) until head.end_with?("\r\n\r\n")
      length = head[/content-length: (\d+)/i, 1].to_i
      [head, length.zero? ? "" : client.read(length)]
    end
  end

  def http(status, document, headers = {})
    body = JSON.generate(document)
    extra = headers.map { |name, value| "#{name}: #{value}\r\n" }.join
    "HTTP/1.1 #{status} X\r\ncontent-type: application/json\r\ncontent-length: #{body.bytesize}\r\n#{extra}\r\n#{body}"
  end

  def with_service(responses)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "state.sock")
      service = FakeService.new(path, responses)
      yield PrismHub::Adapters::UnixSocketStateGateway.new(socket_path: path, timeout: 2), service
      service.finish
    end
  end

  def test_issue_sends_the_record_as_json_and_returns_the_services_answer
    with_service([http(201, {"id" => 3, "current" => {"version" => 1}})]) do |gateway, service|
      answer = gateway.issue(kind: "example.position", subject: "s", by: "client-a", body: {"x" => 1}, keys: ["k"], offers: [])
      assert_equal 3, answer["id"]
      head, body = service.requests.first
      assert_match(%r{\APOST /v1/records HTTP/1.1\r\n}, head)
      assert_equal({"kind" => "example.position", "subject" => "s", "by" => "client-a", "body" => {"x" => 1}, "keys" => ["k"], "offers" => []}, JSON.parse(body))
    end
  end

  def test_find_encodes_the_query_and_a_missing_record_is_nil
    with_service([http(404, {"error" => "not_found", "message" => "no such record"}), http(200, {"id" => 4})]) do |gateway, service|
      assert_nil gateway.find(kind: "example.position", subject: "a/b c")
      assert_equal 4, gateway.find(kind: "example.position", subject: "s")["id"]
      assert_match(%r{\AGET /v1/records\?kind=example\.position&subject=a%2Fb\+c HTTP/1\.1}, service.requests.first.first)
    end
  end

  def test_append_goes_to_the_records_versions_with_the_expected_version
    with_service([http(200, {"id" => 4, "version" => {"number" => 2}})]) do |gateway, service|
      gateway.append(id: 4, expected: 1, event: "resolved", by: "client-a", change: {"body" => {}})
      head, body = service.requests.first
      assert_match(%r{\APOST /v1/records/4/versions HTTP/1.1}, head)
      assert_equal({"expected" => 1, "event" => "resolved", "by" => "client-a", "body" => {}}, JSON.parse(body))
    end
  end

  def test_changes_cursor_and_exact_version_are_read_from_state
    with_service([http(200, {"changes" => [{"seq" => 7}]}), http(200, {"version" => {"number" => 2}})]) do |gateway, service|
      assert_equal [{"seq" => 7}], gateway.changes(after: 6, limit: 10)
      assert_equal({"version" => {"number" => 2}}, gateway.read_version(id: 4, number: 2))
      assert_match(%r{\AGET /v1/changes\?after=6&limit=10 HTTP/1.1}, service.requests.first.first)
      assert_match(%r{\AGET /v1/records/4/versions/2 HTTP/1.1}, service.requests.last.first)
    end
  end

  def test_a_refusal_keeps_the_services_name_and_status
    with_service([http(409, {"error" => "stale_version", "message" => "at 2"}), http(422, {"error" => "offer_closed", "message" => "closed"})]) do |gateway,|
      stale = assert_raises(PrismHub::StateRefusal) { gateway.append(id: 4, expected: 1, event: "resolved", by: "client-a") }
      assert_equal ["stale_version", 409], [stale.code, stale.status]
      closed = assert_raises(PrismHub::StateRefusal) { gateway.append(id: 4, expected: 2, event: "acted", by: "client-a") }
      assert_equal ["offer_closed", 422], [closed.code, closed.status]
    end
  end

  def test_a_request_the_service_cannot_read_is_a_refusal_not_an_outage
    plain = "HTTP/1.1 422 Unprocessable Entity\r\ncontent-type: text/plain\r\ncontent-length: 27\r\n\r\nFailed to deserialize the J"
    with_service([plain]) do |gateway,|
      error = assert_raises(PrismHub::StateRefusal) { gateway.issue(kind: "Bad", subject: "s", by: "client-a", body: {}, keys: [], offers: []) }
      assert_equal ["invalid_request", 422], [error.code, error.status]
    end
  end

  def test_a_chunked_answer_is_read
    body = JSON.generate({"id" => 5})
    chunked = "HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n#{body.bytesize.to_s(16)}\r\n#{body}\r\n0\r\n\r\n"
    with_service([chunked]) { |gateway,| assert_equal 5, gateway.find(kind: "example.position", subject: "s")["id"] }
  end

  def test_an_unavailable_unreadable_or_failing_service_is_unavailable_never_a_refusal
    gateway = PrismHub::Adapters::UnixSocketStateGateway.new(socket_path: "/nonexistent/state.sock", timeout: 1)
    assert_raises(PrismHub::StateUnavailableError) { gateway.find(kind: "example.position", subject: "s") }
    with_service(["HTTP/1.1 200 OK\r\n\r\nnot json"]) do |broken,|
      assert_raises(PrismHub::StateUnavailableError) { broken.find(kind: "example.position", subject: "s") }
    end
    with_service([http(503, {"error" => "store_unavailable", "message" => "later"})]) do |down,|
      assert_raises(PrismHub::StateUnavailableError) { down.issue(kind: "example.position", subject: "s", by: "client-a", body: {}, keys: [], offers: []) }
    end
  end

  def test_an_empty_socket_path_is_a_configuration_error
    assert_raises(PrismHub::ConfigurationError) { PrismHub::Adapters::UnixSocketStateGateway.new(socket_path: "") }
  end
end
