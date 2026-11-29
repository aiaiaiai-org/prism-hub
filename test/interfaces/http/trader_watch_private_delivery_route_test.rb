# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

ENV["RAILS_ENV"] ||= "test"
require_relative "../../../config/environment"
require_relative "../../test_helper"

# The route reaches the use case through the real composition: it is no longer the 503 of the pause.
class TraderWatchPrivateDeliveryRouteTest < Minitest::Test
  PATH = "/api/v1/trader-watch/private-delivery".freeze
  DELIVER = [PrismHub::Domain::Capabilities::TRADER_WATCH_DELIVER, PrismHub::Domain::Capabilities::ACTORS_RESOLVE].freeze

  def setup
    clear_tables
    @app = PrismHub::Bootstrap.build(env: {}, logger: Logger.new(StringIO.new))
    @now = Time.now.utc
  end

  def teardown
    clear_tables
  end

  def test_the_market_client_reaches_the_use_case_and_is_refused_for_a_missing_destination_not_for_a_pause
    token = credential("market-bot", DELIVER, product_id: "0xda-market")

    response = call(token, document)

    assert_equal 403, response.status
    assert_equal "hub.trader_watch.denied", JSON.parse(response.body).dig("error", "code")
  end

  def test_a_client_that_is_not_the_market_product_is_denied_and_no_credential_is_401
    other = credential("someone-else", DELIVER)

    assert_equal 403, call(other, document).status
    assert_equal 401, call(nil, document).status
  end

  def test_a_malformed_request_is_rejected_before_anything_is_looked_up
    token = credential("market-bot", DELIVER, product_id: "0xda-market")

    response = call(token, document.merge("extra" => true))

    assert_equal 422, response.status
    assert_equal "hub.trader_watch.invalid", JSON.parse(response.body).dig("error", "code")
  end

  private

  def document
    {"workspace_id" => "personal-a", "expires_at" => (@now + 600).iso8601,
     "artifact" => {"artifact_id" => "trading-lab-lead-opening-1", "artifact_kind" => "trading.lead-opening",
       "payload" => {"schema_version" => "trading-lab.lead-opening.v1", "observed_at" => (@now - 5).iso8601}}}
  end

  def call(token, payload)
    headers = {method: "POST", "CONTENT_TYPE" => "application/json", input: JSON.generate(payload)}
    headers["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    status, response_headers, response_body = @app.call(Rack::MockRequest.env_for(PATH, headers))
    Rack::MockResponse.new(status, response_headers, response_body)
  end

  def credential(principal_id, capabilities, product_id: nil)
    PrismHub::UseCases::ProvisionServicePrincipal
      .new(repository: PrismHub::Adapters::ActiveRecordServicePrincipalRepository.new)
      .call(principal_id: principal_id, capabilities: capabilities, channel_ids: [], product_id: product_id)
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
