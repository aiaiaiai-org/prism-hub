# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    class DeliverTraderWatch < PreviewTraderWatch
      def initialize(products:, instances:, surfaces:, actors:, porter:, bot:, clock:)
        super(products: products, porter: porter, clock: clock)
        @instances, @surfaces, @actors = instances, surfaces, actors
        @bot = bot
      end

      def call(context:, document:)
        authorize!(context)
        invalid! unless document.keys.sort == %w[artifact expires_at workspace_id]
        workspace = document["workspace_id"]
        invalid! unless workspace.is_a?(String) && Domain::Channel::REFERENCE_PATTERN.match?(workspace)
        artifact, expires = fresh_artifact(document)
        binding = private_binding(context, workspace)
        intent = @porter.build_delivery_intent(artifact: artifact,
          routes: [{"artifact_kind" => artifact.fetch("artifact_kind"), "logical_context" => binding.logical_context}],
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
    end
  end
end
