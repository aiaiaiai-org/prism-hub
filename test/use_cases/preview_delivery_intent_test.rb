# © 2026 aiaiaiai · aiaiaiai.org

require_relative "../test_helper"

class PreviewDeliveryIntentTest < Minitest::Test
  class RecordingPorter < PrismHub::Ports::PorterGateway
    attr_reader :calls

    def initialize = @calls = []

    def build_delivery_intent(artifact:, routes:, chunk_max_chars: nil)
      @calls << {artifact: artifact, routes: routes, chunk_max_chars: chunk_max_chars}
      :intent
    end
  end

  def test_uses_the_context_the_caller_names_and_a_content_derived_id
    porter = RecordingPorter.new
    context = {"workspace" => "example", "channel" => "preview"}
    payload = {"schema_version" => "x", "value" => 1}

    result = PrismHub::UseCases::PreviewDeliveryIntent.new(porter_gateway: porter)
      .call(artifact_kind: "trading.weekly-digest", payload: payload, logical_context: context)

    assert_equal :intent, result
    call = porter.calls.fetch(0)
    assert_equal [{"artifact_kind" => "trading.weekly-digest", "logical_context" => context}], call.fetch(:routes)
    assert_equal "preview-#{Digest::SHA256.hexdigest(JSON.generate(payload))}", call.dig(:artifact, "artifact_id")
    assert_equal payload, call.dig(:artifact, "payload")
  end

  def test_the_same_payload_keeps_the_same_id
    porter = RecordingPorter.new
    preview = PrismHub::UseCases::PreviewDeliveryIntent.new(porter_gateway: porter)
    2.times do
      preview.call(artifact_kind: "trading.weekly-digest", payload: {"a" => 1}, logical_context: {"workspace" => "w", "channel" => "c"})
    end
    assert_equal 1, porter.calls.map { |call| call.dig(:artifact, "artifact_id") }.uniq.size
  end
end
