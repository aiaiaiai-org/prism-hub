# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Domain
    # A person's social profile as a destination: what AIS verified, and how Prism addresses it.
    # Account ids are scoped to the provider app that read them, so the app is part of the name.
    PublicationProfile = Data.define(:provider, :app_id, :account_id) do
      def self.from_hash(value)
        unless value.is_a?(Hash) && value.keys.sort == %w[account_id app_id provider]
          raise InputError.new("hub.publication_profile.invalid", "a profile needs exactly provider, app_id and account_id")
        end

        new(provider: value["provider"], app_id: value["app_id"], account_id: value["account_id"])
      end

      def initialize(provider:, app_id:, account_id:)
        valid = provider.is_a?(String) && provider.match?(/\A[a-z][a-z0-9_]{0,31}\z/) &&
          [app_id, account_id].all? { |id| id.is_a?(String) && id.match?(/\A[0-9]{1,32}\z/) }
        raise InputError.new("hub.publication_profile.invalid", "the profile reference is invalid") unless valid

        super
      end

      def to_h
        {"provider" => provider, "app_id" => app_id, "account_id" => account_id}
      end

      def supported?
        PublicationProfile::DESTINATIONS.key?(provider)
      end

      def text_max_chars
        PublicationProfile::DESTINATIONS.fetch(provider).fetch(:text_max_chars)
      end

      # Prism resolves the opaque reference to the account and its credential inside its own adapter.
      def channel
        reference = "#{provider}:#{app_id}:#{account_id}"
        Channel.new(
          id: reference, label: reference, channel_ref: reference, credential_ref: reference,
          provider_id: PublicationProfile::DESTINATIONS.fetch(provider).fetch(:provider_id),
          capabilities: ChannelCapabilities.new(formats: ["post"], media_kinds: [], text: true)
        )
      end
    end

    # The providers Prism can post a text to, by the name AIS gives them.
    PublicationProfile::DESTINATIONS = {
      "threads" => {provider_id: "meta.threads", text_max_chars: 500}.freeze
    }.freeze

    # What AIS last said about one product and one profile. `subject` is the person, as AIS names them
    # to Hub alone.
    ProfilePermission = Data.define(:product, :subject, :allowed, :revision, :profile, :username)
  end
end
