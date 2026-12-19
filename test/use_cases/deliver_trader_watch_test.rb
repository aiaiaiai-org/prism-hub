# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class DeliverTraderWatchTest < Minitest::Test
  WORKSPACE = "personal-a".freeze
  Binding = Struct.new(:workspace_id, :bot_instance_id, :chat_id, :message_thread_id, :created_by_user_identity_id) do
    def active? = true
    def logical_channel = "market.trader-watch"
    def logical_context = {"workspace" => workspace_id, "channel" => logical_channel}
    def text_max_chars = 4096
  end

  def port(method, &block)
    Object.new.tap { |object| object.define_singleton_method(method, &block) }
  end

  def setup
    @now = Time.utc(2026, 11, 29)
    @context = PrismHub::Domain::AuthorisationContext.new(principal_id: "market", capabilities: %w[actors:resolve trader_watch:deliver], allowed_channel_ids: [])
    @binding = Binding.new(WORKSPACE, "bot", 123, nil, "person")
    binding = @binding
    context = @context
    actor = Struct.new(:workspace_id, :user_identity).new(WORKSPACE, Struct.new(:id).new("person"))
    bot = Struct.new(:id, :active?).new("bot", true)
    @sent = []
    sent = @sent
    @views = []
    views = @views
    @service = PrismHub::UseCases::DeliverTraderWatch.new(
      products: port(:authorise_product) { |product_id:| context if product_id == "0xda-market" },
      instances: port(:find) { |**| bot }, surfaces: port(:find_by_logical_context) { |**| binding },
      actors: port(:call) { |subject_id:, **| actor if subject_id == "123" },
      porter: port(:build_delivery_intent) { |**| :card },
      bot: port(:deliver) { |intent:, binding:, view: nil| (views << view) && (sent << [intent, binding.chat_id]) }, clock: -> { @now }
    )
    @document = {"workspace_id" => WORKSPACE, "expires_at" => (@now + 900).iso8601,
      "artifact" => {"artifact_id" => "trading-lab-lead-opening-1", "artifact_kind" => "trading.lead-opening",
        "payload" => {"schema_version" => "trading-lab.lead-opening.v1", "observed_at" => @now.iso8601}}}
  end

  def deliver = @service.call(context: @context, document: @document)

  def test_preview_renders_without_a_destination_or_transport
    args = []
    market = @context
    service = PrismHub::UseCases::PreviewTraderWatch.new(
      products: port(:authorise_product) { |**| market }, clock: -> { @now },
      porter: port(:build_delivery_intent) { |**request| args << request }
    )
    preview = @document.reject { |key, _| key == "workspace_id" }
    assert_equal "rendered", service.call(context: @context, document: preview).fetch("status")
    assert_equal @document.fetch("artifact"), args.fetch(0).fetch(:artifact)
    assert_empty @sent
    assert_raises(PrismHub::InputError) { service.call(context: @context, document: @document) }
  end

  def test_acceptance_is_returned_after_transport
    assert_equal "sent", deliver.fetch("status")
    assert_equal [[:card, 123]], @sent
  end

  def test_offers_reach_the_bot_as_a_view_and_a_delivery_without_them_is_unchanged
    offered = @document.merge("offers" => [{"id" => "follow", "ref" => "rec-7.v1"}])
    assert_equal "sent", @service.call(context: @context, document: offered).fetch("status")
    assert_equal [{"id" => "follow", "ref" => "rec-7.v1"}], @views.last.to_bot["offers"]
    @service.call(context: @context, document: @document)
    assert_equal [[:card, 123], [:card, 123]], @sent
    assert_nil @views.last, "a delivery without offers passes no view"
    assert_raises(PrismHub::InputError) { @service.call(context: @context, document: @document.merge("offers" => [{"id" => "Follow", "ref" => "x"}])) }
    assert_raises(PrismHub::InputError) { @service.call(context: @context, document: @document.merge("offers" => [], "extra" => 1)) }
  end

  def test_a_close_can_change_the_card_the_bot_sent_earlier_and_nothing_else_can
    close = @document.merge("artifact" => artifact("trading.lead-close", "trading-lab-lead-close-1", "trading-lab.lead-close.v1"))
    assert_equal "sent", @service.call(context: @context, document: close.merge("edit_message_id" => 701)).fetch("status")
    assert_equal({"edit_message_id" => 701}, @views.last.to_bot)
    refused = assert_raises(PrismHub::InputError) { @service.call(context: @context, document: @document.merge("edit_message_id" => 701)) }
    assert_equal "hub.trader_watch.edit.invalid", refused.code, "an opening never replaces a card"
    @document = close
    assert_raises(PrismHub::InputError) { @service.call(context: @context, document: @document.merge("edit_message_id" => 0)) }
    assert_raises(PrismHub::InputError) { @service.call(context: @context, document: @document.merge("edit_message_id" => "701")) }
    @service.call(context: @context, document: @document)
    assert_nil @views.last, "a plain delivery still passes no view"
  end

  def test_a_page_of_trades_can_replace_the_page_before_it_under_its_own_kind_of_id
    page = @document.merge("artifact" => artifact("trading.trader-trades", "trading-lab-trader-trades-0f1e2d3c4b5a6978", "trading-lab.trader-trades.v1"),
                           "offers" => [{"id" => "more", "ref" => "1"}])
    assert_equal "sent", @service.call(context: @context, document: page.merge("edit_message_id" => 702)).fetch("status")
    assert_equal({"offers" => [{"id" => "more", "ref" => "1"}], "edit_message_id" => 702}, @views.last.to_bot)
    ["trading-lab-trader-trades-1", "trading-lab-lead-close-1", "trading-lab-trader-trades-0F1E2D3C4B5A6978"].each do |id|
      wrong = page.merge("artifact" => page.fetch("artifact").merge("artifact_id" => id))
      assert_raises(PrismHub::InputError) { @service.call(context: @context, document: wrong) }
    end
  end

  def artifact(kind, id, schema)
    {"artifact_id" => id, "artifact_kind" => kind, "payload" => {"schema_version" => schema, "observed_at" => @now.iso8601}}
  end

  def test_every_kind_of_trading_lab_news_is_delivered_on_its_own_route
    [
      ["trading.lead-opening", "trading-lab-lead-opening-2", "trading-lab.lead-opening.v2"],
      ["trading.lead-close", "trading-lab-lead-close-3", "trading-lab.lead-close.v1"],
      ["trading.lead-close", "trading-lab-lead-close-5", "trading-lab.lead-close.v2"],
      ["trading.lead-loss-streak", "trading-lab-lead-loss-streak-4", "trading-lab.lead-loss-streak.v1"],
      ["trading.trader-trades", "trading-lab-trader-trades-0f1e2d3c4b5a6978", "trading-lab.trader-trades.v1"]
    ].each do |kind, id, schema|
      @document["artifact"] = artifact(kind, id, schema)
      @sent.clear
      assert_equal "sent", deliver.fetch("status"), kind
      assert_equal [[:card, 123]], @sent
    end
  end

  def test_the_route_handed_to_porter_names_the_artifacts_own_kind
    @document["artifact"] = artifact("trading.lead-close", "trading-lab-lead-close-3", "trading-lab.lead-close.v1")
    kinds = []
    context = @context
    binding = @binding
    actor = Struct.new(:workspace_id, :user_identity).new(WORKSPACE, Struct.new(:id).new("person"))
    service = PrismHub::UseCases::DeliverTraderWatch.new(
      products: port(:authorise_product) { |product_id:| context if product_id == "0xda-market" },
      instances: port(:find) { |**| Struct.new(:id, :active?).new("bot", true) }, surfaces: port(:find_by_logical_context) { |**| binding },
      actors: port(:call) { |subject_id:, **| actor if subject_id == "123" },
      porter: port(:build_delivery_intent) { |routes:, **| kinds.concat(routes.map { |route| route.fetch("artifact_kind") }) && :card },
      bot: port(:deliver) { |**| nil }, clock: -> { @now }
    )
    service.call(context: @context, document: @document)
    assert_equal ["trading.lead-close"], kinds
  end

  def test_an_artifact_must_match_its_kind_and_a_known_schema
    [
      ["trading.lead-close", "trading-lab-lead-opening-3", "trading-lab.lead-close.v1"],
      ["trading.lead-close", "trading-lab-lead-close-3", "trading-lab.lead-opening.v2"],
      ["trading.lead-opening", "trading-lab-lead-opening-3", "trading-lab.lead-opening.v3"],
      ["trading.lead-opening", "trading-lab-lead-close-3", "trading-lab.lead-opening.v1"],
      ["trading.lead-loss-streak", "trading-lab-lead-loss-streak-0", "trading-lab.lead-loss-streak.v1"],
      ["trading.lead-anything", "trading-lab-lead-anything-3", "trading-lab.lead-anything.v1"],
      ["mail.digest", "trading-lab-lead-opening-3", "trading-lab.lead-opening.v1"]
    ].each do |kind, id, schema|
      @document["artifact"] = artifact(kind, id, schema)
      assert_raises(PrismHub::InputError, [kind, id, schema].inspect) { deliver }
    end
    assert_empty @sent
  end

  def test_foreign_workspace_and_group_are_denied
    @document["workspace_id"] = "personal-b"
    assert_raises(PrismHub::AuthorisationError) { deliver }
    @document["workspace_id"] = WORKSPACE
    @binding.chat_id = -123
    assert_raises(PrismHub::AuthorisationError) { deliver }
    assert_empty @sent
  end

  def test_expired_observation_and_arbitrary_destination_are_rejected
    @document["chat_id"] = 123
    assert_raises(PrismHub::InputError) { deliver }
    @document.delete("chat_id")
    @now += 901
    assert_raises(PrismHub::InputError) { deliver }
    assert_empty @sent
  end
end
