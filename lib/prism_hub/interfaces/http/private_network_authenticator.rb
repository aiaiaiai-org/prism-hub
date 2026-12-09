# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Interfaces
    module Http
      # For a listener that is reachable only from the private network: the caller is admitted by where
      # it stands, not by a credential, and gets exactly the capabilities this listener was built with.
      # It must never be mounted on the listener that the public edge routes to.
      class PrivateNetworkAuthenticator
        def initialize(principal_id:, capabilities:)
          @context = Domain::AuthorisationContext.new(
            principal_id: principal_id, capabilities: capabilities, allowed_channel_ids: []
          )
        end

        def authenticate(_request)
          @context
        end
      end
    end
  end
end
