# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

module PrismHub
  module Adapters
    # Seals the delivery secrets clients register. The key is derived from Hub's own
    # SECRET_KEY_BASE (Rails' key generator, a fixed salt), so no new deployment secret exists.
    # Rotating SECRET_KEY_BASE makes the stored secrets unreadable: clients register again.
    class DeliverySecretCipher
      PURPOSE = "prism-hub.delivery-secret.v1".freeze
      SALT = "prism-hub.delivery-endpoint".freeze
      KEY_BYTES = 32

      def self.from_rails
        new(key: ::Rails.application.key_generator.generate_key(SALT, KEY_BYTES))
      end

      def initialize(key:)
        raise ArgumentError, "delivery secret key must be #{KEY_BYTES} bytes" unless key.is_a?(String) && key.bytesize == KEY_BYTES

        @encryptor = ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON)
      end

      def encrypt(value)
        @encryptor.encrypt_and_sign(String(value), purpose: PURPOSE)
      end

      def decrypt(ciphertext)
        # A value sealed for another purpose is not an error to the encryptor: it answers nil.
        value = @encryptor.decrypt_and_verify(String(ciphertext), purpose: PURPOSE)
        return value unless value.nil?

        unreadable
      rescue ActiveSupport::MessageEncryptor::InvalidMessage
        unreadable
      end

      private

      def unreadable
        raise ExecutionUnavailableError.new(
          "hub.delivery_endpoint.secret_unreadable",
          "the stored delivery secret cannot be read; the client must register its endpoint again"
        )
      end
    end
  end
end
