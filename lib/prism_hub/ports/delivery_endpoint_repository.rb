# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Ports
    # One delivery endpoint per client (service principal).
    class DeliveryEndpointRepository
      # Creates or replaces the principal's endpoint. Returns the stored endpoint and its update time.
      def save(endpoint:, occurred_at:)
        raise NotImplementedError
      end

      # The principal's own endpoint, or nil.
      def find(principal_id:)
        raise NotImplementedError
      end

      # The endpoint of the client that owns a bot instance, or nil.
      def find_for_bot_instance(bot_instance_id:)
        raise NotImplementedError
      end

      # Removes the principal's endpoint. Returns whether one existed.
      def delete(principal_id:)
        raise NotImplementedError
      end
    end
  end
end
