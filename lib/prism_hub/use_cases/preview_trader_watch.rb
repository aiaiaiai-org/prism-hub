# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    class PreviewTraderWatch
      CHANNEL = "market.trader-watch".freeze
      KIND = "trading.lead-opening".freeze

      def initialize(products:, porter:, clock:)
        @products, @porter, @clock = products, porter, clock
      end

      def call(context:, document:)
        authorize!(context)
        invalid! unless document.keys.sort == %w[artifact expires_at]
        artifact, expires = fresh_artifact(document)
        route = {"artifact_kind" => KIND, "logical_context" => {"workspace" => "preview", "channel" => CHANNEL}}
        @porter.build_delivery_intent(artifact: artifact, routes: [route], chunk_max_chars: Domain::TelegramSurfaceBinding::TEXT_MAX_CHARS)
        fresh!(expires)
        {"status" => "rendered", "artifact_id" => artifact.fetch("artifact_id")}
      end

      private

      def authorize!(context)
        market = @products.authorise_product(product_id: "0xda-market")
        deny! unless market && market.principal_id == context.principal_id &&
          context.allows_capability?(Domain::Capabilities::TRADER_WATCH_DELIVER)
      end

      def fresh_artifact(document)
        artifact = document["artifact"]
        invalid! unless artifact.is_a?(Hash) && artifact.keys.sort == %w[artifact_id artifact_kind payload] &&
          artifact["artifact_kind"] == KIND && /\Atrading-lab-lead-opening-[1-9]\d{0,18}\z/.match?(artifact["artifact_id"].to_s) &&
          artifact["payload"].is_a?(Hash) && artifact["payload"]["schema_version"] == "trading-lab.lead-opening.v1"
        expires = utc_time(document["expires_at"])
        observed = utc_time(artifact["payload"]["observed_at"])
        invalid! unless observed <= @clock.call && expires > observed && expires <= observed + 900
        fresh!(expires)
        [artifact, expires]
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
