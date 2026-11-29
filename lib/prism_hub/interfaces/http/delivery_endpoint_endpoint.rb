# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Interfaces
    module Http
      # PUT registers (or replaces) the caller's delivery endpoint, GET reads it back without the
      # secret, DELETE removes it. It only ever acts on the authenticated client.
      class DeliveryEndpointEndpoint
        FIELDS = %w[origin path_prefix secret].freeze

        def initialize(manage_delivery_endpoint:, request_body:)
          @manage = manage_delivery_endpoint
          @request_body = request_body
        end

        def call(request, authorisation_context:)
          case request.request_method
          when "PUT" then register(request, authorisation_context)
          when "GET" then JsonResponse.call(200, {"delivery_endpoint" => @manage.status(context: authorisation_context)})
          else
            @manage.remove(context: authorisation_context)
            JsonResponse.call(200, {"delivery_endpoint" => nil})
          end
        end

        private

        def register(request, context)
          payload = @request_body.parse(request)
          unless payload.is_a?(Hash) && payload.keys.sort == FIELDS.sort
            raise InputError.new("hub.delivery_endpoint.request.invalid", "a delivery endpoint needs exactly origin, path_prefix and secret")
          end

          state = @manage.register(
            context: context, origin: payload["origin"], path_prefix: payload["path_prefix"], secret: payload["secret"]
          )
          JsonResponse.call(200, {"delivery_endpoint" => state})
        end
      end
    end
  end
end
