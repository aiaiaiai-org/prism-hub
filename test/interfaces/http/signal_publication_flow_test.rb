# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

ENV["RAILS_ENV"] ||= "test"
require "fileutils"
require "tmpdir"
require_relative "../../../config/environment"
require_relative "../../test_helper"

# A product's signal, from AIS's permission to Prism's outcome, through the real composition and
# database. Porter and Prism are small processes that answer as theirs do.
class SignalPublicationFlowTest < Minitest::Test
  NOW = Time.utc(2026, 12, 22, 12)
  EVENTS = "/api/v1/ais/events".freeze
  RULES = "/api/v1/publication-rules".freeze
  SIGNALS = "/api/v1/publication-signals".freeze
  PROFILE = {"provider" => "threads", "app_id" => "4242", "account_id" => "17841405793187218"}.freeze
  RULE = {
    "artifact_kind" => "lab.result", "presentation_kind" => "lab.result-post", "metric" => "net_return",
    "above" => "0.05", "locale" => "uk-UA", "daily_limit" => 2, "enabled" => true, "profile" => PROFILE
  }.freeze
  PORTER = <<~'RUBY'.freeze
    require "json"; require "digest"
    r = JSON.parse($stdin.read); a = r["artifact"]; c = r["routes"][0]["logical_context"]
    text = a["payload"].fetch("text", "post #{a["artifact_id"]}")
    parts = text.chars.each_slice(r["chunk_max_chars"]).map(&:join)
    key = Digest::SHA256.hexdigest([a["artifact_kind"], a["artifact_id"], c["workspace"], c["channel"], "plain_text", text].join("\0"))
    puts JSON.generate(schema_version: "prism-porter.delivery-intent.v1", artifact_id: a["artifact_id"],
      artifact_kind: a["artifact_kind"], logical_context: c, presentation: {format: "plain_text"},
      chunks: parts.each_with_index.map { |t, i| {text: t, position: i + 1, total: parts.length} }, idempotency_key: key)
  RUBY

  class Keys < PrismHub::Ports::AisKeySource
    attr_accessor :available

    def initialize(key)
      @key = key
      @available = true
    end

    def key(kid:, now:)
      @key if available && kid == "ais-1"
    end
  end

  def setup
    clear_tables
    @directory = Dir.mktmpdir
    @now = NOW
    @ais = OpenSSL::PKey.generate_key("ED25519")
    @keys = Keys.new(OpenSSL::PKey.new_raw_public_key("ED25519", @ais.raw_public_key))
    prism_answers("status" => "published", "receipt" => {"external_id" => "99", "external_url" => "https://www.threads.com/p/99"})
    @app = build
    @lab = client("lab", "lab-product")
    @other = client("other", "other-product")
  end

  def teardown
    clear_tables
    FileUtils.remove_entry(@directory)
  end

  def test_a_permitted_signal_above_the_threshold_is_posted_once
    permit(1)
    assert_equal 200, call("PUT", RULES, RULE, @lab).status
    first = results(signal("result-1"))
    assert_equal [{"profile" => PROFILE, "status" => "published", "url" => "https://www.threads.com/p/99"}], first
    assert_equal first, results(signal("result-1")), "a repeat is told of the same post"
    assert_equal 1, sent.length

    request = sent.first
    assert_equal "publish", request["operation"]
    reference = "threads:4242:17841405793187218"
    target = request.dig("payload", "targets", 0)
    assert_equal ["meta.threads", reference, reference], target.values_at("provider_id", "channel", "credential")
    assert_equal "post result-1", request.dig("payload", "variants", 0, "body", "text")
    stored = PrismHub::Adapters::ActiveRecordRecords::SignalPublication.sole.attributes.to_s
    refute_includes stored, "0.0501"
  end

  def test_the_threshold_is_exclusive_and_an_unmeasured_result_is_not_zero
    permit(1)
    call("PUT", RULES, RULE, @lab)
    {
      "0.05" => "not_above_threshold", "0.050000000000" => "not_above_threshold", "0.049999" => "not_above_threshold",
      "-0.2" => "not_above_threshold", nil => "not_measured"
    }.each do |value, reason|
      assert_equal [{"profile" => PROFILE, "status" => "ineligible", "reason" => reason}],
        results(signal("result-1", {"net_return" => value})), value.inspect
    end
    [0.2, "20%", "1e3"].each { |bad| assert_equal 422, signal("result-1", {"net_return" => bad}).status }
    assert_empty sent
    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::SignalPublication.count
  end

  def test_without_the_persons_permission_nothing_is_enabled_or_posted
    denied = call("PUT", RULES, RULE, @lab)
    assert_equal [403, "hub.publication_rule.not_permitted"], [denied.status, body(denied).dig("error", "code")]
    assert_equal 200, call("PUT", RULES, RULE.merge("enabled" => false), @lab).status, "a rule may wait switched off"
    assert_empty results(signal("result-1"))

    permit(1, "product" => "other-product")
    assert_equal 403, call("PUT", RULES, RULE, @lab).status, "one product's permission is not another's"
    assert_empty sent
  end

  def test_a_revocation_stops_the_next_post_and_a_late_event_does_not_undo_it
    permit(5)
    call("PUT", RULES, RULE, @lab)
    permit(7, "allowed" => false)
    permit(6)
    assert_equal "not_permitted", results(signal("result-1")).sole["reason"]
    assert_empty body(call("GET", RULES, nil, @lab))["profiles"]

    # The profile now belongs to somebody else, who never agreed to the old rule.
    permit(8, subject: "another-person")
    assert_equal "not_permitted", results(signal("result-1")).sole["reason"]
    assert_empty sent
  end

  def test_an_unknown_outcome_is_never_retried_and_a_definite_failure_may_be
    permit(1)
    call("PUT", RULES, RULE, @lab)
    prism_answers("status" => "failed", "error" => {"class" => "outcome_unknown", "code" => "threads.publish.ambiguous", "message" => "m"})
    2.times { assert_equal "outcome_unknown", results(signal("result-1")).sole["status"] }
    assert_equal 1, sent.length

    prism_answers("status" => "failed", "error" => {"class" => "retryable", "code" => "threads.busy", "message" => "m"})
    assert_equal({"profile" => PROFILE, "status" => "failed", "error_code" => "threads.busy"}, results(signal("result-2")).sole)
    prism_answers("status" => "published", "receipt" => {"external_id" => "100"})
    assert_equal "published", results(signal("result-2")).sole["status"]
    assert_equal 3, sent.length
  end

  def test_a_prism_that_never_started_failed_and_one_that_broke_midway_is_unknown
    permit(1)
    call("PUT", RULES, RULE, @lab)
    @app = build(prism: ["/nonexistent/prism-runtime"])
    assert_equal "failed", results(signal("result-1")).sole["status"]
    @app = build(prism: [RbConfig.ruby, "-e", "$stdin.read; exit 1"])
    assert_equal "outcome_unknown", results(signal("result-1")).sole["status"]
  end

  def test_history_expired_signals_and_the_daily_limit
    permit(1)
    call("PUT", RULES, RULE, @lab)
    assert_equal "before_rule", results(signal("result-0", observed: NOW - 1)).sole["reason"]
    assert_equal 422, signal("result-0", observed: NOW - 60, expires: NOW).status
    assert_equal 422, signal("result-0", observed: NOW + 1).status
    assert_equal 422, signal("result-0", expires: NOW + 86_401).status

    %w[result-1 result-2].each { |id| assert_equal "published", results(signal(id)).sole["status"] }
    assert_equal "daily_limit", results(signal("result-3")).sole["reason"]
    @now = NOW + 86_401
    assert_equal "published", results(signal("result-3", observed: @now)).sole["status"]
  end

  def test_a_post_that_does_not_fit_is_refused_and_leaves_no_trace
    permit(1)
    call("PUT", RULES, RULE, @lab)
    response = signal("result-1", {"text" => "x" * 501})
    assert_equal [422, "hub.publication_signal.too_long"], [response.status, body(response).dig("error", "code")]
    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::SignalPublication.count
  end

  def test_a_client_sees_and_uses_only_its_own_rules_and_permissions
    permit(1)
    call("PUT", RULES, RULE, @lab)
    own = body(call("GET", RULES, nil, @lab))
    assert_equal [RULE], own["rules"]
    assert_equal [PROFILE.merge("username" => "brand")], own["profiles"]
    assert_equal({"rules" => [], "profiles" => []}, body(call("GET", RULES, nil, @other)))
    assert_empty results(signal("result-1", as: @other))

    unbound = client("unbound", nil)
    incapable = client("incapable", "incapable-product", [])
    [unbound, incapable].each { |token| assert_equal 403, call("GET", RULES, nil, token).status }
    assert_equal 401, call("GET", RULES, nil, nil).status
  end

  def test_a_malformed_rule_is_refused
    [
      RULE.except("metric"), RULE.merge("note" => 1), RULE.merge("above" => 0.05), RULE.merge("above" => "5%"),
      RULE.merge("daily_limit" => 0), RULE.merge("daily_limit" => 51), RULE.merge("enabled" => "yes"),
      RULE.merge("profile" => PROFILE.merge("provider" => "unknown")), RULE.merge("profile" => PROFILE.merge("app_id" => "x"))
    ].each { |bad| assert_equal 422, call("PUT", RULES, bad, @lab).status, bad.inspect }
  end

  def test_only_a_genuine_ais_event_is_accepted_and_only_a_hopeless_one_is_dropped
    stranger = OpenSSL::PKey.generate_key("ED25519")
    assert_equal 400, event(claims(1), key: stranger).status
    [
      claims(1).merge("aud" => "elsewhere"), claims(1).merge("iss" => "https://evil.example"),
      claims(1).merge("iat" => NOW.to_i + 3600), claims(1, "revision" => "1"), claims(1, "allowed" => "yes"),
      claims(1, "profile" => PROFILE)
    ].each { |bad| assert_equal 400, event(bad).status, bad.inspect }
    assert_equal 400, event(claims(1), typ: "at+jwt").status
    assert_equal 415, event(claims(1), type: "application/json").status
    assert_equal 0, PrismHub::Adapters::ActiveRecordRecords::ProfilePermission.count

    assert_equal 202, event(claims(1).merge("events" => {"https://example.org/other" => {}})).status
    @keys.available = false
    assert_equal 503, event(claims(1)).status, "AIS repeats what is not answered 400"
    @keys.available = true
    2.times { assert_equal 202, event(claims(1)).status }
    assert_equal 1, PrismHub::Adapters::ActiveRecordRecords::ProfilePermission.count
  end

  private

  def build(prism: nil)
    log = File.join(@directory, "sent")
    answer = File.join(@directory, "answer")
    script = "require 'json'; r = JSON.parse($stdin.read); File.open(#{log.dump}, 'a') { |f| f.puts(JSON.generate(r)) }; " \
      "o = JSON.parse(File.read(#{answer.dump})); puts JSON.generate(protocol_version: 'prism-execution.v1', " \
      "request_id: r['request_id'], status: 'ok', result: {type: 'execution', data: {outcomes: [o]}})"
    PrismHub::Bootstrap.build(
      env: {
        "PRISM_RUNTIME_COMMAND_JSON" => JSON.generate(prism || [RbConfig.ruby, "-e", script]),
        "PRISM_PORTER_COMMAND_JSON" => JSON.generate([RbConfig.ruby, "-e", PORTER])
      },
      logger: Logger.new(StringIO.new), clock: -> { @now }, ais_key_source: @keys
    )
  end

  def prism_answers(outcome)
    File.write(File.join(@directory, "answer"), JSON.generate({"target_id" => "profile", "provider_id" => "meta.threads"}.merge(outcome)))
  end

  def sent
    path = File.join(@directory, "sent")
    File.exist?(path) ? File.readlines(path).map { |line| JSON.parse(line) } : []
  end

  def client(identifier, product, capabilities = [PrismHub::Domain::Capabilities::PUBLICATIONS_PUBLISH])
    PrismHub::UseCases::ProvisionServicePrincipal
      .new(repository: PrismHub::Adapters::ActiveRecordServicePrincipalRepository.new)
      .call(principal_id: identifier, capabilities: capabilities, channel_ids: [], product_id: product)
    PrismHub::UseCases::IssueClientCredential.new(
      repository: PrismHub::Adapters::ActiveRecordClientCredentialRepository.new,
      token_generator: PrismHub::Adapters::SecureClientCredentialGenerator.new
    ).call(principal_id: identifier).token
  end

  def claims(revision, changes = {})
    subject = changes.delete(:subject) || "person-1"
    permission = {
      "product" => "lab-product", "allowed" => true, "revision" => revision, "profile" => PROFILE.merge("username" => "brand")
    }.merge(changes)
    {
      "iss" => "https://auth.aiaiaiai.org", "aud" => "prism-hub", "iat" => NOW.to_i, "jti" => "event-#{revision}", "sub" => subject,
      "events" => {"https://aiaiaiai.org/secevent/profile-permission" => permission}
    }
  end

  def permit(revision, changes = {}, **options)
    assert_equal 202, event(claims(revision, changes.merge(options))).status
  end

  def event(claims, key: @ais, typ: "secevent+jwt", type: "application/secevent+jwt")
    head = [{"alg" => "EdDSA", "typ" => typ, "kid" => "ais-1"}, claims]
      .map { |part| Base64.urlsafe_encode64(JSON.generate(part), padding: false) }.join(".")
    token = "#{head}.#{Base64.urlsafe_encode64(key.sign(nil, head), padding: false)}"
    Rack::MockRequest.new(@app).request("POST", EVENTS, :input => token, "CONTENT_TYPE" => type)
  end

  def signal(id, payload = {}, as: @lab, observed: @now, expires: observed + 900)
    call("POST", SIGNALS, {
      "artifact" => {
        "artifact_kind" => "lab.result", "artifact_id" => id, "payload" => {"net_return" => "0.0501"}.merge(payload)
      },
      "observed_at" => observed.iso8601, "expires_at" => expires.iso8601
    }, as)
  end

  def results(response)
    assert_equal 200, response.status, response.body
    body(response).fetch("results")
  end

  def call(method, path, payload, token)
    options = {"CONTENT_TYPE" => "application/json"}
    options[:input] = JSON.generate(payload) if payload
    options["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    Rack::MockRequest.new(@app).request(method, path, options)
  end

  def body(response)
    JSON.parse(response.body)
  end

  def clear_tables
    %w[signal_publications publication_rules profile_permissions capability_grants channel_grants client_credentials service_principals].each do |table|
      ActiveRecord::Base.connection.execute("DELETE FROM #{table}")
    end
  end
end
