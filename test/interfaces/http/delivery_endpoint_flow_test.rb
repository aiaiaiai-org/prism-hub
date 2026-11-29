# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../config/environment"
require_relative "../../test_helper"

# A client registers where Hub delivers its messages, through the real composition and database.
class DeliveryEndpointFlowTest < Minitest::Test
  PATH = "/api/v1/delivery-endpoint".freeze
  SECRET = ("s3cret-" * 6).freeze
  MANAGE = [PrismHub::Domain::Capabilities::DELIVERY_ENDPOINTS_MANAGE].freeze
  REGISTRATION = {"origin" => "https://market.nilx.one", "path_prefix" => "/bot", "secret" => SECRET}.freeze

  def setup
    clear_tables
    @app = PrismHub::Bootstrap.build(env: {}, logger: Logger.new(StringIO.new))
    @market = credential("market-bot", MANAGE)
    @other = credential("other-client", MANAGE)
  end

  def teardown
    clear_tables
  end

  def test_a_client_registers_reads_replaces_and_removes_its_endpoint
    assert_equal({"delivery_endpoint" => nil}, body(call("GET", PATH, nil, @market)))

    registered = call("PUT", PATH, REGISTRATION, @market)
    assert_equal 200, registered.status
    state = body(registered).fetch("delivery_endpoint")
    assert_equal %w[origin path_prefix updated_at], state.keys.sort
    assert_equal "https://market.nilx.one", state["origin"]
    refute_includes registered.body, SECRET
    assert_equal state, body(call("GET", PATH, nil, @market)).fetch("delivery_endpoint")

    replaced = call("PUT", PATH, REGISTRATION.merge("origin" => "https://bot.example.org", "path_prefix" => ""), @market)
    assert_equal "https://bot.example.org", body(replaced).dig("delivery_endpoint", "origin")
    assert_equal 1, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count

    assert_equal({"delivery_endpoint" => nil}, body(call("DELETE", PATH, nil, @market)))
    assert_equal({"delivery_endpoint" => nil}, body(call("DELETE", PATH, nil, @market)), "removing twice is harmless")
    assert_equal({"delivery_endpoint" => nil}, body(call("GET", PATH, nil, @market)))
  end

  def test_one_client_never_sees_or_changes_another_clients_endpoint
    call("PUT", PATH, REGISTRATION, @market)

    assert_equal({"delivery_endpoint" => nil}, body(call("GET", PATH, nil, @other)))
    call("DELETE", PATH, nil, @other)
    assert_equal "https://market.nilx.one", body(call("GET", PATH, nil, @market)).dig("delivery_endpoint", "origin")
    call("PUT", PATH, REGISTRATION.merge("origin" => "https://other.example.org"), @other)
    assert_equal "https://market.nilx.one", body(call("GET", PATH, nil, @market)).dig("delivery_endpoint", "origin")
    assert_equal 2, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count
  end

  def test_the_secret_is_sealed_in_the_database
    call("PUT", PATH, REGISTRATION, @market)

    stored = PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.sole.secret_ciphertext
    refute_includes stored, SECRET
    found = PrismHub::Adapters::ActiveRecordDeliveryEndpointRepository
      .new(cipher: PrismHub::Adapters::DeliverySecretCipher.from_rails).find(principal_id: "market-bot").first
    assert_equal SECRET, found.secret
  end

  def test_no_credential_is_401_and_a_missing_capability_is_403
    assert_equal 401, call("PUT", PATH, REGISTRATION, nil).status
    assert_equal 401, call("GET", PATH, nil, "prism_client_v1_#{"x" * 43}").status

    without = credential("no-grant", [PrismHub::Domain::Capabilities::ACTORS_RESOLVE])
    %w[PUT GET DELETE].each do |method|
      denied = call(method, PATH, method == "PUT" ? REGISTRATION : nil, without)
      assert_equal 403, denied.status, method
      assert_equal "hub.delivery_endpoint.denied", body(denied).dig("error", "code")
    end
    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count
  end

  def test_bad_requests_are_400_and_bad_values_are_422_and_nothing_is_stored
    assert_equal 400, call("PUT", PATH, REGISTRATION.reject { |key, _| key == "secret" }, @market).status
    assert_equal 400, call("PUT", PATH, REGISTRATION.merge("extra" => 1), @market).status

    [
      REGISTRATION.merge("origin" => "http://market.nilx.one"), REGISTRATION.merge("origin" => "https://127.0.0.1"),
      REGISTRATION.merge("origin" => "https://localhost"), REGISTRATION.merge("origin" => "https://market.nilx.one/bot"),
      REGISTRATION.merge("path_prefix" => "bot"), REGISTRATION.merge("path_prefix" => nil), REGISTRATION.merge("secret" => "short")
    ].each do |payload|
      response = call("PUT", PATH, payload, @market)
      assert_equal 422, response.status, payload.inspect
      assert_match(/\Ahub\.delivery_endpoint\./, body(response).dig("error", "code"))
      refute_includes response.body, SECRET
    end
    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::DeliveryEndpoint.count
  end

  def test_other_methods_are_405
    assert_equal 405, call("POST", PATH, REGISTRATION, @market).status
  end

  private

  def call(method, path, payload, token)
    headers = {method: method, "CONTENT_TYPE" => "application/json"}
    headers[:input] = JSON.generate(payload) if payload
    headers["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    status, response_headers, response_body = @app.call(Rack::MockRequest.env_for(path, headers))
    Rack::MockResponse.new(status, response_headers, response_body)
  end

  def body(response)
    JSON.parse(response.body)
  end

  def credential(principal_id, capabilities)
    PrismHub::UseCases::ProvisionServicePrincipal
      .new(repository: PrismHub::Adapters::ActiveRecordServicePrincipalRepository.new)
      .call(principal_id: principal_id, capabilities: capabilities, channel_ids: [])
    PrismHub::UseCases::IssueClientCredential.new(
      repository: PrismHub::Adapters::ActiveRecordClientCredentialRepository.new,
      token_generator: PrismHub::Adapters::SecureClientCredentialGenerator.new
    ).call(principal_id: principal_id).token
  end

  def clear_tables
    connection = ActiveRecord::Base.connection
    %w[delivery_endpoints capability_grants channel_grants client_credentials service_principals].each do |table|
      connection.execute("DELETE FROM #{table}")
    end
  end
end
