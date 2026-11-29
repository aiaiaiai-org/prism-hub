# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

ENV["RAILS_ENV"] ||= "test"
require_relative "../../config/environment"
require_relative "../test_helper"

class ActiveRecordDeliveryEndpointRepositoryTest < Minitest::Test
  SECRET = ("s3cret-" * 6).freeze
  KEY = ("k" * 32).b.freeze

  def setup
    clear_tables
    @cipher = PrismHub::Adapters::DeliverySecretCipher.new(key: KEY)
    @repository = PrismHub::Adapters::ActiveRecordDeliveryEndpointRepository.new(cipher: @cipher)
    @market = principal("market-bot")
    @other = principal("other-client")
  end

  def teardown
    clear_tables
  end

  def test_saves_replaces_and_reads_back_one_endpoint_per_client
    saved, at = @repository.save(endpoint: endpoint("market-bot"), occurred_at: Time.utc(2026, 11, 29, 9))
    assert_equal "https://market.nilx.one", saved.origin
    assert_equal Time.utc(2026, 11, 29, 9), at

    replaced, = @repository.save(
      endpoint: endpoint("market-bot", origin: "https://bot.example.org", path_prefix: "", secret: "z" * 40),
      occurred_at: Time.utc(2026, 11, 29, 10)
    )
    found, updated = @repository.find(principal_id: "market-bot")

    assert_equal 1, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count
    assert_equal "https://bot.example.org", found.origin
    assert_equal "", found.path_prefix
    assert_equal "z" * 40, found.secret
    assert_equal replaced.origin, found.origin
    assert_equal Time.utc(2026, 11, 29, 10), updated
  end

  def test_the_secret_is_stored_sealed_and_not_readable_with_another_key
    @repository.save(endpoint: endpoint("market-bot"), occurred_at: Time.utc(2026, 11, 29, 9))

    stored = PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.sole.secret_ciphertext
    refute_includes stored, SECRET
    refute_includes stored, "s3cret"

    elsewhere = PrismHub::Adapters::ActiveRecordDeliveryEndpointRepository.new(
      cipher: PrismHub::Adapters::DeliverySecretCipher.new(key: ("o" * 32).b)
    )
    error = assert_raises(PrismHub::ExecutionUnavailableError) { elsewhere.find(principal_id: "market-bot") }
    assert_equal "hub.delivery_endpoint.secret_unreadable", error.code
  end

  def test_a_value_sealed_for_another_purpose_is_unreadable_not_nil
    other_purpose = ActiveSupport::MessageEncryptor.new(KEY, cipher: "aes-256-gcm", serializer: JSON)
              .encrypt_and_sign("x" * 40, purpose: "something-else")

    error = assert_raises(PrismHub::ExecutionUnavailableError) { @cipher.decrypt(other_purpose) }
    assert_equal "hub.delivery_endpoint.secret_unreadable", error.code
    assert_raises(PrismHub::ExecutionUnavailableError) { @cipher.decrypt("garbage") }
  end

  def test_finds_the_endpoint_of_the_client_that_owns_a_bot_instance
    @repository.save(endpoint: endpoint("market-bot"), occurred_at: Time.utc(2026, 11, 29, 9))
    mine = bot_instance(@market)
    theirs = bot_instance(@other)

    found = @repository.find_for_bot_instance(bot_instance_id: mine.id)

    assert_equal "https://market.nilx.one", found.origin
    assert_equal SECRET, found.secret
    assert_nil @repository.find_for_bot_instance(bot_instance_id: theirs.id), "a client without an endpoint has none"
    assert_nil @repository.find_for_bot_instance(bot_instance_id: "not-a-uuid")
    assert_nil @repository.find_for_bot_instance(bot_instance_id: SecureRandom.uuid)
  end

  def test_one_client_never_reads_or_deletes_another_clients_endpoint
    @repository.save(endpoint: endpoint("market-bot"), occurred_at: Time.utc(2026, 11, 29, 9))

    assert_nil @repository.find(principal_id: "other-client")
    refute @repository.delete(principal_id: "other-client")
    assert @repository.find(principal_id: "market-bot")
    assert @repository.delete(principal_id: "market-bot")
    refute @repository.delete(principal_id: "market-bot"), "removing twice is harmless"
    assert_nil @repository.find(principal_id: "market-bot")
  end

  def test_an_unknown_client_cannot_register
    error = assert_raises(PrismHub::ServicePrincipalNotFoundError) do
      @repository.save(endpoint: endpoint("nobody"), occurred_at: Time.utc(2026, 11, 29, 9))
    end
    assert_equal "hub.service_principal.not_found", error.code
  end

  def test_the_database_refuses_an_endpoint_that_is_not_an_https_origin
    record = PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.new(
      service_principal: @market, origin: "http://market.nilx.one", path_prefix: "", secret_ciphertext: "x"
    )
    assert_raises(ActiveRecord::StatementInvalid) { record.save!(validate: false) }
  end

  def test_removing_the_client_removes_its_endpoint
    @repository.save(endpoint: endpoint("market-bot"), occurred_at: Time.utc(2026, 11, 29, 9))
    @market.destroy!

    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count
  end

  private

  def endpoint(principal_id, origin: "https://market.nilx.one", path_prefix: "/bot", secret: SECRET)
    PrismHub::Domain::DeliveryEndpoint.new(principal_id: principal_id, origin: origin, path_prefix: path_prefix, secret: secret)
  end

  def principal(identifier)
    PrismHub::Adapters::ActiveRecordRecords::ServicePrincipal.create!(identifier: identifier, status: "active")
  end

  def bot_instance(principal)
    workspace = PrismHub::Adapters::ActiveRecordRecords::Workspace.create!(identifier: "ws-#{principal.identifier}", status: "active")
    PrismHub::Adapters::ActiveRecordRecords::BotInstance.create!(service_principal: principal, workspace: workspace, status: "active")
  end

  def clear_tables
    connection = ActiveRecord::Base.connection
    %w[bot_instance_lifecycle_events bot_instances delivery_endpoints capability_grants channel_grants client_credentials service_principals workspaces].each do |table|
      connection.execute("DELETE FROM #{table}")
    end
  end
end
