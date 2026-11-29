# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Domain
    # Where Hub hands a rendered message to one client (a bot, or anything that speaks the bot
    # delivery contract). A client registers its own endpoint; Hub never learns it from
    # configuration, so a tenth client changes data, not code or deployment.
    #
    # The secret is write-only: it is held here only to sign requests and is never printed.
    class DeliveryEndpoint
      ORIGIN_PATTERN = /\Ahttps:\/\/(?<host>[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+)(?::(?<port>[0-9]{1,5}))?\z/
      PATH_PREFIX_PATTERN = /\A(?:\/[A-Za-z0-9_-]+)*\z/
      SECRET_PATTERN = /\A[\x21-\x7e]{32,256}\z/
      ORIGIN_MAX_CHARS = 255
      PATH_PREFIX_MAX_CHARS = 200
      # Names that only ever resolve inside a network: Hub must not be pointed at them.
      INTERNAL_SUFFIXES = %w[.local .localhost .internal .lan .home .corp .intranet].freeze
      IPV4_LITERAL = /\A[0-9.]+\z/

      attr_reader :principal_id, :origin, :path_prefix

      def initialize(principal_id:, origin:, path_prefix:, secret:)
        @principal_id = reference(principal_id)
        @origin = normalized_origin(origin)
        @path_prefix = normalized_path_prefix(path_prefix)
        @secret = normalized_secret(secret)
        freeze
      end

      def secret
        @secret
      end

      def to_s
        "#<#{self.class.name} principal=#{principal_id} origin=#{origin}#{path_prefix}>"
      end

      def inspect
        to_s
      end

      private

      def reference(value)
        string = String(value)
        return string.freeze if Channel::REFERENCE_PATTERN.match?(string)

        invalid("principal_id", "principal_id must be a non-empty stable reference")
      end

      def normalized_origin(value)
        string = value.is_a?(String) ? value : ""
        match = ORIGIN_PATTERN.match(string)
        unless match && string.length <= ORIGIN_MAX_CHARS && public_host?(match[:host]) && valid_port?(match[:port])
          invalid("origin", "origin must be an https origin on a public DNS name, without path, credentials, query or fragment")
        end
        string.freeze
      end

      def public_host?(host)
        return false if IPV4_LITERAL.match?(host)
        return false if host == "localhost" || INTERNAL_SUFFIXES.any? { |suffix| host.end_with?(suffix) }

        # A numeric last label is never a registered top-level domain: it is an address in disguise.
        !host.split(".").last.match?(/\A[0-9]+\z/)
      end

      def valid_port?(port)
        port.nil? || (1..65_535).cover?(Integer(port, 10))
      end

      def normalized_path_prefix(value)
        string = value.is_a?(String) ? value : nil
        unless string && string.length <= PATH_PREFIX_MAX_CHARS && PATH_PREFIX_PATTERN.match?(string)
          invalid("path_prefix", "path_prefix must be empty or slash-separated alphanumeric, underscore or hyphen segments")
        end
        string.freeze
      end

      def normalized_secret(value)
        string = value.is_a?(String) ? value : ""
        unless SECRET_PATTERN.match?(string)
          invalid("secret", "secret must be 32 to 256 printable characters without whitespace")
        end
        string.dup.freeze
      end

      def invalid(field, message)
        raise InputError.new("hub.delivery_endpoint.#{field}.invalid", message)
      end
    end
  end
end
