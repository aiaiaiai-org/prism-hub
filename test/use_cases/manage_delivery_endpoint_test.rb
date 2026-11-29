# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class ManageDeliveryEndpointTest < Minitest::Test
  SECRET = ("s3cret-" * 6).freeze

  class Repository
    attr_reader :saved

    def initialize
      @saved = {}
    end

    def save(endpoint:, occurred_at:)
      @saved[endpoint.principal_id] = [endpoint, occurred_at]
    end

    def find(principal_id:)
      @saved[principal_id]
    end

    def delete(principal_id:)
      !@saved.delete(principal_id).nil?
    end
  end

  def context(principal_id = "market-bot", capabilities = [PrismHub::Domain::Capabilities::DELIVERY_ENDPOINTS_MANAGE])
    PrismHub::Domain::AuthorisationContext.new(principal_id: principal_id, capabilities: capabilities, allowed_channel_ids: [])
  end

  def setup
    @repository = Repository.new
    @manage = PrismHub::UseCases::ManageDeliveryEndpoint.new(repository: @repository, clock: -> { Time.utc(2026, 11, 29, 9) })
  end

  def test_registers_for_the_calling_client_and_never_echoes_the_secret
    state = @manage.register(context: context, origin: "https://market.nilx.one", path_prefix: "/bot", secret: SECRET)

    assert_equal({"origin" => "https://market.nilx.one", "path_prefix" => "/bot", "updated_at" => "2026-11-29T09:00:00Z"}, state)
    assert_equal ["market-bot"], @repository.saved.keys
    refute_includes state.to_s, SECRET
  end

  def test_status_and_remove_act_only_on_the_calling_client
    @manage.register(context: context, origin: "https://market.nilx.one", path_prefix: "", secret: SECRET)

    assert_equal "https://market.nilx.one", @manage.status(context: context)["origin"]
    assert_nil @manage.status(context: context("other-client"))
    assert_nil @manage.remove(context: context("other-client"))
    assert @manage.status(context: context)
    assert_nil @manage.remove(context: context)
    assert_nil @manage.status(context: context)
  end

  def test_a_client_without_the_capability_can_do_nothing
    nobody = context("market-bot", [PrismHub::Domain::Capabilities::ACTORS_RESOLVE])

    assert_raises(PrismHub::AuthorisationError) { @manage.register(context: nobody, origin: "https://market.nilx.one", path_prefix: "", secret: SECRET) }
    assert_raises(PrismHub::AuthorisationError) { @manage.status(context: nobody) }
    assert_raises(PrismHub::AuthorisationError) { @manage.remove(context: nobody) }
    assert_empty @repository.saved
  end

  def test_an_invalid_endpoint_is_never_stored
    assert_raises(PrismHub::InputError) { @manage.register(context: context, origin: "http://market.nilx.one", path_prefix: "", secret: SECRET) }
    assert_empty @repository.saved
  end
end
