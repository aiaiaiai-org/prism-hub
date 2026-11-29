# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    class ActiveRecordDeliveryEndpointRepository < Ports::DeliveryEndpointRepository
      def initialize(cipher:)
        @cipher = cipher
      end

      def save(endpoint:, occurred_at:)
        raise InputError.new("hub.delivery_endpoint.invalid", "a delivery endpoint is required") unless endpoint.is_a?(Domain::DeliveryEndpoint)

        ::ActiveRecord::Base.transaction do
          principal = ActiveRecordRecords::ServicePrincipal.lock.find_by(identifier: endpoint.principal_id)
          raise ServicePrincipalNotFoundError.new("hub.service_principal.not_found", "service principal was not found") unless principal

          record = ActiveRecordRecords::DeliveryEndpoint.lock.find_or_initialize_by(service_principal_id: principal.id)
          record.update!(
            origin: endpoint.origin,
            path_prefix: endpoint.path_prefix,
            secret_ciphertext: @cipher.encrypt(endpoint.secret),
            updated_at: occurred_at
          )
          [endpoint, record.updated_at.utc]
        end
      end

      def find(principal_id:)
        record = ActiveRecordRecords::DeliveryEndpoint
          .joins(:service_principal)
          .find_by(service_principals: {identifier: String(principal_id)})
        record && [to_domain(record, String(principal_id)), record.updated_at.utc]
      end

      def find_for_bot_instance(bot_instance_id:)
        reference = String(bot_instance_id)
        return nil unless reference.match?(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/)

        instance = ActiveRecordRecords::BotInstance.includes(service_principal: :delivery_endpoint).find_by(id: reference)
        record = instance&.service_principal&.delivery_endpoint
        record && to_domain(record, instance.service_principal.identifier)
      end

      def delete(principal_id:)
        principal = ActiveRecordRecords::ServicePrincipal.find_by(identifier: String(principal_id))
        return false unless principal

        ActiveRecordRecords::DeliveryEndpoint.where(service_principal_id: principal.id).delete_all.positive?
      end

      private

      def to_domain(record, principal_id)
        Domain::DeliveryEndpoint.new(
          principal_id: principal_id,
          origin: record.origin,
          path_prefix: record.path_prefix,
          secret: @cipher.decrypt(record.secret_ciphertext)
        )
      end
    end
  end
end
