# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    class ActiveRecordPublicationRepository < Ports::PublicationRepository
      # Every state in which a post is, or may be, public. Only a failed one may be tried again.
      SETTLED = %w[publishing published outcome_unknown].freeze
      DAY_SECONDS = 86_400

      def apply_permission(permission:, occurred_at:)
        ActiveRecordRecords::ProfilePermission.connection.exec_update(<<~SQL, "profile permission", permission_values(permission, occurred_at))
          INSERT INTO profile_permissions
            (product, provider, app_id, account_id, subject, username, allowed, revision, created_at, updated_at)
          VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $9)
          ON CONFLICT (product, provider, app_id, account_id) DO UPDATE
          SET subject = EXCLUDED.subject, username = EXCLUDED.username, allowed = EXCLUDED.allowed,
            revision = EXCLUDED.revision, updated_at = EXCLUDED.updated_at
          WHERE profile_permissions.revision < EXCLUDED.revision
        SQL
        nil
      end

      def product_of(principal_id:)
        ActiveRecordRecords::ServicePrincipal.where(identifier: String(principal_id), status: "active").pick(:ais_client_id)
      end

      def permitted_profiles(product:)
        ActiveRecordRecords::ProfilePermission.where(product: product, allowed: true)
          .order(:provider, :app_id, :account_id).map do |record|
          Domain::ProfilePermission.new(
            product: record.product, subject: record.subject, allowed: true, revision: record.revision,
            profile: profile(record), username: record.username
          )
        end
      end

      def save_rule(principal_id:, product:, rule:, occurred_at:)
        ::ActiveRecord::Base.transaction do
          principal = ActiveRecordRecords::ServicePrincipal.lock.find_by!(identifier: String(principal_id))
          record = ActiveRecordRecords::PublicationRule.lock.find_or_initialize_by(
            service_principal_id: principal.id, artifact_kind: rule.artifact_kind, **rule.profile.to_h.transform_keys(&:to_sym)
          )
          subject = standing_subject(product, rule.profile)
          if rule.enabled? && subject.nil?
            raise AuthorisationError.new("hub.publication_rule.not_permitted", "the person has not permitted this profile")
          end

          enabled_at = nil
          if rule.enabled?
            enabled_at = (record.enabled_at if record.permission_subject == subject) || occurred_at
          end
          record.update!(
            presentation_kind: rule.presentation_kind, metric: rule.metric, above: rule.above, locale: rule.locale,
            daily_limit: rule.daily_limit, enabled_at: enabled_at, permission_subject: rule.enabled? ? subject : nil
          )
          stored(record)
        end
      end

      def rules(principal_id:)
        ActiveRecordRecords::PublicationRule.joins(:service_principal)
          .where(service_principals: {identifier: String(principal_id)})
          .order(:artifact_kind, :provider, :app_id, :account_id).map { |record| stored(record) }
      end

      def existing(rule_id:, artifact_id:)
        record = ActiveRecordRecords::SignalPublication
          .find_by(publication_rule_id: rule_id, artifact_id: artifact_id, status: SETTLED)
        record && settled(record)
      end

      # The rule row serialises publications under it; the permission row makes a revocation Hub has
      # already accepted win over a claim that comes after it.
      def claim(rule_id:, product:, artifact_id:, occurred_at:)
        ::ActiveRecord::Base.transaction do
          rule = ActiveRecordRecords::PublicationRule.lock.find(rule_id)
          record = ActiveRecordRecords::SignalPublication
            .find_or_initialize_by(publication_rule_id: rule.id, artifact_id: artifact_id)
          next settled(record) if SETTLED.include?(record.status)
          next refused("rule_disabled") if rule.enabled_at.nil?

          subject = standing_subject(product, profile(rule), lock: true)
          next refused("not_permitted") if subject.nil? || subject != rule.permission_subject
          next refused("daily_limit") if published_since(rule, occurred_at - DAY_SECONDS) >= rule.daily_limit

          record.update!(status: "publishing", claimed_at: occurred_at, error_code: nil)
          Claim.new(state: "claimed", publication_id: record.id, external_url: nil)
        end
      end

      def finish(publication_id:, status:, occurred_at:, external_id: nil, external_url: nil, error_code: nil)
        ActiveRecordRecords::SignalPublication.where(id: publication_id, status: "publishing").update_all(
          status: status, external_id: external_id, external_url: external_url, error_code: error_code, updated_at: occurred_at
        )
        nil
      end

      private

      def permission_values(permission, occurred_at)
        [
          permission.product, permission.profile.provider, permission.profile.app_id, permission.profile.account_id,
          permission.subject, permission.username, permission.allowed, permission.revision, occurred_at
        ]
      end

      def standing_subject(product, profile, lock: false)
        scope = ActiveRecordRecords::ProfilePermission
          .where(product: product, allowed: true, **profile.to_h.transform_keys(&:to_sym))
        scope = scope.lock("FOR SHARE") if lock
        scope.first&.subject
      end

      def published_since(rule, time)
        ActiveRecordRecords::SignalPublication
          .where(publication_rule_id: rule.id, status: SETTLED).where("claimed_at > ?", time).count
      end

      def settled(record)
        Claim.new(state: record.status, publication_id: record.id, external_url: record.external_url)
      end

      def refused(reason)
        Claim.new(state: reason, publication_id: nil, external_url: nil)
      end

      def profile(record)
        Domain::PublicationProfile.new(provider: record.provider, app_id: record.app_id, account_id: record.account_id)
      end

      def stored(record)
        rule = Domain::PublicationRule.new(
          artifact_kind: record.artifact_kind, presentation_kind: record.presentation_kind, metric: record.metric,
          above: record.above, locale: record.locale, daily_limit: record.daily_limit,
          enabled: !record.enabled_at.nil?, profile: profile(record)
        )
        StoredRule.new(id: record.id, rule: rule, enabled_at: record.enabled_at)
      end
    end
  end
end
