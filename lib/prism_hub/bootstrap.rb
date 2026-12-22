# © 2026 aiaiaiai · aiaiaiai.org

module PrismHub
  class Bootstrap
    AIS_ISSUER = "https://auth.aiaiaiai.org".freeze
    AIS_AUDIENCE = "prism-hub".freeze

    class << self
      # The position feed alone, for readers on the private network. It shares nothing with the public
      # listener: its own port, one route, one capability, and no credential to hold or leak.
      def build_internal_feed(env:, logger: Logger.new($stdout))
        socket = env["PRISM_STATE_SOCKET"].to_s
        raise ConfigurationError.new("hub.internal_feed.state", "the internal feed needs PRISM_STATE_SOCKET") if socket.empty?

        request_body = Interfaces::Http::RequestBody.new(
          max_bytes: integer(env.fetch("PRISM_HUB_MAX_BODY_BYTES", "1048576"), "body limit")
        )
        feed = UseCases::ReadPositionEvents.new(state: Adapters::UnixSocketStateGateway.new(socket_path: socket))
        Interfaces::Http::App.new(
          authenticator: Interfaces::Http::PrivateNetworkAuthenticator.new(
            principal_id: "private-network-position-feed", capabilities: [Domain::Capabilities::POSITION_EVENTS_READ]
          ),
          health_endpoint: Interfaces::Http::HealthEndpoint.new,
          routes: {
            ["POST", "/api/v1/position-events"] =>
              Interfaces::Http::RecordEndpoint.new(admit_record: feed, operation: :call, request_body: request_body)
          },
          logger: logger,
          request_id_factory: Adapters::SecureRequestIdFactory.new
        )
      end

      def build(env:, logger: Logger.new($stdout), clock: -> { Time.now.utc }, ais_key_source: nil)
        ais_key_source ||= Adapters::HttpAisKeySource.new(issuer: AIS_ISSUER, logger: logger)
        publications = Adapters::ActiveRecordPublicationRepository.new
        channels = Adapters::EnvironmentChannelRepository.new(
          env.fetch("PRISM_HUB_CHANNELS_JSON", "[]")
        )
        gateway = build_gateway(env, logger)
        request_ids = Adapters::SecureRequestIdFactory.new
        request_body = Interfaces::Http::RequestBody.new(
          max_bytes: integer(env.fetch("PRISM_HUB_MAX_BODY_BYTES", "1048576"), "body limit")
        )
        binding_repository = Adapters::ActiveRecordTelegramSurfaceBindingRepository.new
        endpoint_repository = Adapters::ActiveRecordDeliveryEndpointRepository.new(cipher: delivery_secret_cipher)
        manage_delivery_endpoint = UseCases::ManageDeliveryEndpoint.new(repository: endpoint_repository, clock: clock)
        delivery_endpoint = Interfaces::Http::DeliveryEndpointEndpoint.new(
          manage_delivery_endpoint: manage_delivery_endpoint, request_body: request_body
        )

        list_channels = UseCases::ListChannels.new(channel_repository: channels)
        resolve_actor = UseCases::ResolveWorkspaceActor.new(
          binding_repository: Adapters::ActiveRecordProviderIdentityBindingRepository.new,
          workspace_membership_repository: Adapters::ActiveRecordWorkspaceMembershipRepository.new
        )
        resolve_personal_actor = UseCases::ResolvePersonalActor.new(
          binding_repository: Adapters::ActiveRecordProviderIdentityBindingRepository.new,
          workspace_membership_repository: Adapters::ActiveRecordWorkspaceMembershipRepository.new,
          workspace_id_factory: Adapters::PersonalWorkspaceIdFactory.new
        )
        onboard_actor = UseCases::OnboardProviderIdentity.new(
          onboarding_repository: Adapters::ActiveRecordIdentityOnboardingRepository.new,
          public_user_id_generator: Adapters::SecurePublicUserIdGenerator.new
        )
        bot_lifecycle = UseCases::PersonalBotLifecycle.new(
          resolve_personal_actor: resolve_personal_actor,
          bot_instance_repository: Adapters::ActiveRecordBotInstanceRepository.new,
          clock: clock
        )
        alert_subscription = UseCases::PersonalAlertSubscription.new(
          resolve_personal_actor: resolve_personal_actor,
          alert_subscription_repository: Adapters::ActiveRecordAlertSubscriptionRepository.new,
          clock: clock
        )
        bind_telegram_surface = UseCases::BindTelegramSurface.new(
          resolve_workspace_actor: resolve_actor,
          binding_repository: binding_repository,
          bot_instance_repository: Adapters::ActiveRecordBotInstanceRepository.new
        )
        validate = execution_use_case("validate", channels: channels, gateway: gateway)
        publish = execution_use_case("publish", channels: channels, gateway: gateway)
        credential_repository = Adapters::ActiveRecordClientCredentialRepository.new
        authenticator = Interfaces::Http::Authenticator.new(
          credential_repository: credential_repository,
          clock: clock,
          **legacy_authentication(env, channels),
          **product_authentication(ais_key_source)
        )

        Interfaces::Http::App.new(
          authenticator: authenticator,
          health_endpoint: Interfaces::Http::HealthEndpoint.new,
          routes: {
            ["POST", "/api/v1/trader-watch/private-delivery"] =>
              trader_watch_delivery_endpoint(env, logger, clock, resolve_personal_actor, request_body, endpoint_repository),
            ["POST", "/api/v1/trader-watch/preview"] => trader_watch_preview_endpoint(env, logger, clock, request_body),
            ["PUT", "/api/v1/delivery-endpoint"] => delivery_endpoint,
            **record_routes(env, request_body),
            **publication_routes(env, logger, clock, publications, gateway, request_body),
            ["GET", "/api/v1/delivery-endpoint"] => delivery_endpoint,
            ["DELETE", "/api/v1/delivery-endpoint"] => delivery_endpoint,
            ["POST", "/api/v1/actors/personal/resolve"] =>
              Interfaces::Http::PersonalActorResolutionEndpoint.new(
                resolve_personal_actor: resolve_personal_actor,
                request_body: request_body
              ),
            ["POST", "/api/v1/actors/onboard"] => Interfaces::Http::ActorOnboardingEndpoint.new(
              onboard_provider_identity: onboard_actor,
              request_body: request_body
            ),
            ["POST", "/api/v1/actors/resolve"] => Interfaces::Http::ActorResolutionEndpoint.new(
              resolve_workspace_actor: resolve_actor,
              request_body: request_body
            ),
            ["POST", "/api/v1/bot-instances/personal/status"] => lifecycle_endpoint(bot_lifecycle, :status, request_body),
            ["POST", "/api/v1/bot-instances/personal/pause"] => lifecycle_endpoint(bot_lifecycle, :pause, request_body),
            ["POST", "/api/v1/bot-instances/personal/resume"] => lifecycle_endpoint(bot_lifecycle, :resume, request_body),
            ["POST", "/api/v1/alert-subscriptions/personal/status"] =>
              alert_subscription_endpoint(alert_subscription, :status, request_body),
            ["POST", "/api/v1/alert-subscriptions/personal/save"] =>
              alert_subscription_endpoint(alert_subscription, :save, request_body),
            ["POST", "/api/v1/alert-subscriptions/personal/clear"] =>
              alert_subscription_endpoint(alert_subscription, :clear, request_body),
            ["POST", "/api/v1/telegram/surfaces/bind"] =>
              Interfaces::Http::TelegramSurfaceBindingEndpoint.new(
                bind_telegram_surface: bind_telegram_surface,
                request_body: request_body
              ),
            ["GET", "/api/v1/channels"] => Interfaces::Http::ChannelsEndpoint.new(
              list_channels: list_channels,
              cursor: Interfaces::Http::ChannelCursor.new
            ),
            ["POST", "/api/v1/publications/validate"] => Interfaces::Http::PublicationEndpoint.new(
              execute_publication: validate,
              request_body: request_body
            ),
            ["POST", "/api/v1/publications"] => Interfaces::Http::PublicationEndpoint.new(
              execute_publication: publish,
              request_body: request_body
            )
          },
          signed_routes: {
            ["POST", "/api/v1/ais/events"] => Interfaces::Http::AisEventEndpoint.new(
              verifier: Adapters::AisPermissionEventVerifier.new(
                issuer: AIS_ISSUER, audience: AIS_AUDIENCE, key_source: ais_key_source
              ),
              repository: publications, clock: clock
            )
          },
          logger: logger,
          request_id_factory: request_ids
        )
      rescue KeyError => error
        raise ConfigurationError.new(
          "hub.configuration.missing",
          "required environment value is missing: #{error.key}"
        )
      end

      private

      def delivery_secret_cipher
        Adapters::DeliverySecretCipher.from_rails
      end

      # The bot that receives the message is the one its client registered with
      # PUT /api/v1/delivery-endpoint; nothing about it comes from this process's environment.
      def trader_watch_delivery_endpoint(env, logger, clock, actors, body, endpoints)
        delivery = UseCases::DeliverTraderWatch.new(
          actors: actors, products: Adapters::ActiveRecordServicePrincipalRepository.new,
          instances: Adapters::ActiveRecordBotInstanceRepository.new,
          surfaces: Adapters::ActiveRecordTelegramSurfaceBindingRepository.new,
          porter: Adapters::SubprocessPorterGateway.new(
            command: command(env.fetch("PRISM_PORTER_COMMAND_JSON", '["prism-porter"]')), logger: logger
          ),
          bot: Adapters::PrincipalRoutedBotDeliveryGateway.new(endpoints: endpoints),
          clock: clock
        )
        lambda do |request, authorisation_context:|
          Interfaces::Http::JsonResponse.call(200, delivery.call(context: authorisation_context, document: body.parse(request)))
        end
      end

      def publication_routes(env, logger, clock, publications, gateway, body)
        rules = Interfaces::Http::PublicationRulesEndpoint.new(
          manage_publication_rules: UseCases::ManagePublicationRules.new(repository: publications, clock: clock),
          request_body: body
        )
        publish = UseCases::PublishSignal.new(
          repository: publications, execution_gateway: gateway, clock: clock,
          porter: Adapters::SubprocessPorterGateway.new(
            command: command(env.fetch("PRISM_PORTER_COMMAND_JSON", '["prism-porter"]')), logger: logger
          )
        )
        signal = lambda do |request, authorisation_context:|
          Interfaces::Http::JsonResponse.call(200, publish.call(
            context: authorisation_context, document: body.parse(request),
            request_id: request.env.fetch(Interfaces::Http::App::REQUEST_ID_KEY)
          ))
        end
        {
          ["PUT", "/api/v1/publication-rules"] => rules,
          ["GET", "/api/v1/publication-rules"] => rules,
          ["POST", "/api/v1/publication-signals"] => signal
        }
      end

      # Records need the state service. Without PRISM_STATE_SOCKET the routes do not exist, so a hub
      # that is not given the state still starts and everything else works.
      def record_routes(env, request_body)
        socket = env["PRISM_STATE_SOCKET"].to_s
        return {} if socket.empty?

        state = Adapters::UnixSocketStateGateway.new(socket_path: socket)
        admit = UseCases::AdmitRecord.new(state: state)
        act = UseCases::ActOnRecord.new(state: state)
        position_events = UseCases::ReadPositionEvents.new(state: state)
        {
          ["POST", "/api/v1/position-events"] => Interfaces::Http::RecordEndpoint.new(admit_record: position_events, operation: :call, request_body: request_body),
          ["POST", "/api/v1/records"] => Interfaces::Http::RecordEndpoint.new(admit_record: admit, operation: :issue, request_body: request_body),
          ["POST", "/api/v1/records/revise"] => Interfaces::Http::RecordEndpoint.new(admit_record: admit, operation: :revise, request_body: request_body),
          ["POST", "/api/v1/records/read"] => Interfaces::Http::RecordEndpoint.new(admit_record: admit, operation: :read, request_body: request_body),
          ["POST", "/api/v1/records/act"] => Interfaces::Http::RecordEndpoint.new(admit_record: act, operation: :call, request_body: request_body)
        }
      end

      def trader_watch_preview_endpoint(env, logger, clock, body)
        porter = Adapters::SubprocessPorterGateway.new(
          command: command(env.fetch("PRISM_PORTER_COMMAND_JSON", '["prism-porter"]')), logger: logger
        )
        service = UseCases::PreviewTraderWatch.new(
          products: Adapters::ActiveRecordServicePrincipalRepository.new, porter: porter, clock: clock
        )
        lambda do |request, authorisation_context:|
          Interfaces::Http::JsonResponse.call(200, service.call(context: authorisation_context, document: body.parse(request)))
        end
      end

      def lifecycle_endpoint(lifecycle, operation, request_body)
        Interfaces::Http::PersonalBotLifecycleEndpoint.new(lifecycle: lifecycle, operation: operation, request_body: request_body)
      end

      def alert_subscription_endpoint(subscription, operation, request_body)
        Interfaces::Http::PersonalAlertSubscriptionEndpoint.new(
          subscription: subscription,
          operation: operation,
          request_body: request_body
        )
      end

      # hub.v1: family products authenticate with AIS product tokens. The address of AIS is a fact
      # of the family, not a deployment setting. It is consulted only for a bearer that looks like
      # a JWT, and it can authenticate only a principal bound to a product (`ais_client_id`).
      def product_authentication(key_source)
        {
          product_token_verifier: Adapters::AisProductTokenVerifier.new(
            issuer: AIS_ISSUER,
            audience: AIS_AUDIENCE,
            key_source: key_source
          ),
          principal_repository: Adapters::ActiveRecordServicePrincipalRepository.new
        }
      end

      def legacy_authentication(env, channels)
        enabled = boolean(env.fetch("PRISM_HUB_LEGACY_TOKEN_ENABLED", "false"), "legacy token flag")
        return {} unless enabled
        {
          legacy_token: env.fetch("PRISM_HUB_API_TOKEN"),
          legacy_context: Domain::AuthorisationContext.new(
            principal_id: "legacy-global",
            capabilities: Domain::Capabilities::ALL,
            allowed_channel_ids: channels.all_ids
          )
        }
      end

      def build_gateway(env, logger)
        runner = Adapters::ProcessRunner.new(
          command: command(env.fetch("PRISM_RUNTIME_COMMAND_JSON", '["prism-runtime","--json"]')),
          environment: {"RUST_LOG" => env.fetch("PRISM_RUNTIME_LOG", "warn")},
          timeout_seconds: number(env.fetch("PRISM_RUNTIME_TIMEOUT_SECONDS", "10"), "runtime timeout")
        )
        Adapters::SubprocessExecutionGateway.new(runner: runner, logger: logger)
      end

      def execution_use_case(operation, channels:, gateway:)
        UseCases::ExecutePublication.new(operation: operation, channel_repository: channels, execution_gateway: gateway)
      end

      def command(source)
        value = JSON.parse(source)
        return value.freeze if value.is_a?(Array) && value.any? && value.all? { |part| part.is_a?(String) && !part.empty? }
        raise ConfigurationError.new("hub.prism.command.invalid", "PRISM_RUNTIME_COMMAND_JSON must be a non-empty JSON string array")
      rescue JSON::ParserError
        raise ConfigurationError.new("hub.prism.command.invalid_json", "PRISM_RUNTIME_COMMAND_JSON must contain valid JSON")
      end

      def boolean(source, label)
        return true if source == "true"
        return false if source == "false"
        raise ConfigurationError.new("hub.configuration.invalid_boolean", "#{label} must be true or false")
      end

      def integer(source, label)
        value = Integer(source, 10)
        return value if value.positive?
        raise ArgumentError
      rescue ArgumentError
        raise ConfigurationError.new("hub.configuration.invalid_integer", "#{label} must be a positive integer")
      end

      def number(source, label)
        value = Float(source)
        return value if value.positive?
        raise ArgumentError
      rescue ArgumentError
        raise ConfigurationError.new("hub.configuration.invalid_number", "#{label} must be a positive number")
      end
    end
  end
end
