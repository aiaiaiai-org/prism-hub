# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class PrincipalRoutedBotDeliveryGatewayTest < Minitest::Test
  Binding = Struct.new(:bot_instance_id)

  class Endpoints
    def initialize(by_instance)
      @by_instance = by_instance
    end

    def find_for_bot_instance(bot_instance_id:)
      @by_instance[bot_instance_id]
    end
  end

  class Recorder
    attr_reader :calls

    def initialize(result)
      @result = result
      @calls = []
    end

    def deliver(intent:, binding:, view: nil)
      @calls << [intent, binding, view]
      @result
    end
  end

  def endpoint(origin)
    PrismHub::Domain::DeliveryEndpoint.new(principal_id: "client", origin: origin, path_prefix: "/bot", secret: "s" * 40)
  end

  def test_each_client_is_delivered_to_its_own_endpoint
    built = []
    recorders = Hash.new { |hash, origin| hash[origin] = Recorder.new([{"origin" => origin}]) }
    gateway = PrismHub::Adapters::PrincipalRoutedBotDeliveryGateway.new(
      endpoints: Endpoints.new("bot-a" => endpoint("https://a.example.org"), "bot-b" => endpoint("https://b.example.org")),
      factory: ->(found) { built << found.origin; recorders[found.origin] }
    )

    assert_equal [{"origin" => "https://a.example.org"}], gateway.deliver(intent: :one, binding: Binding.new("bot-a"))
    assert_equal [{"origin" => "https://b.example.org"}], gateway.deliver(intent: :two, binding: Binding.new("bot-b"), view: :edit)

    assert_equal %w[https://a.example.org https://b.example.org], built
    assert_equal [[:one, Binding.new("bot-a"), nil]], recorders["https://a.example.org"].calls
    assert_equal [[:two, Binding.new("bot-b"), :edit]], recorders["https://b.example.org"].calls
  end

  def test_a_client_without_an_endpoint_uses_the_fallback
    fallback = Recorder.new(["fallback"])
    gateway = PrismHub::Adapters::PrincipalRoutedBotDeliveryGateway.new(
      endpoints: Endpoints.new({"bot-a" => endpoint("https://a.example.org")}), fallback: fallback, factory: ->(_) { Recorder.new([]) }
    )

    assert_equal ["fallback"], gateway.deliver(intent: :x, binding: Binding.new("bot-z"))
    assert_equal 1, fallback.calls.size
  end

  def test_without_an_endpoint_or_a_fallback_the_delivery_waits
    gateway = PrismHub::Adapters::PrincipalRoutedBotDeliveryGateway.new(endpoints: Endpoints.new({}))

    error = assert_raises(PrismHub::ExecutionUnavailableError) { gateway.deliver(intent: :x, binding: Binding.new("bot-z")) }
    assert_equal "hub.delivery_endpoint.unregistered", error.code
  end

  def test_the_default_factory_builds_the_bot_gateway_from_the_endpoint
    built = PrismHub::Adapters::PrincipalRoutedBotDeliveryGateway::DEFAULT_FACTORY.call(endpoint("https://a.example.org"))

    assert_kind_of PrismHub::Adapters::HttpBotDeliveryGateway, built
  end
end
