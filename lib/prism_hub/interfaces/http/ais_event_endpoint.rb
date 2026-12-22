# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Interfaces
    module Http
      # Takes AIS's security events. It has no bearer credential: the event's own signature is the proof.
      class AisEventEndpoint
        MEDIA_TYPE = "application/secevent+jwt".freeze
        MAX_BYTES = 8192

        def initialize(verifier:, repository:, clock:)
          @verifier = verifier
          @repository = repository
          @clock = clock
        end

        def call(request)
          unless request.media_type == MEDIA_TYPE
            raise InputError.new("hub.http.content_type.unsupported", "Content-Type must be #{MEDIA_TYPE}")
          end

          token = request.body.read(MAX_BYTES + 1).to_s
          raise InputError.new("hub.http.body.too_large", "the event is too large") if token.bytesize > MAX_BYTES

          now = @clock.call
          permission = @verifier.call(token: token, now: now)
          @repository.apply_permission(permission: permission, occurred_at: now) if permission
          [202, {}, []]
        end
      end
    end
  end
end
