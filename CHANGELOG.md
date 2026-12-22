# Changelog

All notable changes to Prism Hub will be documented here.

## Unreleased

### Added

- Product signals can be routed to a person's connected profile (`docs/trading-outcome-publication.md`):
  `POST /api/v1/ais/events` takes AIS's signed profile permissions, `PUT`/`GET /api/v1/publication-rules` registers and
  reads a product's own rules, and `POST /api/v1/publication-signals` posts what qualifies, at most once
  (`publications:publish`, for clients bound to an AIS product). Off until a person permits a profile and a rule is
  enabled. A migration adds `profile_permissions`, `publication_rules` and `signal_publications`.
  The image ships the Porter that renders `trading.lead-close-post`.
- `POST /api/v1/records/read` (records:write): a client reads where one of its own records stands (version, status,
  open offers, current body and keys); another client's record is not found. It keeps no copy of what it gave Prism.
- Trader Watch delivery accepts `trading.trader-trades` (`trading-lab.trader-trades.v1`, id
  `trading-lab-trader-trades-<hex>`), and a page of trades may replace the page before it (`edit_message_id`), as a
  close replaces its card.

### Changed

- Trader Watch private delivery (`POST /api/v1/trader-watch/private-delivery`) is no longer paused (owner's decision of
  2026-11-29). It delivers to the endpoint the calling client registered with `PUT /api/v1/delivery-endpoint`, so it needs
  no environment configuration; without a registered endpoint it answers 503 and sends nothing. The preview route is
  unchanged.
- A queued notification that waited longer than its useful life is retired unsent. The delivery worker marks
  every undelivered outbox entry older than `PRISM_DELIVERY_WORKER_MAX_AGE_SECONDS` (default 21600, six
  hours, counted from when it was queued, not from its last retry) as `expired` before it claims work, in
  one statement, and logs `hub.delivery.expired` with the count. After an outage of the bot or of the hub the
  backlog is no longer delivered all at once; the entries stay in `delivery_outbox_entries` with
  `last_error_code = 'hub.delivery.expired'`. A migration adds `expired` to the status constraint. Mail
  digests older than the maximum age are retired the same way.
- Delivery moved to `aiaiaiai-org/infra`'s pull model: `Publish image` pushes and attests
  each Full CI-verified `master` head, and infra deploys it. `Deploy production`,
  `Deploy Prism PostgreSQL`, the infra recipient scripts and `INFRA_DEPLOY_TOKEN` are removed;
  runtime secrets stay in this repository's `production` Environment and never go to infra.
- `Publish image` also seals the runtime secrets to the target server's public key and publishes
  them as `ghcr.io/aiaiaiai-org/prism-hub:<sha>.secrets`, attested like the image.
- Delivery presentation now runs at dispatch instead of enqueue. The outbox holds a
  `prism-hub.delivery-request.v1` envelope and Porter is invoked once a surface is
  resolved, so the message split follows the target that receives it.
- The chunk bound is derived from the resolved targets, taking the smallest limit when
  several are bound to one logical channel. `PRISM_PORTER_CHUNK_MAX_CHARS` became a
  ceiling that can only lower that bound; previously any value up to 100000 was passed
  through and produced messages Telegram rejects.
- `PRISM_PORTER_COMMAND_JSON` and `PRISM_PORTER_TIMEOUT_SECONDS` are now read by the
  delivery worker rather than the enqueue command.

- Decoupled machine client credentials from human workspaces and bot lifecycle instances.
- Made actor resolution authorize an explicitly requested workspace through human membership.

### Added

- Delivery endpoints are data, not deployment configuration (API version `0.1.0-alpha.11`). A client with
  `delivery_endpoints:manage` registers where Hub delivers its messages with
  `PUT /api/v1/delivery-endpoint` (`origin`, `path_prefix`, `secret`), reads it with `GET` (never the secret)
  and removes it with `DELETE`. The secret is stored sealed with a key derived from `SECRET_KEY_BASE`. The
  delivery worker sends each message to the endpoint of the client that owns the surface;
  `PRISM_BOT_ORIGIN`, `PRISM_BOT_DELIVERY_SECRET` and `PRISM_BOT_PATH_PREFIX` remain the endpoint of any client
  that has not registered one (h-ua-bot today), so nothing changes until a client registers.
- `POST /api/v1/telegram/surfaces/bind` is now part of the OpenAPI contract (API version
  `0.1.0-alpha.10`), and `bot_instance_id` is optional: omitted, it is the calling bot's own
  instance in that workspace. Bot instance identifiers are not part of the public API, so a client
  could not have supplied one.
- The signal loop: `bin/prism-hub-signal-scheduler` reads public Telegram channels through `prism-signal-collect poll`, keeps a window of evidence, assesses it with `prism-signal-runtime` (`prism-signal.v1`), and fans the result out to alert subscriptions by cell into the delivery outbox as `signal.alert` artifacts. An alert reaches a person once per assessment and at most once per cool-down per hazard class; a retraction reaches only the people who were told the alert, and names other reports that still cover them; an expiry says nothing. New tables `signal_evidence`, `signal_source_cursors`, and `signal_alert_deliveries`; clearing a subscription also deletes what the person was told. See `docs/signal-alerts.md`.
- Personal alert subscriptions: one subscription per personal workspace holding a resolution 6 grid
  cell (about 3 km), the categories (`drone`, `bomb`, `missile`) and a nearby-warnings flag. The client
  derives the cell from a position and sends only the cell, so the Hub never receives coordinates.
  `POST /api/v1/alert-subscriptions/personal/{status,save,clear}`, the
  `alert_subscriptions:read` and `alert_subscriptions:manage` capabilities, and API version
  `0.1.0-alpha.9`. Clearing deletes the row.
- Idempotent provider-backed actor onboarding with public user IDs and personal workspaces.
- Read-only provider-backed personal actor resolution for stateless clients.
- Per-workspace persistent bot lifecycle state with audit history.
- Personal bot lifecycle status, pause, and resume API operations.
- Provider-account persistence separated from human access through `SocialAccount` and `SocialAccountAccess`.
- Initial Clean Architecture foundation.
- Versioned channel, validation, and publication API contract.
- Injected `prism-execution.v1` process adapter.
- Provider-neutral Prism Porter gateway with strict `prism-porter.delivery-intent.v1` verification.
- Audited Telegram surface bindings from logical Porter context to chat/topic transport coordinates.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
