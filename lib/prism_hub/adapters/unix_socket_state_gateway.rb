# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require "socket"

module PrismHub
  module Adapters
    # Talks to the Prism state service over the Unix socket they share a volume for. There is no
    # token: whoever can open the socket file is the hub. One request per connection, so a restarted
    # service never leaves a stale connection behind.
    class UnixSocketStateGateway < Ports::StateGateway
      TIMEOUT = 10
      MAX_RESPONSE_BYTES = 1_048_576

      def initialize(socket_path:, timeout: TIMEOUT)
        @socket_path = String(socket_path)
        raise ConfigurationError.new("hub.state.socket.missing", "the state socket path is empty") if @socket_path.empty?

        @timeout = timeout
      end

      def issue(kind:, subject:, by:, body:, keys:, offers:)
        success!(request("POST", "/v1/records", {"kind" => kind, "subject" => subject, "by" => by, "body" => body, "keys" => keys, "offers" => offers}))
      end

      # nil when there is no such record.
      def find(kind:, subject:)
        response = request("GET", "/v1/records?#{URI.encode_www_form("kind" => kind, "subject" => subject)}")
        return nil if response.fetch(:status) == 404 && error_code(response) == "not_found"

        success!(response)
      end

      def changes(after:, limit:)
        success!(request("GET", "/v1/changes?#{URI.encode_www_form("after" => after, "limit" => limit)}")).fetch("changes")
      end

      def read_version(id:, number:)
        success!(request("GET", "/v1/records/#{Integer(id)}/versions/#{Integer(number)}"))
      end

      def append(id:, expected:, event:, by:, change: {})
        success!(request("POST", "/v1/records/#{Integer(id)}/versions", {"expected" => expected, "event" => event, "by" => by}.merge(change)))
      end

      private

      def request(method, target, document = nil)
        payload = document && JSON.generate(document)
        head = ["#{method} #{target} HTTP/1.1", "Host: prism-state", "Accept: application/json", "Connection: close"]
        head += ["Content-Type: application/json", "Content-Length: #{payload.bytesize}"] if payload
        raw = exchange("#{head.join("\r\n")}\r\n\r\n#{payload}")
        parse(raw)
      rescue Errno::ENOENT, Errno::ECONNREFUSED, Errno::EACCES, Errno::EPIPE, Errno::ECONNRESET, IOError, SystemCallError
        raise StateUnavailableError.new("hub.state.unavailable", "the state service cannot be reached")
      end

      def exchange(message)
        socket = UNIXSocket.new(@socket_path)
        # The write side stays open: the service takes a half-closed connection for a client that left
        # and answers nothing. `Connection: close` makes it end the answer itself.
        socket.write(message)
        buffer = +""
        loop do
          unless socket.wait_readable(@timeout)
            raise StateUnavailableError.new("hub.state.unavailable", "the state service did not answer in time")
          end
          chunk = socket.read_nonblock(16_384, exception: false)
          break if chunk.nil?
          next if chunk == :wait_readable

          buffer << chunk
          raise StateUnavailableError.new("hub.state.unavailable", "the state service answered too much") if buffer.bytesize > MAX_RESPONSE_BYTES
        end
        buffer
      ensure
        socket&.close
      end

      def parse(raw)
        head, body = raw.b.split("\r\n\r\n", 2)
        status = Integer(head.lines.first.split(" ", 3)[1])
        headers = head.lines.drop(1).to_h { |line| line.split(":", 2).then { |name, value| [name.strip.downcase, value.to_s.strip] } }
        body = dechunk(body.to_s) if headers["transfer-encoding"].to_s.casecmp?("chunked")
        {status: status, document: document(status, body.to_s.dup.force_encoding(Encoding::UTF_8))}
      rescue ArgumentError, TypeError, NoMethodError
        raise StateUnavailableError.new("hub.state.unavailable", "the state service answered something unreadable")
      end

      # A request the service cannot even read (its framework answers a plain text 4xx) is the
      # caller's refusal, not an outage.
      def document(status, body)
        return {} if body.empty?

        JSON.parse(body)
      rescue JSON::ParserError
        raise StateUnavailableError.new("hub.state.unavailable", "the state service answered something unreadable") unless status.between?(400, 499)

        {"error" => "invalid_request", "message" => body.lines.first.to_s.strip[0, 200]}
      end

      def dechunk(body)
        out = +""
        until body.empty?
          size, rest = body.split("\r\n", 2)
          length = Integer(size.split(";").first, 16)
          break if length.zero?

          out << rest.byteslice(0, length)
          body = rest.byteslice(length + 2..).to_s
        end
        out
      end

      def error_code(response)
        response.fetch(:document)["error"]
      end

      def success!(response)
        status = response.fetch(:status)
        return response.fetch(:document) if status.between?(200, 299)

        document = response.fetch(:document)
        raise StateUnavailableError.new("hub.state.unavailable", "the state service cannot answer now") if status >= 500

        raise StateRefusal.new(String(document["error"] || "refused"), String(document["message"] || "the request was refused"), status: status)
      end
    end
  end
end
