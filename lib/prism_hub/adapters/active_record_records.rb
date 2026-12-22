# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    module ActiveRecordRecords
      class Workspace < ::ActiveRecord::Base
        self.table_name = "workspaces"

        has_many :workspace_memberships,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::WorkspaceMembership",
          inverse_of: :workspace,
          dependent: :restrict_with_exception
        has_many :bot_instances,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstance",
          inverse_of: :workspace,
          dependent: :restrict_with_exception
        has_many :telegram_surface_bindings,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::TelegramSurfaceBinding",
          inverse_of: :workspace,
          dependent: :restrict_with_exception
        has_many :alert_subscriptions,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::AlertSubscription",
          inverse_of: :workspace,
          dependent: :restrict_with_exception
      end

      class ServicePrincipal < ::ActiveRecord::Base
        self.table_name = "service_principals"

        has_many :client_credentials,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ClientCredential",
          inverse_of: :service_principal,
          dependent: :delete_all
        has_many :capability_grants,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::CapabilityGrant",
          inverse_of: :service_principal,
          dependent: :delete_all
        has_many :channel_grants,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ChannelGrant",
          inverse_of: :service_principal,
          dependent: :delete_all
        has_many :bot_instances,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstance",
          inverse_of: :service_principal,
          dependent: :restrict_with_exception
        has_one :delivery_endpoint,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint",
          inverse_of: :service_principal,
          dependent: :delete
      end

      class DeliveryEndpoint < ::ActiveRecord::Base
        self.table_name = "delivery_endpoints"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal",
          inverse_of: :delivery_endpoint
      end

      class ProfilePermission < ::ActiveRecord::Base
        self.table_name = "profile_permissions"
      end

      class PublicationRule < ::ActiveRecord::Base
        self.table_name = "publication_rules"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal"
      end

      class SignalPublication < ::ActiveRecord::Base
        self.table_name = "signal_publications"
      end

      class ClientCredential < ::ActiveRecord::Base
        self.table_name = "client_credentials"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal",
          inverse_of: :client_credentials
      end

      class CapabilityGrant < ::ActiveRecord::Base
        self.table_name = "capability_grants"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal",
          inverse_of: :capability_grants
      end

      class ChannelGrant < ::ActiveRecord::Base
        self.table_name = "channel_grants"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal",
          inverse_of: :channel_grants
      end

      class MailProviderCredential < ::ActiveRecord::Base
        self.table_name = "mail_provider_credentials"
      end

      class UserIdentity < ::ActiveRecord::Base
        self.table_name = "user_identities"

        has_many :provider_identity_bindings,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ProviderIdentityBinding",
          inverse_of: :user_identity,
          dependent: :restrict_with_exception
        has_many :workspace_memberships,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::WorkspaceMembership",
          inverse_of: :user_identity,
          dependent: :restrict_with_exception
        has_many :social_account_accesses,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::SocialAccountAccess",
          inverse_of: :user_identity,
          dependent: :restrict_with_exception
        has_many :social_accounts,
          through: :social_account_accesses
        has_many :bot_instance_lifecycle_events,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstanceLifecycleEvent",
          foreign_key: :actor_user_identity_id,
          inverse_of: :actor_user_identity,
          dependent: :restrict_with_exception
        has_many :created_telegram_surface_bindings,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::TelegramSurfaceBinding",
          foreign_key: :created_by_user_identity_id,
          inverse_of: :created_by_user_identity,
          dependent: :restrict_with_exception
        has_many :revoked_telegram_surface_bindings,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::TelegramSurfaceBinding",
          foreign_key: :revoked_by_user_identity_id,
          inverse_of: :revoked_by_user_identity,
          dependent: :restrict_with_exception
      end

      class ProviderIdentityBinding < ::ActiveRecord::Base
        self.table_name = "provider_identity_bindings"

        belongs_to :user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :provider_identity_bindings
      end

      class SocialAccount < ::ActiveRecord::Base
        self.table_name = "social_accounts"

        has_many :social_account_accesses,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::SocialAccountAccess",
          inverse_of: :social_account,
          dependent: :restrict_with_exception
        has_many :user_identities,
          through: :social_account_accesses
      end

      class SocialAccountAccess < ::ActiveRecord::Base
        self.table_name = "social_account_accesses"

        belongs_to :social_account,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::SocialAccount",
          inverse_of: :social_account_accesses
        belongs_to :user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :social_account_accesses
      end

      class WorkspaceMembership < ::ActiveRecord::Base
        self.table_name = "workspace_memberships"

        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace",
          inverse_of: :workspace_memberships
        belongs_to :user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :workspace_memberships
      end

      class BotInstance < ::ActiveRecord::Base
        self.table_name = "bot_instances"

        belongs_to :service_principal,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal",
          inverse_of: :bot_instances
        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace",
          inverse_of: :bot_instances
        has_many :lifecycle_events,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstanceLifecycleEvent",
          inverse_of: :bot_instance,
          dependent: :restrict_with_exception
        has_many :telegram_surface_bindings,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::TelegramSurfaceBinding",
          inverse_of: :bot_instance,
          dependent: :restrict_with_exception
      end

      class AlertSubscription < ::ActiveRecord::Base
        self.table_name = "alert_subscriptions"

        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace",
          inverse_of: :alert_subscriptions
      end

      class SignalEvidence < ::ActiveRecord::Base
        self.table_name = "signal_evidence"
      end

      class SignalThreatRecord < ::ActiveRecord::Base
        self.table_name = "signal_threat_records"
      end

      class SignalSourceCursor < ::ActiveRecord::Base
        self.table_name = "signal_source_cursors"
      end

      class SignalBoard < ::ActiveRecord::Base
        self.table_name = "signal_boards"

        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace"
      end

      class SignalAlertDelivery < ::ActiveRecord::Base
        self.table_name = "signal_alert_deliveries"

        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace"
      end

      class BotInstanceLifecycleEvent < ::ActiveRecord::Base
        self.table_name = "bot_instance_lifecycle_events"

        belongs_to :bot_instance,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstance",
          inverse_of: :lifecycle_events
        belongs_to :actor_user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :bot_instance_lifecycle_events
      end

      class TelegramSurfaceBinding < ::ActiveRecord::Base
        self.table_name = "telegram_surface_bindings"

        belongs_to :workspace,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::Workspace",
          inverse_of: :telegram_surface_bindings
        belongs_to :bot_instance,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::BotInstance",
          inverse_of: :telegram_surface_bindings
        belongs_to :created_by_user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :created_telegram_surface_bindings
        belongs_to :revoked_by_user_identity,
          class_name: "PrismHub::Adapters::ActiveRecordRecords::UserIdentity",
          inverse_of: :revoked_telegram_surface_bindings,
          optional: true
      end

      class DeliveryOutboxEntry < ::ActiveRecord::Base
        self.table_name = "delivery_outbox_entries"
      end
    end
  end
end
