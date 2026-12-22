# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Domain
    # One product's standing order: post an artifact of this kind to this profile when its metric is
    # strictly above the threshold. All of it is the product's data; Hub knows no product, no metric and
    # no threshold of its own.
    class PublicationRule
      KEYS = %w[above artifact_kind daily_limit enabled locale metric presentation_kind profile].freeze
      METRIC_PATTERN = /\A[a-z][a-z0-9_]{0,63}\z/
      DECIMAL_PATTERN = /\A-?[0-9]{1,12}(?:\.[0-9]{1,12})?\z/
      LOCALE_PATTERN = /\A[a-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,3}\z/
      DAILY_LIMITS = (1..50)

      attr_reader :artifact_kind, :presentation_kind, :metric, :above, :locale, :daily_limit, :profile

      def self.from_hash(value)
        invalid!("a publication rule needs exactly #{KEYS.join(", ")}") unless value.is_a?(Hash) && value.keys.sort == KEYS

        new(
          artifact_kind: value["artifact_kind"], presentation_kind: value["presentation_kind"],
          metric: value["metric"], above: value["above"], locale: value["locale"],
          daily_limit: value["daily_limit"], enabled: value["enabled"],
          profile: PublicationProfile.from_hash(value["profile"])
        )
      end

      def self.invalid!(message)
        raise InputError.new("hub.publication_rule.invalid", message)
      end

      def initialize(artifact_kind:, presentation_kind:, metric:, above:, locale:, daily_limit:, enabled:, profile:)
        @artifact_kind = matching(artifact_kind, DeliveryIntent::ARTIFACT_KIND_PATTERN, "artifact_kind")
        @presentation_kind = matching(presentation_kind, DeliveryIntent::ARTIFACT_KIND_PATTERN, "presentation_kind")
        @metric = matching(metric, METRIC_PATTERN, "metric")
        @above = matching(above, DECIMAL_PATTERN, "above")
        @locale = matching(locale, LOCALE_PATTERN, "locale")
        self.class.invalid!("daily_limit is out of range") unless daily_limit.is_a?(Integer) && DAILY_LIMITS.cover?(daily_limit)
        self.class.invalid!("enabled must be a boolean") unless [true, false].include?(enabled)
        self.class.invalid!("this provider cannot be posted to") unless profile.supported?
        @daily_limit, @enabled, @profile = daily_limit, enabled, profile
        freeze
      end

      def enabled?
        @enabled
      end

      # Nil when the payload qualifies, else why it does not. A missing metric is unknown, never zero.
      def refusal(payload)
        value = payload[metric]
        return "not_measured" if value.nil?

        unless value.is_a?(String) && DECIMAL_PATTERN.match?(value)
          raise InputError.new("hub.publication_signal.invalid", "the metric must be a decimal string")
        end

        Rational(value) > Rational(above) ? nil : "not_above_threshold"
      end

      def to_h
        {
          "artifact_kind" => artifact_kind, "presentation_kind" => presentation_kind, "metric" => metric,
          "above" => above, "locale" => locale, "daily_limit" => daily_limit, "enabled" => enabled?,
          "profile" => profile.to_h
        }
      end

      private

      def matching(value, pattern, field)
        return value.dup.freeze if value.is_a?(String) && value.length <= 128 && pattern.match?(value)

        self.class.invalid!("#{field} is invalid")
      end
    end
  end
end
