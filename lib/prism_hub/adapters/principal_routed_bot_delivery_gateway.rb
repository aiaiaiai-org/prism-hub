# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    # Sends each delivery to the endpoint its client registered, found through the bot instance
    # the binding belongs to. A client without an endpoint uses `fallback` (the single bot Hub was
    # configured with before clients could register); with neither, the delivery stays queued.
    class PrincipalRoutedBotDeliveryGateway < Ports::BotDeliveryGateway
      DEFAULT_FACTORY = lambda do |endpoint|
        HttpBotDeliveryGateway.new(origin: endpoint.origin, secret: endpoint.secret, path_prefix: endpoint.path_prefix)
      end

      def initialize(endpoints:, fallback: nil, factory: DEFAULT_FACTORY)
        @endpoints = endpoints
        @fallback = fallback
        @factory = factory
      end

      def deliver(intent:, binding:, view: nil)
        endpoint = @endpoints.find_for_bot_instance(bot_instance_id: binding.bot_instance_id)
        gateway = endpoint ? @factory.call(endpoint) : @fallback
        unless gateway
          raise ExecutionUnavailableError.new(
            "hub.delivery_endpoint.unregistered",
            "the client that owns this surface has not registered a delivery endpoint"
          )
        end

        gateway.deliver(intent: intent, binding: binding, view: view)
      end
    end
  end
end
