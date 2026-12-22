# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    # Reads a security event AIS signed for this Hub (aiaiaiai-org/4x-ais docs/runtime.md). AIS's own
    # published key proves it, so there is no secret between the two.
    #
    # The difference between the failures matters: AIS drops an event answered 400 and repeats any other
    # failure for days. Only an event that can never become valid is therefore invalid; a key Hub cannot
    # find may only mean that AIS's key set was out of reach.
    class AisPermissionEventVerifier
      PROFILE_PERMISSION = "https://aiaiaiai.org/secevent/profile-permission".freeze
      MAX_TOKEN_BYTES = 8192
      LEEWAY_SECONDS = 300
      PART_PATTERN = /\A[A-Za-z0-9_-]+\z/
      PRODUCT_PATTERN = /\A[a-z0-9-]{1,64}\z/
      SUBJECT_PATTERN = /\A[A-Za-z0-9_-]{1,128}\z/
      USERNAME_PATTERN = /\A[A-Za-z0-9._]{1,64}\z/

      def initialize(issuer:, audience:, key_source:)
        @issuer = issuer
        @audience = audience
        @key_source = key_source
      end

      # The permission, or nil for a genuine event of a kind Hub does not act on.
      def call(token:, now:)
        parts = String(token).split(".", -1)
        invalid! unless token.bytesize <= MAX_TOKEN_BYTES && parts.length == 3 && parts.all?(PART_PATTERN)
        verify_signature!(parts, now)
        claims = decode(parts[1])
        invalid! unless claims["iss"] == @issuer && claims["aud"] == @audience
        invalid! unless claims["iat"].is_a?(Integer) && claims["iat"] <= now.to_i + LEEWAY_SECONDS
        events = claims["events"]
        invalid! unless events.is_a?(Hash)
        return nil unless events.key?(PROFILE_PERMISSION)

        permission(claims["sub"], events[PROFILE_PERMISSION])
      end

      private

      def verify_signature!(parts, now)
        header = decode(parts[0])
        invalid! unless header["alg"] == "EdDSA" && header["typ"] == "secevent+jwt" && header["kid"].is_a?(String)
        key = @key_source.key(kid: header["kid"], now: now.to_i)
        raise ExecutionUnavailableError.new("hub.ais_event.key_unavailable", "the AIS signing key is not known") unless key

        signature = Base64.urlsafe_decode64(parts[2])
        invalid! unless key.verify(nil, signature, "#{parts[0]}.#{parts[1]}")
      rescue ArgumentError, OpenSSL::PKey::PKeyError
        invalid!
      end

      def permission(subject, event)
        invalid! unless event.is_a?(Hash) && event["profile"].is_a?(Hash)
        product, revision, allowed = event.values_at("product", "revision", "allowed")
        username = event["profile"]["username"]
        invalid! unless matches?(subject, SUBJECT_PATTERN) && matches?(product, PRODUCT_PATTERN) &&
          matches?(username, USERNAME_PATTERN) && [true, false].include?(allowed) &&
          revision.is_a?(Integer) && revision.between?(1, (2**63) - 1)

        Domain::ProfilePermission.new(
          product: product, subject: subject, allowed: allowed, revision: revision, username: username,
          profile: Domain::PublicationProfile.from_hash(event["profile"].slice("provider", "app_id", "account_id"))
        )
      rescue InputError
        invalid!
      end

      def matches?(value, pattern)
        value.is_a?(String) && pattern.match?(value)
      end

      def decode(part)
        value = JSON.parse(Base64.urlsafe_decode64(part))
        value.is_a?(Hash) ? value : invalid!
      rescue ArgumentError, JSON::ParserError
        invalid!
      end

      def invalid!
        raise InputError.new("hub.ais_event.invalid", "not a security event AIS signed for this Hub")
      end
    end
  end
end
