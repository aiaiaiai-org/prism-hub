# © 2026 aiaiaiai · aiaiaiai.org

require_relative "../../test_helper"
require "tmpdir"
require "socket"

# The internal feed answers a caller with no credential, and only for the position feed.
class PrivateNetworkFeedTest < Minitest::Test
  def with_feed
    Dir.mktmpdir do |dir|
      path = File.join(dir, "state.sock")
      server = UNIXServer.new(path)
      thread = Thread.new do
        loop do
          client = server.accept
          head = +""
          head << client.readpartial(1) until head.end_with?("\r\n\r\n")
          length = head[/content-length: (\d+)/i, 1].to_i
          client.read(length) if length.positive?
          payload = JSON.generate("changes" => [])
          client.write("HTTP/1.1 200 OK\r\ncontent-length: #{payload.bytesize}\r\n\r\n#{payload}")
          client.close
        end
      rescue IOError, Errno::EBADF
        nil
      end
      yield PrismHub::Bootstrap.build_internal_feed(env: {"PRISM_STATE_SOCKET" => path}, logger: Logger.new(IO::NULL))
    ensure
      server&.close
      thread&.join(2)
    end
  end

  def post(app, path, body = {})
    Rack::MockRequest.new(app).post(path, input: JSON.generate(body), "CONTENT_TYPE" => "application/json")
  end

  def test_reads_position_events_without_a_credential
    with_feed do |app|
      response = post(app, "/api/v1/position-events", {"after" => 0, "limit" => 1})
      assert_equal 200, response.status
      assert_equal [], JSON.parse(response.body).fetch("events")
    end
  end

  def test_nothing_else_is_served
    with_feed do |app|
      assert_equal 404, post(app, "/api/v1/records", {}).status
      assert_equal 404, post(app, "/api/v1/channels", {}).status
      assert_equal 200, Rack::MockRequest.new(app).get("/healthz").status
    end
  end

  def test_refuses_to_start_without_the_state_service
    assert_raises(PrismHub::ConfigurationError) { PrismHub::Bootstrap.build_internal_feed(env: {}) }
  end
end
