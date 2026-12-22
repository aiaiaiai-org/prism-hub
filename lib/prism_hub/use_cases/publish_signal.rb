# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # Routes one product signal to the profiles its rules name: the rule decides whether, AIS's
    # permission whether it may, Porter how it reads, and Prism posts it.
    #
    # One artifact is posted at most once under a rule. A post whose outcome is unknown may be public, so
    # it is never tried again here. Hub keeps the artifact's id and the outcome, never its payload.
    class PublishSignal
      KEYS = %w[artifact expires_at observed_at].freeze
      ARTIFACT_KEYS = %w[artifact_id artifact_kind payload].freeze
      MAX_AGE_SECONDS = 86_400
      NOT_STARTED = "hub.prism.process.unavailable".freeze

      def initialize(repository:, porter:, execution_gateway:, clock:)
        @repository = repository
        @porter = porter
        @execution_gateway = execution_gateway
        @clock = clock
      end

      def call(context:, document:, request_id:)
        product = PublishingClient.product!(context, @repository)
        artifact, observed, expires = signal(document)
        rules = @repository.rules(principal_id: context.principal_id)
          .select { |stored| stored.rule.enabled? && stored.rule.artifact_kind == artifact.fetch("artifact_kind") }
        # Every rule is judged before anything is posted, so a malformed signal posts nothing.
        judged = rules.map { |stored| [stored, refusal(stored, artifact, observed)] }
        results = judged.map do |stored, reason|
          outcome = reason ? {"status" => "ineligible", "reason" => reason} : publish(stored, product, artifact, expires, request_id)
          {"profile" => stored.rule.profile.to_h}.merge(outcome)
        end
        {"artifact_id" => artifact.fetch("artifact_id"), "results" => results}
      end

      private

      def signal(document)
        invalid! unless document.keys.sort == KEYS
        artifact = document["artifact"]
        invalid! unless artifact.is_a?(Hash) && artifact.keys.sort == ARTIFACT_KEYS && artifact["payload"].is_a?(Hash)
        invalid! unless matches?(artifact["artifact_kind"], Domain::DeliveryIntent::ARTIFACT_KIND_PATTERN) &&
          matches?(artifact["artifact_id"], Domain::DeliveryIntent::ARTIFACT_ID_PATTERN)
        observed = utc_time(document["observed_at"])
        expires = utc_time(document["expires_at"])
        invalid! unless observed <= @clock.call && expires > observed && expires <= observed + MAX_AGE_SECONDS
        fresh!(expires)
        [artifact, observed, expires]
      end

      # A rule never reaches back before it was switched on, so enabling one posts no history.
      def refusal(stored, artifact, observed)
        stored.rule.refusal(artifact.fetch("payload")) || ("before_rule" if observed < stored.enabled_at)
      end

      def publish(stored, product, artifact, expires, request_id)
        known = @repository.existing(rule_id: stored.id, artifact_id: artifact.fetch("artifact_id"))
        return state(known) if known

        text = present(stored.rule, artifact)
        fresh!(expires)
        claim = @repository.claim(
          rule_id: stored.id, product: product, artifact_id: artifact.fetch("artifact_id"), occurred_at: @clock.call
        )
        return state(claim) unless claim.state == "claimed"

        dispatch(claim, stored.rule, text, request_id)
      end

      def present(rule, artifact)
        channel = rule.profile.channel
        intent = @porter.build_delivery_intent(
          artifact: artifact.merge("artifact_kind" => rule.presentation_kind),
          routes: [{
            "artifact_kind" => rule.presentation_kind,
            "logical_context" => {"workspace" => "publication", "channel" => channel.id}
          }],
          chunk_max_chars: rule.profile.text_max_chars
        )
        return intent.text if intent.chunks.length == 1

        raise InputError.new("hub.publication_signal.too_long", "the presentation does not fit one post")
      end

      def dispatch(claim, rule, text, request_id)
        outcome = begin
          read_outcome(@execution_gateway.execute(envelope(claim, rule, text, request_id)))
        rescue ExecutionUnavailableError => error
          {status: error.code == NOT_STARTED ? "failed" : "outcome_unknown", error_code: error.code}
        end
        @repository.finish(publication_id: claim.publication_id, occurred_at: @clock.call, **outcome)
        {"status" => outcome[:status], "url" => outcome[:external_url], "error_code" => outcome[:error_code]}.compact
      end

      def envelope(claim, rule, text, request_id)
        channel = rule.profile.channel
        draft = Domain::PublicationDraft.from_hash(
          "variants" => [{
            "id" => "post", "locale" => rule.locale, "format" => "post", "body" => {"text" => text},
            "provenance" => {"kind" => "deterministic_transform"}
          }],
          "targets" => [{"id" => "profile", "channel_id" => channel.id, "selection" => {"mode" => "exact", "variant_id" => "post"}}]
        )
        {
          "protocol_version" => "prism-execution.v1", "request_id" => request_id, "operation" => "publish",
          "payload" => draft.prism_payload(idempotency_key: "signal:#{claim.publication_id}", channels: {channel.id => channel})
        }
      end

      # Published needs a receipt, and failed a definite failure. Anything else may be public.
      def read_outcome(response)
        outcomes = response.dig("result", "data", "outcomes") if response["status"] == "ok"
        outcome = outcomes.is_a?(Array) && outcomes.length == 1 ? outcomes.first : nil
        return {status: "outcome_unknown", error_code: "hub.prism.outcome.unreadable"} unless outcome.is_a?(Hash)

        receipt = outcome["receipt"]
        if outcome["status"] == "published" && receipt.is_a?(Hash)
          return {status: "published", external_id: receipt["external_id"], external_url: receipt["external_url"]}
        end

        error = outcome["error"]
        definite = %w[failed skipped].include?(outcome["status"]) && error.is_a?(Hash) && error["class"] != "outcome_unknown"
        {status: definite ? "failed" : "outcome_unknown", error_code: error.is_a?(Hash) ? error["code"] : nil}
      end

      def state(claim)
        settled = %w[publishing published outcome_unknown].include?(claim.state)
        return {"status" => "ineligible", "reason" => claim.state} unless settled

        {"status" => claim.state, "url" => claim.external_url}.compact
      end

      def matches?(value, pattern)
        value.is_a?(String) && pattern.match?(value)
      end

      def utc_time(value)
        invalid! unless value.is_a?(String) && value.end_with?("Z")
        Time.iso8601(value)
      rescue ArgumentError
        invalid!
      end

      def fresh!(expires)
        raise InputError.new("hub.publication_signal.expired", "the signal has expired") unless expires > @clock.call
      end

      def invalid!
        raise InputError.new("hub.publication_signal.invalid", "invalid publication signal")
      end
    end
  end
end
