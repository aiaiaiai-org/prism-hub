# © 2026 aiaiaiai · aiaiaiai.org
# SPDX-License-Identifier: Apache-2.0

require_relative "../test_helper"

class DeliveryEndpointTest < Minitest::Test
  SECRET = ("s3cret-" * 6).freeze

  def build(**overrides)
    PrismHub::Domain::DeliveryEndpoint.new(
      **{principal_id: "market-bot", origin: "https://market.nilx.one", path_prefix: "/bot", secret: SECRET}.merge(overrides)
    )
  end

  def test_accepts_a_public_https_origin_with_or_without_prefix_and_port
    assert_equal "https://market.nilx.one", build.origin
    assert_equal "", build(path_prefix: "").path_prefix
    assert_equal "/a/b_c-d", build(path_prefix: "/a/b_c-d").path_prefix
    assert_equal "https://api.aiaiaiai.org:8443", build(origin: "https://api.aiaiaiai.org:8443").origin
  end

  def test_refuses_anything_that_is_not_a_public_https_origin
    [
      "http://market.nilx.one", "https://market.nilx.one/", "https://market.nilx.one/bot", "https://u:p@market.nilx.one",
      "https://market.nilx.one?x=1", "https://market.nilx.one#f", "https://Market.nilx.one", "market.nilx.one",
      "https://localhost", "https://prism-hub", "https://127.0.0.1", "https://10.0.0.5:1927", "https://169.254.169.254",
      "https://printer.local", "https://db.internal", "https://a.b.localhost", "https://1.2.3.4.5", "https://market.nilx.one:0",
      "https://market.nilx.one:70000", "https://market..nilx.one", "https://-market.nilx.one", "https://#{"a" * 64}.example.org", "", nil, 7
    ].each do |origin|
      error = assert_raises(PrismHub::InputError, origin.inspect) { build(origin: origin) }
      assert_equal "hub.delivery_endpoint.origin.invalid", error.code
    end
  end

  def test_refuses_a_bad_prefix_and_a_weak_secret
    ["bot", "/bot/", "/bo t", "/bot?x", "//bot", "/" + "a" * 200, nil].each do |prefix|
      assert_equal "hub.delivery_endpoint.path_prefix.invalid",
        assert_raises(PrismHub::InputError, prefix.inspect) { build(path_prefix: prefix) }.code
    end
    ["short", "x" * 31, "x" * 257, ("x" * 31) + " ", "x" * 31 + "\n", nil, 12].each do |secret|
      assert_equal "hub.delivery_endpoint.secret.invalid",
        assert_raises(PrismHub::InputError, secret.inspect) { build(secret: secret) }.code
    end
  end

  def test_the_secret_never_shows_in_a_description
    endpoint = build

    refute_includes endpoint.to_s, SECRET
    refute_includes endpoint.inspect, SECRET
    refute_includes "#{endpoint}", SECRET
    assert_equal SECRET, endpoint.secret
    assert endpoint.frozen?
  end

  def test_the_principal_must_be_a_stable_reference
    assert_raises(PrismHub::InputError) { build(principal_id: "") }
  end
end
