# Architecture

Prism Hub follows the normative Prism engineering principles. Its required
shape is Clean Architecture: domain and use-case policy depend only on focused
ports; Rails, JSON, processes, PostgreSQL, jobs, and future OAuth providers stay
in outer adapters.

## Ownership

| Boundary | Owns | Must not own |
| --- | --- | --- |
| Domain | Immutable Hub channel, publication-request, delivery-intent, transport-binding, and authorisation values | Rails, JSON parsing, provider HTTP, persistence |
| Use cases | Channel discovery, execution orchestration, delivery-intent construction, authorization policy, and client-credential lifecycle | ActiveRecord, process spawning, provider tokens, HTTP responses |
| Ports | Focused channel lookup, Prism execution, Porter presentation, transport binding, principal persistence, and client-credential persistence capabilities | Concrete storage or runtime choices |
| Adapters | Environment configuration, PostgreSQL records/repositories, secret generation, and local process mechanics | Hub application policy |
| HTTP interface | Bearer extraction, request decoding, status mapping, OpenAPI surface | Provider, dispatch, capability, or channel authorization policy |

The Rails application is a host and persistence/job framework. The versioned HTTP
surface is a Rack adapter constructed with explicit dependencies; inner objects
never resolve themselves from Rails configuration or global state.

## Peer clients

The Hub is the shared platform boundary, not the backend of one preferred bot.
[`prism-hubot`](https://github.com/aiaiaiai-org/prism-hubot) is intended to be
Prism's most feature-complete reference bot, but stands at the same client
boundary as [`h-ua-bot`](https://github.com/0x0sky/h-ua-bot) and future clients.
These names are illustrative; no shared Hub code, schema, default route or
readiness check may require a particular client identity or runtime.

Each client authenticates as its own principal, receives explicit capability and
channel grants, and owns its interface and product behavior. Hubot's feature
breadth is not an authorization bypass. Reusable bot interfaces belong in
`prism-bot`, while platform capabilities belong behind the versioned Hub API.

Client availability and release lifecycles are independent: losing one client
must not stop Hub or delivery to other authorized clients. Client-specific
failures are isolated to the affected route and surfaced through the applicable
contract; no implicit fallback to Hubot or another client's credentials is
permitted. This is an architectural requirement, not a claim that every
existing route already satisfies it. See Prism's canonical
[ecosystem contract](https://github.com/aiaiaiai-org/prism/blob/master/docs/ecosystem.md#client-boundary).

## Client identity and authorization

The PostgreSQL identity boundary consists of normalized workspace,
service-principal, client-credential, capability-grant, and channel-grant tables.
ActiveRecord record classes live only under the adapter namespace. Domain,
use-case, and port files remain framework-independent and are checked in CI for
forbidden outward dependencies.

A service principal identifies one machine client globally; it does not identify
a human workspace or a bot lifecycle instance. Grants belong to that stable
principal, never to an individual credential. Credential issue therefore cannot
mutate grants. Credential issue generates a high-entropy
opaque `prism_client_v1_…` secret and stores only its SHA-256 digest. Expiry and
revocation are evaluated during credential lookup. Rotation creates the
replacement and revokes the prior credential in one database transaction;
revocation is idempotent.

The HTTP authenticator extracts a bearer secret and resolves it through the
credential repository to an immutable workspace-independent
`AuthorisationContext`. Missing, malformed, expired, or revoked credentials
produce `401`. A valid principal
without the required capability or channel grant produces `403` from application
use cases.

Actor resolution receives an explicit target workspace and proves access through
the resolved human identity's active `WorkspaceMembership`. A machine credential
can therefore serve multiple workspaces without becoming evidence for any one
human tenant. Historical workspace and bot-instance columns are retained only as
nullable migration data until the separate bot lifecycle model is introduced.

Actor onboarding is a separate machine capability and one atomic persistence
boundary. Provider evidence is either resolved to its existing canonical human
identity or committed together with a new public user ID, personal workspace,
provider binding, and owner membership. The HTTP response does not reveal
whether the transaction resolved or created state, and public user IDs never
reuse provider identifiers or database UUIDs.

Channel discovery requires `channels:read` and paginates only across granted
channels, so ungranted channel metadata is not exposed. Publication validation
and publishing require `publications:validate` and `publications:publish`
respectively. Every explicit target must be granted; if any target is denied the
entire request fails before channel lookup or Prism execution. Targets are never
silently filtered.

A legacy global bearer token exists only as an explicit migration bridge. It is
disabled by default with `PRISM_HUB_LEGACY_TOKEN_ENABLED=false`; enabling it
constructs an explicit migration context with all currently configured channels
and capabilities. Merely setting `PRISM_HUB_API_TOKEN` does not activate it.

A family product (`hub.v1`, [hub protocol](hub-protocol.md)) authenticates
with a product token from AIS instead of a Hub credential. This needs no
setting: AIS's address (`Bootstrap::AIS_ISSUER`) and Hub's audience
(`prism-hub`) are constants, a fact of the family rather than of a deployment.
A bearer that looks like a JWT is first offered to `AisProductTokenVerifier`;
if AIS does not vouch for it, it falls through to the scoped credentials and
the legacy bridge exactly as before. The verifier checks the token against
AIS's published JWKS (`HttpAisKeySource`: fetched only when such a bearer
arrives, cached five minutes, refreshed for an unknown key id at most once a
minute, last known keys kept while AIS is unreachable) and requires `iss` =
AIS, `aud` = `prism-hub`, an unexpired `exp`, the `hub.call` scope and no
`act` claim: only Hub itself asks AIS for relayed tokens. The token's `sub`,
the product's AIS client id, resolves to the active `ServicePrincipal`
provisioned with that `ais_client_id`; Hub's own capability and channel grants
for that principal form the `AuthorisationContext`. AIS says who the product
is; Hub decides what it may do. The binding in the database is the switch: a
principal without an `ais_client_id` is never reached this way, and one product
binds at most one principal.

One route takes no bearer: `POST /api/v1/ais/events`. AIS signs each event for this Hub, and
`AisPermissionEventVerifier` checks it against the same published keys
([publishing signals](trading-outcome-publication.md)).

## Publication flow

```mermaid
flowchart TD
    Request["Authenticated Hub publication request"] --> Auth["Capability + target grants"]
    Auth --> Draft["Immutable PublicationDraft"]
    Draft --> Channels["Resolve granted public channel IDs"]
    Channels --> Envelope["prism-execution.v1 envelope"]
    Envelope --> Gateway["ExecutionGateway port"]
    Gateway --> Runtime["Prism runtime adapter"]
    Runtime --> Response["Typed execution envelope"]
```

The client controls target order, variant selection, and dispatch policy. It
does not send provider IDs, channel references, credential references, or raw
tokens. The Hub expands those values from its server-side channel repository only
after authorization succeeds.

## Delivery presentation boundary

Prism Porter is a deterministic presentation and routing worker, not a transport
provider. Hub sends a versioned artifact plus an explicit logical route policy to
the `PorterGateway` port. The subprocess adapter speaks
`prism-porter.request.v1` and accepts only a contract-checked
`prism-porter.delivery-intent.v1` response.

A delivery intent contains the artifact identity, logical `workspace` and
`channel`, plain-text presentation chunks, and a deterministic idempotency key.
Hub independently verifies the artifact identity, logical context, chunk
sequence, and idempotency fingerprint before accepting the worker response.

Porter runs at dispatch rather than at enqueue, because the number of characters
one message may carry is a property of the surface that receives it. The outbox
therefore holds a `prism-hub.delivery-request.v1` envelope — artifact plus routes,
not yet split — and `DispatchDelivery` resolves the surface, derives the bound from
the targets, and only then renders. With several targets on one logical channel the
smallest limit wins: a split that fits the narrowest surface fits every other, while
a split sized for the widest cannot be delivered to the rest. An operator ceiling
(`PRISM_PORTER_CHUNK_MAX_CHARS`) may only lower that result, never raise it past what
a surface accepts.

A request may also carry a `view`: replace a message sent earlier
(`edit_message_id`), remove the ones it supersedes (`delete_message_ids`), arrive
without a sound (`silent`), and name what it is for (`slot` `board` or `status`,
with a `revision`). The bot acts on the first three (its `/api/v1/delivery`
contract); the hub keeps the rest. A view needs exactly one chunk, since an edit
replaces one message. After delivery the worker hands the bot's
`provider_message_id` to `DeliveryViewReceipts`, so the next change to that board
or status edits the message the person already has. A request without a view is
stored and delivered exactly as before.

Porter never receives Telegram chat IDs, topic IDs, bot tokens, or provider
credentials. Concrete transport coordinates remain Hub-owned state. Resolving a
logical context to a persisted Telegram surface binding and dispatching the
verified chunks are separate application boundaries; this worker integration
does not invent either one.

## Alert subscriptions

An alert subscription says where a person is, roughly, and what they want to hear about. It belongs to the person's personal workspace, one per workspace, and only the active workspace owner may set or clear it; the owner is rechecked under a workspace lock inside each change.

The position is a grid cell and never a coordinate: H3 resolution 6, about 3 km across, as 15 lowercase hexadecimal digits. The client derives the cell from the position it was given and sends only the cell. The Hub has no way to receive coordinates and the table has no column that could hold one; a request carrying `lat` or `lon` is refused as malformed. The cell still sits next to an identity, so it is coarse but not anonymous, and a client should say so.

`clear` deletes the row. Nothing about where the person was is kept, and no event history is written, unlike bot lifecycle.

The categories are `drone`, `bomb`, and `missile`. The database checks the cell pattern and the category list as well as the domain does.

Reading sources, assessing them, and telling subscribers is the signal loop, described in [`signal-alerts.md`](signal-alerts.md).

## Telegram surface bindings

`TelegramSurfaceBinding` is the Hub-owned bridge from a Porter's logical context
to a concrete Telegram transport surface. A binding belongs to one workspace and
one persistent bot instance, names one logical channel, and stores only the
Telegram `chat_id` plus optional `message_thread_id` needed to address that
surface. Provider identity evidence is not reused for this purpose.

An active logical `(workspace, channel)` maps to exactly one active Telegram
surface. Within one bot instance, an active root chat or topic maps to exactly one
logical context. Physical surface uniqueness is deliberately scoped by
`bot_instance_id`; Telegram chat/topic coordinates are not treated as global
route identity across different bot instances. Root chat and each topic are
distinct surfaces, so one Telegram chat may host several independent Prism routes
without state or delivery leakage.

Binding mutations require an active workspace owner and are audited with creator
and revoker identities. Revocation is retained as history and frees both active
uniqueness constraints for an explicit rebind. Disabled bot instances cannot
receive new bindings; paused instances keep their bindings because pause controls
execution, not ownership of the route.

The persistence adapter is intentionally below the future HTTP/client surface.
Exposing an authorized bind/resolve operation and dispatching verified Porter
chunks through a provider adapter are separate changes.

## Security boundary

- Hub API credentials are distinct from provider credentials.
- Raw scoped client credentials are never persisted or included in `inspect` output.
- Invalid authentication and insufficient authorization remain distinct `401`/`403` states.
- Ungranted channel discovery is filtered before pagination; explicit publication targets fail closed.
- Request bodies have a bounded size and strict top-level fields.
- Runtime and Porter commands are arrays passed directly to `exec`; no shell parses command text.
- Runtime and Porter stdout are size-bounded and contract-checked. Stderr and request payloads are never reflected to clients.
- Telegram route ownership is persisted independently from Telegram human identity evidence.
- A timeout or malformed worker response is observable as a stable `503`, not retried implicitly.
- `outcome_unknown` remains a Prism result and must never be transformed into a normal retryable failure.

## Extension rules

New OAuth, scheduler, channel-persistence, transport-binding, or job implementations
enter as adapters to new focused ports only when a proven use case needs them.
New providers do not add branches to Hub policy: they are configured as channels
and implemented in `prism`. Remote execution or Porter transports may replace
local process adapters without changing use cases or public API contracts.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
