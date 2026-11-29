# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    class DeliverTraderWatch
      CHANNEL = "market.trader-watch".freeze
      KIND = "trading.lead-opening".freeze

      def initialize(products:, instances:, surfaces:, actors:, porter:, bot:, clock:)
        @products, @instances, @surfaces, @actors = products, instances, surfaces, actors
        @porter, @bot, @clock = porter, bot, clock
      end

      def call(context:, document:)
        market = @products.authorise_product(product_id: "0xda-market")
        deny! unless market && market.principal_id == context.principal_id &&
          context.allows_capability?(Domain::Capabilities::TRADER_WATCH_DELIVER)
        invalid! unless document.keys.sort == %w[artifact expires_at workspace_id]
        workspace = document["workspace_id"]
        invalid! unless workspace.is_a?(String) && Domain::Channel::REFERENCE_PATTERN.match?(workspace)
        artifact = document["artifact"]
        invalid! unless artifact.is_a?(Hash) && artifact.keys.sort == %w[artifact_id artifact_kind payload] &&
          artifact["artifact_kind"] == KIND && /\Atrading-lab-lead-opening-[1-9]\d{0,18}\z/.match?(artifact["artifact_id"].to_s) &&
          artifact["payload"].is_a?(Hash) && artifact["payload"]["schema_version"] == "trading-lab.lead-opening.v1"
        expires = utc_time(document["expires_at"])
        observed = utc_time(artifact["payload"]["observed_at"])
        invalid! unless observed <= @clock.call && expires > observed && expires <= observed + 900
        fresh!(expires)
        binding = private_binding(context, workspace)
        intent = @porter.build_delivery_intent(artifact: artifact, routes: [{"artifact_kind" => KIND, "logical_context" => binding.logical_context}],
          chunk_max_chars: binding.text_max_chars)
        binding = private_binding(context, workspace)
        fresh!(expires)
        @bot.deliver(intent: intent, binding: binding)
        {"status" => "sent", "artifact_id" => artifact.fetch("artifact_id")}
      end

      private

      def private_binding(context, workspace)
        binding = @surfaces.find_by_logical_context(workspace_id: workspace, logical_channel: CHANNEL)
        instance = @instances.find(principal_id: context.principal_id, workspace_id: workspace)
        deny! unless binding&.active? && instance&.active? && binding.bot_instance_id == instance.id &&
          binding.workspace_id == workspace && binding.logical_channel == CHANNEL &&
          binding.chat_id.positive? && binding.message_thread_id.nil?
        actor = @actors.call(authorisation_context: context, provider: "telegram", provider_scope: "global",
          subject_id: binding.chat_id.to_s)
        deny! unless actor.workspace_id == workspace && actor.user_identity.id == binding.created_by_user_identity_id
        binding
      end

      def utc_time(value)
        invalid! unless value.is_a?(String) && value.end_with?("Z")
        Time.iso8601(value)
      rescue ArgumentError
        invalid!
      end

      def fresh!(expires)
        raise InputError.new("hub.trader_watch.expired", "the opening has expired") unless expires > @clock.call
      end

      def deny!
        raise AuthorisationError.new("hub.trader_watch.denied", "private delivery is unavailable for this recipient")
      end

      def invalid!
        raise InputError.new("hub.trader_watch.invalid", "invalid Trading Lab opening")
      end
    end
  end
end
