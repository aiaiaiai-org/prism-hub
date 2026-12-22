# © 2026 aiaiaiai · aiaiaiai.org

module PrismHub
  module Interfaces
    module Http
      class App
        REQUEST_ID_KEY = "prism_hub.request_id".freeze
        API_PATHS = %w[
          /api/v1/trader-watch/preview
          /api/v1/trader-watch/private-delivery
          /api/v1/delivery-endpoint
          /api/v1/ais/events
          /api/v1/publication-rules
          /api/v1/publication-signals
          /api/v1/records
          /api/v1/position-events
          /api/v1/records/revise
          /api/v1/records/act
          /api/v1/actors/onboard
          /api/v1/actors/personal/resolve
          /api/v1/actors/resolve
          /api/v1/alert-subscriptions/personal/clear
          /api/v1/alert-subscriptions/personal/save
          /api/v1/alert-subscriptions/personal/status
          /api/v1/bot-instances/personal/pause
          /api/v1/bot-instances/personal/resume
          /api/v1/bot-instances/personal/status
          /api/v1/channels
          /api/v1/publications
          /api/v1/publications/validate
          /api/v1/telegram/surfaces/bind
        ].freeze

        def initialize(authenticator:, health_endpoint:, routes:, logger:, request_id_factory:, signed_routes: {})
          @authenticator = authenticator
          @health_endpoint = health_endpoint
          @routes = routes.freeze
          @signed_routes = signed_routes.freeze
          @logger = logger
          @request_id_factory = request_id_factory
        end

        def call(environment)
          request_id = @request_id_factory.call
          environment[REQUEST_ID_KEY] = request_id
          response = dispatch(Rack::Request.new(environment), request_id)
          with_request_id(response, request_id)
        end

        private

        def dispatch(request, request_id)
          return @health_endpoint.call(request) if health_request?(request)

          # The sender's own signature, checked by the endpoint, stands in for a bearer credential.
          signed = @signed_routes[[request.request_method, request.path_info]]
          return signed.call(request) if signed

          authorisation_context = @authenticator.authenticate(request)
          return unauthorized(request_id) unless authorisation_context

          endpoint = @routes[[request.request_method, request.path_info]]
          return endpoint.call(request, authorisation_context: authorisation_context) if endpoint
          return method_not_allowed(request_id) if API_PATHS.include?(request.path_info) && routed_path?(request.path_info)

          JsonResponse.error(404, "hub.http.not_found", "endpoint not found", request_id: request_id)
        rescue AuthorisationError => error
          JsonResponse.error(403, error.code, error.message, details: error.details, request_id: request_id)
        rescue InputError, UnknownChannelError => error
          JsonResponse.error(input_status(error), error.code, error.message, details: error.details, request_id: request_id)
        rescue BotInstanceConflictError, AlertSubscriptionConflictError, TelegramSurfaceBindingConflictError => error
          JsonResponse.error(409, error.code, error.message, details: error.details, request_id: request_id)
        rescue TelegramSurfaceBindingNotFoundError => error
          JsonResponse.error(404, error.code, error.message, details: error.details, request_id: request_id)
        rescue StateRefusal => error
          JsonResponse.error(state_status(error), "hub.records.#{error.code}", error.message, request_id: request_id)
        rescue ExecutionUnavailableError, StateUnavailableError => error
          JsonResponse.error(503, error.code, error.message, request_id: request_id)
        rescue StandardError => error
          @logger.error("hub_request_failed request_id=#{request_id} error_class=#{error.class.name}")
          JsonResponse.error(500, "hub.internal", "an unexpected internal error occurred", request_id: request_id)
        end

        # A path whose routes are not wired (records without a state service) does not exist.
        def routed_path?(path)
          (@routes.keys + @signed_routes.keys).any? { |(_method, routed)| routed == path }
        end

        def health_request?(request)
          request.get? && request.path_info == "/healthz"
        end

        def unauthorized(request_id)
          JsonResponse.error(401, "hub.authorization.required", "a valid Hub bearer credential is required", request_id: request_id)
        end

        def method_not_allowed(request_id)
          JsonResponse.error(405, "hub.http.method_not_allowed", "HTTP method is not supported for this endpoint", request_id: request_id)
        end

        def with_request_id(response, request_id)
          status, headers, body = response
          [status, headers.merge("x-request-id" => request_id), body]
        end

        # The state service's refusals keep their meaning: a missing record is 404, a clash 409, the rest 422.
        def state_status(error)
          return 404 if error.status == 404
          return 409 if error.status == 409

          422
        end

        def input_status(error)
          case error.code
          when "hub.http.body.invalid_json", "hub.actor.request.invalid", "hub.actor.workspace_id.invalid",
            "hub.actor_onboarding.request.invalid", "hub.personal_actor.request.invalid",
            "hub.bot_instance.request.invalid", "hub.alert_subscription.request.invalid",
            "hub.telegram_surface_binding.request.invalid", "hub.delivery_endpoint.request.invalid",
            "hub.records.request.invalid", "hub.ais_event.invalid"
            400
          when /^hub\.provider_subject\./
            400
          when "hub.http.body.too_large"
            413
          when "hub.http.content_type.unsupported"
            415
          else
            422
          end
        end
      end
    end
  end
end
