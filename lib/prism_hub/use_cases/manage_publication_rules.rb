# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module UseCases
    # A product registers, replaces and reads its own publication rules, and sees which profiles people
    # let it publish to. The permission itself comes only from AIS.
    class ManagePublicationRules
      def initialize(repository:, clock:)
        @repository = repository
        @clock = clock
      end

      def save(context:, document:)
        product = PublishingClient.product!(context, @repository)
        rule = Domain::PublicationRule.from_hash(document)
        saved = @repository.save_rule(principal_id: context.principal_id, product: product, rule: rule, occurred_at: @clock.call)
        saved.rule.to_h
      end

      def list(context:)
        product = PublishingClient.product!(context, @repository)
        {
          "rules" => @repository.rules(principal_id: context.principal_id).map { |stored| stored.rule.to_h },
          "profiles" => @repository.permitted_profiles(product: product).map do |permission|
            permission.profile.to_h.merge("username" => permission.username)
          end
        }
      end
    end

    # A client that may publish: one with the capability, bound to an AIS product, because AIS gives its
    # permissions to products.
    module PublishingClient
      module_function

      def product!(context, repository)
        allowed = context.allows_capability?(Domain::Capabilities::PUBLICATIONS_PUBLISH)
        product = allowed ? repository.product_of(principal_id: context.principal_id) : nil
        return product if product

        raise AuthorisationError.new("hub.publication_rule.denied", "this client may not publish to connected profiles")
      end
    end
  end
end
