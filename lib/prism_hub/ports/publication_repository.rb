# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Ports
    # Permissions as AIS states them, the rules products register, and one record per publication.
    class PublicationRepository
      # A rule as stored: `enabled_at` is when it was last switched on.
      StoredRule = Data.define(:id, :rule, :enabled_at)
      # `state` is claimed, or why there is nothing to do: an existing publication's status, or a refusal.
      Claim = Data.define(:state, :publication_id, :external_url)

      # Keeps the permission unless a newer revision is already known.
      def apply_permission(permission:, occurred_at:)
        raise NotImplementedError
      end

      # The AIS product a client authenticates as, or nil.
      def product_of(principal_id:)
        raise NotImplementedError
      end

      def permitted_profiles(product:)
        raise NotImplementedError
      end

      # Creates or replaces the client's rule for that kind and profile. Raises AuthorisationError when it
      # would be enabled without a standing permission.
      def save_rule(principal_id:, product:, rule:, occurred_at:)
        raise NotImplementedError
      end

      def rules(principal_id:)
        raise NotImplementedError
      end

      # The publication of this artifact under this rule, as a Claim, or nil.
      def existing(rule_id:, artifact_id:)
        raise NotImplementedError
      end

      # Checks the rule and the permission again and takes the one right to publish, atomically.
      def claim(rule_id:, product:, artifact_id:, occurred_at:)
        raise NotImplementedError
      end

      def finish(publication_id:, status:, occurred_at:, external_id: nil, external_url: nil, error_code: nil)
        raise NotImplementedError
      end
    end
  end
end
