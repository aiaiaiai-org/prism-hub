# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    class DeliverTraderWatch < PreviewTraderWatch
      CLOSE_KIND = "trading.lead-close".freeze
      # Kinds that may change a message the bot sent earlier: a position's close replaces its card, and
      # a page of a trader's trades replaces the page before it.
      EDITABLE_KINDS = [CLOSE_KIND, "trading.trader-trades"].freeze
      def initialize(products:, instances:, surfaces:, actors:, porter:, bot:, clock:)
        super(products: products, porter: porter, clock: clock)
        @instances, @surfaces, @actors = instances, surfaces, actors
        @bot = bot
      end

      def call(context:, document:)
        authorize!(context)
        invalid! unless (%w[artifact expires_at workspace_id] - document.keys).empty? && (document.keys - %w[artifact expires_at workspace_id offers edit_message_id]).empty?
        workspace = document["workspace_id"]
        invalid! unless workspace.is_a?(String) && Domain::Channel::REFERENCE_PATTERN.match?(workspace)
        artifact, expires = fresh_artifact(document)
        binding = private_binding(context, workspace)
        intent = @porter.build_delivery_intent(artifact: artifact,
          routes: [{"artifact_kind" => artifact.fetch("artifact_kind"), "logical_context" => binding.logical_context}],
          chunk_max_chars: binding.text_max_chars)
        binding = private_binding(context, workspace)
        fresh!(expires)
        @bot.deliver(intent: intent, binding: binding, **view(document))
        {"status" => "sent", "artifact_id" => artifact.fetch("artifact_id")}
      end

      private

      # A view is passed only when there is something for the bot to do with it, so a plain delivery
      # reaches the bot exactly as it always did. `offers` are drawn by the bot; `edit_message_id` makes
      # the delivery change a message the bot sent earlier in the same chat, so one card can follow a
      # position from opening to close. The hub never learns what the message showed.
      #
      # Only a close or a page of trades may change an earlier message: a position's card is replaced by its
      # end, a page by the next, never by a new opening or a losing streak. Which message is what is known
      # only to the bot that drew it, so the bot refuses an id that is not its own message of that sort in
      # that chat; the hub delivers only to the bound private chat, so no other chat's message can be reached.
      def view(document)
        return {} unless document.key?("offers") || document.key?("edit_message_id")
        if document.key?("edit_message_id") && !EDITABLE_KINDS.include?(document.dig("artifact", "artifact_kind"))
          raise InputError.new("hub.trader_watch.edit.invalid", "only a close or a page of trades may change an earlier message")
        end

        {view: Domain::DeliveryView.new(offers: document.fetch("offers", []), edit_message_id: document["edit_message_id"])}
      end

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
