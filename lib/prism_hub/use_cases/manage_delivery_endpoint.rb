# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # A client registers, reads and removes its own delivery endpoint. It can never touch
    # another client's, and the secret is never read back.
    class ManageDeliveryEndpoint
      def initialize(repository:, clock: -> { Time.now.utc })
        @repository = repository
        @clock = clock
      end

      def register(context:, origin:, path_prefix:, secret:)
        authorise!(context)
        endpoint = Domain::DeliveryEndpoint.new(
          principal_id: context.principal_id, origin: origin, path_prefix: path_prefix, secret: secret
        )
        _stored, updated_at = @repository.save(endpoint: endpoint, occurred_at: @clock.call.utc)
        state(endpoint, updated_at)
      end

      def status(context:)
        authorise!(context)
        found = @repository.find(principal_id: context.principal_id)
        found && state(*found)
      end

      def remove(context:)
        authorise!(context)
        @repository.delete(principal_id: context.principal_id)
        nil
      end

      private

      def state(endpoint, updated_at)
        {"origin" => endpoint.origin, "path_prefix" => endpoint.path_prefix, "updated_at" => updated_at.utc.iso8601}
      end

      def authorise!(context)
        return if context.allows_capability?(Domain::Capabilities::DELIVERY_ENDPOINTS_MANAGE)

        raise AuthorisationError.new("hub.delivery_endpoint.denied", "this client may not manage a delivery endpoint")
      end
    end
  end
end
