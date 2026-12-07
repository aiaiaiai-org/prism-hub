# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require "digest"
require "json"

module PrismHub
  module UseCases
    # Builds the delivery intent one artifact would get, for an operator to inspect.
    # The caller names the logical context; Hub resolves no recipient and writes no outbox entry.
    class PreviewDeliveryIntent
      def initialize(porter_gateway:)
        @build = BuildDeliveryIntent.new(porter_gateway: porter_gateway)
      end

      def call(artifact_kind:, payload:, logical_context:)
        artifact = {
          "artifact_kind" => artifact_kind,
          "artifact_id" => "preview-#{Digest::SHA256.hexdigest(JSON.generate(payload))}",
          "payload" => payload
        }
        @build.call(artifact: artifact, routes: [{"artifact_kind" => artifact_kind, "logical_context" => logical_context}])
      end
    end
  end
end
