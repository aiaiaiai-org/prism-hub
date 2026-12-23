# Prism Hub

Prism Hub is the control-plane boundary for Prism installations. It exposes one
versioned client API, resolves public channel IDs to server-side Prism bindings,
and invokes `prism-execution.v1` without duplicating provider behavior.

This repository is the first executable foundation, not a claim that the whole
control plane exists. It currently provides:

- bearer-authenticated `v1` endpoints for idempotent actor onboarding, actor
  resolution, personal bot lifecycle, channel discovery, validation, and publication;
- persistent per-workspace bot lifecycle state with `active`, `paused`, and
  `disabled` semantics plus retained lifecycle events;
- provider-global social-account persistence separated from human account access;
- multi-target publication requests whose provider, channel, and credential
  bindings stay server-side;
- an injected Prism execution port with a hardened local-process adapter;
- HQBase Mail device OAuth, encrypted credential persistence, automatic access/
  refresh-token rotation, and Prism Mail digest execution;
- explicit Clean Architecture boundaries and framework-independent tests;
- an OpenAPI 3.1 contract intended for generated clients such as `prism-bot`.

Social-account provisioning and access-management APIs, scheduling, publication
persistence, approvals, and audit history remain later increments. Production
activation is available through an explicit manual workflow; the configured
`prism-runtime` and `prism-mail` executables remain independent runtime
dependencies of the Hub process.

## Target role: sole orchestrator, not publication transport

The family direction is documented in the
[Prism ecosystem contract](https://github.com/aiaiaiai-org/prism/blob/master/docs/ecosystem.md).
This is a migration target, not the current API's implemented status.

- Operational inputs (external observations and explicit authenticated client
  requests) enter through Signal and reach Hub. Hub is the only mediator
  between Prism runtime components; no sibling-to-sibling service calls.
- Hub resolves a registered route, requests human/managed-profile permission
  and operation-specific protected credentials from 4x-ais, calls the state,
  product and processing components as needed, and requests Porter
  presentation. Each component returns to Hub.
- Hub checks the permission again at dispatch (today against its own copy of
  the signed events AIS pushes to `POST /api/v1/ais/events`; whether the target
  also asks AIS at dispatch is not decided yet) and passes the selected
  variant and bounded execution material only to Publish (the form of that handover is not
  decided yet).
  Publish alone calls the third-party publication provider and returns its
  typed receipt (or unknown outcome) to Hub. Hub owns orchestration and
  delivery control, not product calculations or provider secret storage.
- AIS owns the target personal identity, managed account grants and credential
  vault. Existing Hub local human/social account projections, encrypted
  credentials and configured channel binding are transitional boundaries,
  not a new identity authority. Raw tokens do not reach clients, Signal,
  Porter, shared state or logs.
- New Threads publishing follows this path. Existing direct client-to-Hub
  calls and Telegram delivery through bot adapters stay working until
  migration to Signal ingress and Publish egress is tested; no direct
  provider publication by Hub in the target. General read-only results are
  returned to the client without external publication.

## Current dependency boundary

```mermaid
flowchart TD
    Client["prism-bot / prism-panel"] --> API["Prism Hub API v1"]
    API --> UseCases["Hub use cases"]
    UseCases --> Ports["Focused ports"]
    Adapters["Rails / process / PostgreSQL adapters"] --> Ports
    Adapters --> Prism["prism-execution.v1"]
```

Clients submit public `channel_id` values. Only the environment-backed channel
repository can expand them into `provider_id`, `channel`, and `credential`
references. Raw provider tokens are never accepted by the API.

## Local setup

1. Install Ruby `4.0.6` and PostgreSQL.
2. Copy `.env.example` values into your process environment.
3. Install dependencies with `bundle install`.
4. Run `bin/rails server`.

Scoped client credentials are the primary authentication path. The legacy
`PRISM_HUB_API_TOKEN` is read only when
`PRISM_HUB_LEGACY_TOKEN_ENABLED=true`; otherwise Hub does not require it.
Family products (`docs/hub-protocol.md`) may instead present an AIS product
token; it needs no setting here (see `docs/architecture.md`).
`PRISM_HUB_CHANNELS_JSON` is an array of configured channels:

```json
[
  {
    "id": "personal-threads",
    "label": "Personal Threads",
    "provider_id": "meta.threads",
    "channel_ref": "0x0sky",
    "credential_ref": "threads.personal",
    "capabilities": {
      "formats": ["post"],
      "text": true,
      "media_kinds": []
    }
  }
]
```

`PRISM_RUNTIME_COMMAND_JSON` must be a JSON array, not a shell command string.
The default is `["prism-runtime", "--json"]`.

## API

The canonical contract is [`openapi/prism-hub.v1.yaml`](openapi/prism-hub.v1.yaml).

| Endpoint | Purpose |
| --- | --- |
| `GET /healthz` | Process liveness only |
| `POST /api/v1/actors/onboard` | Resolve or create an identity, personal workspace, and owner membership |
| `POST /api/v1/actors/personal/resolve` | Resolve an existing personal actor without creating state |
| `POST /api/v1/actors/resolve` | Resolve provider evidence and verify human workspace membership |
| `POST /api/v1/bot-instances/personal/status` | Read the current personal bot lifecycle state |
| `POST /api/v1/bot-instances/personal/pause` | Persistently pause the caller-owned personal bot instance |
| `POST /api/v1/bot-instances/personal/resume` | Resume a paused personal bot instance |
| `GET /api/v1/channels` | Paginated public channels and publishing capabilities |
| `POST /api/v1/publications/validate` | Complete Prism preflight, no publish action |
| `POST /api/v1/publications` | Explicit multi-target publish request |
| `PUT`, `GET /api/v1/publication-rules` | A product's rules for posting its signals to permitted profiles |
| `POST /api/v1/publication-signals` | Post a signal to the profiles whose rules it meets, at most once |
| `POST /api/v1/ais/events` | Permissions from AIS, proved by its signature instead of a bearer |

API calls require `Authorization: Bearer …`; publication calls also require an
`Idempotency-Key` header. Validation never crosses the provider publish
boundary. Publication behavior is selected explicitly with
`require_all_valid` or `independent`.

Channel discovery accepts `limit` (1–100, default 50) and an opaque `cursor`.
Every HTTP response carries `X-Request-ID`; typed HTTP error bodies repeat the
same value as `request_id` for support correlation. Channel capabilities are
declarative configuration and must match the active Prism provider adapter.

## Production deployment

This repository only publishes: after Full CI verifies a `master` head,
`Publish image` pushes and attests `ghcr.io/aiaiaiai-org/prism-hub:<commit>`.
`aiaiaiai-org/infra` verifies that provenance and deploys on its own;
`Validate deploy` checks the repository-side publish contract.

The infra repository owns production target selection, SSH credentials,
release activation, rollback, and retention. Runtime secrets stay here and
reach infra only encrypted, per release. See
[`docs/deployment.md`](docs/deployment.md) for the boundary and Environment
contract.


## Verification

```bash
bundle exec rubocop
bundle exec brakeman --no-pager --quiet -w2
bundle exec rails test
bundle exec rails zeitwerk:check
bundle exec rake prism_hub:check
```

The normative ecosystem rules live in Prism's
[`engineering-principles.md`](https://github.com/aiaiaiai-org/prism/blob/master/docs/engineering-principles.md).
Repository-specific boundaries are described in
[`docs/architecture.md`](docs/architecture.md), and the precise implemented/TODO
split is in [`docs/status.md`](docs/status.md).

No public software license has been selected for this repository yet. The
source is publicly visible, but `prism`'s Apache-2.0 license must not be inferred
to apply here.

## Weekly digest preview

The operator can send one `prism.trading-weekly-digest` JSON artifact (any version the pinned Porter renders) on
standard input to `bin/prism-hub-preview-trading-digest --workspace NAME
--channel NAME`. The client names its own logical context; Hub holds no client
default. Configure `PRISM_PORTER_COMMAND_JSON` to a Porter build that supports
`trading.weekly-digest`. Hub builds a normal delivery intent using Porter's
presentation for that context and never resolves a recipient, enqueues an
outbox entry, or contacts Telegram.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
