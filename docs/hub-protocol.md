# hub.v1: how the aiaiaiai family works through Prism Hub

Status: proposed. Nothing here is deployed. Where a part already exists in
code, the section names it.
Scope: one parent, aiaiaiai, and its products, the **family**: 0x1
(`nilx-one/*`), 0xda-market (`0xda-market/*`), Prism, and the ones that come
later. AIS (`aiaiaiai-org/4x-ais`) is the family's identity.

## Decisions

Owner decisions, 2026-11-11:

1. The protocol is **`hub.v1`**. "Family" is the name for the set of products.
2. **Prism Hub is the family's relay, router and orchestrator.** Every
   cross-service request, response and event travels through Hub, including
   calls to AIS. A service knows Hub's address and the target's logical service
   identifier, never the target's network location. The one exception is
   [the front door](#the-front-door-sign-in-and-tokens): sign-in and tokens.
3. The **person pass** (below) needs no consent screen: confirming the
   purchase is consent enough.
4. **Many products take real money**, not only 0xda-market: App Store and
   Google Play purchases inside the apps, later others.
5. **One identifier per product**, the same everywhere: `0x1`, not `0x1` in
   one place and `nilx-one` in another.

Owner decision, 2026-11-12:

6. **No refund after activation.** Once an entitlement is `activated`, the
   order is final ([refunds](#refunds)).
7. **A store refund after activation removes the status, nothing more**
   (2026-11-12). No ban, no account penalty.
8. **AIS links a person's accounts across the family; the products then talk
   to each other** (2026-11-12). Asked by 0xda-market, AIS says which Bond of
   the 0x1 universe this person is. From then on Market needs no AIS for that
   person: it addresses 0x1 by that Bond, and Prism Hub routes the requests
   between the two ([the family link](#the-family-link)).
9. **Seeds live only in 0x1** (2026-11-12). Seed ₴€£ is 0x1's in-game
   currency. Nobody else holds a balance or a copy of one; 0xda-market uses
   seeds only to sell Special and other 0x1 products, and asks 0x1 itself.

## Relay-first topology (owner decision, 2026-11-12)

**Prism Hub knows where services are, not what they own. Services know how to
talk to Hub, not how to reach each other.**

AIS, 0x1, 0xda-market, Prism and future services are peers on the transport.
AIS is the authority for identities, not a gateway above Hub. For example,
`0xda-market → Hub → AIS → Hub → 0xda-market` answers an authorized
`identity.providers.list` query. The caller does not resolve AIS's endpoint,
and AIS does not need to know the caller's endpoint. The same rule applies
to every pair of services, including AIS-originated calls.

- **Service registry:** Hub maps logical service IDs and operations to target
  endpoints; only Hub owns and resolves these routes. Callers specify a
  destination ID and operation, not an arbitrary URL (no open proxy).
- **Request/response relay:** Hub authenticates the caller, checks an
  operation- and target-specific grant, forwards the request with a verifiable
  caller identity, and returns the target's response. Domain authorization
  and domain decisions remain with the target owner.
- **Payload non-retention:** Hub must not persist request bodies, responses,
  person passes, provider evidence or event payloads in databases, queues,
  logs, traces, dead-letter stores or backups. Payload may exist in bounded
  process memory while in flight; erase references after completion.
- **Metadata:** Hub may persist its registry, grants and minimal operational
  correlation metadata (request ID, route, status, timing), never personal
  or domain payload. Avoid person identifiers and secrets in metadata.
- **Unavailable target:** return an explicit retryable failure. Durable
  delivery requires a source-owned outbox and receiver-side deduplication;
  Hub can retry while the sender retains the payload, or relay a reference
  retrieved from the owner. Hub must not promise guaranteed delivery after
  a crash if no owner retains a replayable event.
- **Orchestration:** Hub may coordinate multi-step workflows using
  non-sensitive correlation/state references, but cannot own order payloads,
  purchase state, wallets, identities or other product facts. The owner of
  each domain fact persists and commits it.

- **Ingress:** the [canonical ecosystem contract](https://github.com/aiaiaiai-org/prism/blob/master/docs/ecosystem.md)
  keeps authenticated `hub.v1` relay and AIS events directly in Hub. Hub
  authenticates and invokes Signal only for observations and client actions
  admitted to Prism processing, not for ordinary family service relay.
- **Porter and Publish:** Porter renders the payload in flight and returns
  presentation to Hub. Hub dispatches to Publish, which owns channel API
  execution, including interaction replies. Existing direct channel delivery
  is transitional. The sender receives its acknowledgement only after the
  channel accepts. Hub holds no durable payload; the source-owned outbox
  repeats definite failures with the same event id. Unknown outcomes require
  reconciliation before retry; the event id remains the idempotency key.
  Hub's existing `delivery_outbox_entries` stores an `intent_payload`;
  `hub.v1` traffic does not use it.

The sections below follow this decision: no part of this document gives Hub
an order store, a queue or a payload outbox.

### The front door: sign-in and tokens

Three things go straight to AIS at its public address,
`https://auth.aiaiaiai.org`, and never through Hub:

1. **The sign-in page.** The person's browser opens AIS itself: the address
   bar shows the one place where the password is typed.
2. **The sign-in's own back half:** discovery, the code exchange at `/token`,
   and JWKS. OpenID Connect binds a token to the issuer's own address (`iss`),
   and a client must fetch the keys from that address to trust the token.
   This is the contract `nilx-one/core` `aiaiaiai_sign_in` already verifies;
   it does not change.
3. **Product tokens** (`client_credentials` at `/token`). A product needs the
   token before it can speak to Hub at all, and Hub itself needs AIS's keys to
   check it, so neither can depend on Hub.

These are not service-to-service business calls: they are how anybody gets a
credential in the first place. So a Hub outage never signs anybody out or
blocks a sign-in; it only pauses what products ask of each other. Everything
else AIS does for a product (`people.link`, `accounts.put`, passes, `identity.providers`,
subject translation, identity events) goes through Hub like any other call.

## Who owns what

| Who          | Owns                                                                                       | Never owns                  |
| ------------ | ------------------------------------------------------------------------------------------ | --------------------------- |
| AIS          | people, `pub_dress`, password, sessions, provider bindings (Telegram, …), pairwise `sub`, tokens for people and products, person passes, **the family link**: which account a person holds in each product (their Bond in 0x1) | seeds, balances, items, game state |
| Prism Hub    | the product registry and its grants, routing of requests, order routing and correlation metadata, transient event fan-out, telling people (Porter → Hub → Publish → channel) | balances, debits, catalogs, game state |
| 0x1          | the Bond, the Avaia, the **Seed ₴€£ wallet** (the only one), inventory, the subscription clock, what a paid thing becomes in the game | prices, offers, checkout; who the person is elsewhere |
| 0xda-market  | catalog, categories, SKUs, prices, quotes, its checkout and payment providers             | balances it does not issue  |
| App stores   | the in-app payment and its signed transaction (reached through the product whose app sold) | everything else             |

A currency belongs to the product that issues it. Seeds are issued by 0x1, so
only 0x1 holds, debits or credits them. No other product keeps a balance or a
copy of one.

## The rules

1. **One fact, one owner.** Only the owner writes a fact; everyone else asks.
2. **Hub orchestrates, the owner commits.** The hub decides what happens next
   and to whom; a debit and what it pays for are still one transaction inside
   the owner of the money. The hub never holds a balance, order payload or durable order state and never takes part
   in that transaction.
3. **A hub outage delays, it never loses or doubles.** Requests carry an
   idempotency key end to end (the order id). Events stay in their sender's
   outbox until the receiver acknowledged them; Hub keeps none. A repeat confirms the first result.
4. **Navigation is never proof.** A browser coming back with an order id
   proves nothing; only an authenticated answer from the owner does.
5. **Pairwise subjects.** Each product knows a person only by its own `sub`,
   and no answer ever carries another product's `sub`. Only AIS can say that
   two products' accounts are the same person: once, through the family link,
   which names the account (the Bond) and never 0x1's `sub`; or for one
   operation, through the person pass, which only its audience can read.
6. **Proof the person is here.** Nobody asks about a person by a bare
   identifier (a Telegram id, a `pub_dress`). Otherwise any product could ask
   "is Telegram 123 a person, a player, how rich" about everybody. The one
   standing identifier is a linked account (the Bond) that a product got from
   AIS through `people.link`, which itself needed that proof
   (decision 8).
7. **No shared databases or cookies.** HTTPS through the hub, and events;
   sign-in and tokens directly at AIS.
8. **`hub.v1` only grows.** A breaking change is `hub.v2`, run in parallel
   until every product has moved.

## Signed Bond interaction traffic: trust versus completion

Prism transit is **not a third Bond** and is never the service that signs,
closes, notarizes or stores a private `bond.chain`. This remains true for
requests that contain a buyer's signed Intent, a marketplace response and a
digital settlement/fulfillment receipt.

A family product supplies its **own AIS-issued product credential** with the
intended target service and operation. The transit verifier validates issuer,
signature, audience, expiry, caller identity and the relevant service grants;
it does **not** trust a Boolean `verified` stamp asserted by a caller or an
unverified request header. Normal identity/authority lookups go through this
relay, while direct OIDC/JWKS/product-token bootstrap at AIS remains the
explicit exception already documented above.

The relay routes an opaque, versioned operation envelope and may check only
the bounded routing metadata needed for authorization and delivery. It
MUST NOT need to decrypt a private Bond intent or examine the item SKU,
price, signed content, receipt details or Chain history simply to route.
It MUST NOT store payloads or user relationship data. An AIS-issued,
audience-scoped person or authority attestation can accompany a request when
its contract calls for one; the destination still independently verifies
the attestation and applies its own operation and domain authorization.

The target (for example `0xda-market`) validates the specific buyer action,
performs only its owned work, and returns its own authorized result and
evidence using the original correlation and idempotency identity. A product
or relay signature authenticates that product's communication; it MUST NOT
be presented as a customer's `sk_bond` signature or a human
representative's Business Bond signature.

**Neither a second signature nor a successful delivery is a universal
Chain-completion predicate.** The interaction-owning contract defines the
required counterpart action, result evidence and terminal outcome. The two
participating Core runtimes can independently verify the same terminal
history; the relay never emits a `chain.close` instruction. A missing
`RECEIVE` or another required action remains missing even if all transport
hops succeeded. Any automatic digital-purchase completion requires a
separately authorized 0x1 contract and cannot be enabled by routing policy.

This section is a boundary clarification, not a claim that end-to-end
Bond signatures, attestation delegation or digital auto-completion are
implemented in `hub.v1`.

## Credentials

- **People** sign in only through AIS, directly (the front door): OIDC code
  + PKCE, pairwise `sub`, EdDSA `id_token`. 0x1 does this today; 0xda-market and Prism follow (`cell` skin for
  0x-products, `slug` for the rest).
- **Products** prove who they are with an AIS token: `client_credentials`
  with `private_key_jwt` (each product signs with its own Ed25519 key; no shared
  secrets), `aud=prism-hub`, `exp` ≤ 5 minutes, asked of AIS directly.
- **The hub** verifies the token, finds the product's `ServicePrincipal` and
  checks its grants (the capability-grant model Hub already has, extended
  from channels to products). Built: [architecture](architecture.md#client-identity-and-authorization),
  with AIS's side in `aiaiaiai-org/4x-ais` `docs/runtime.md`. It forwards a request with its own AIS token,
  `aud=<target product>`, and an `act` claim naming the product that asked.
  The target trusts the hub and still knows who is asking.

This replaces per-pair secrets, such as the HMAC handoff between 0x1 and
0xda-market today (`nilx-one/core` `market_issuer`); that keeps working until
the move.

## The registry and grants

A product's entry in the hub:

```json
{
  "product": "0xda-market",
  "ais_client_id": "0xda-market",
  "events_uri": "https://0xda-market.nilx.one/hub/events",
  "issues": [],
  "takes_money": ["market_psp"],
  "may_ask": { "ais": ["link"], "0x1": ["wallet.balance", "subscription"] },
  "may_report": [],
  "may_order_from": ["0x1"],
  "subscribes": ["identity.*", "order.*", "entitlement.*"]
}
```

- `issues`: currencies the product is authority for (`0x1`: `["seeds"]`).
- `takes_money`: payment methods it may report as paid (`0x1`: `["app_store",
  "google_play"]`).
- `may_ask`: which claims about a person it may ask of which product
  (`ais: link` is `people.link`).
- `may_report`: the products whose links it may write to AIS with
  `accounts.put`: only its own (`0x1`: `["0x1"]`).
- `may_order_from`: which issuers it may place orders with.

Nothing listed, nothing allowed. A new product is one entry.

Who enforces what: **Hub** checks the caller's grant for the operation and its
target before it relays anything (`may_ask`, `may_report`, `may_order_from`);
it never opens the payload to do so. **The target** then applies its own
domain rules: AIS writes a link only for the product the caller is (the token's
`sub` or `act.sub`), and 0x1 answers only for a Bond that exists.

## The person pass

Where two products hold a [family link](#the-family-link) for a person, as
0xda-market and 0x1 do through the Bond, they use the linked account and need
no pass. The pass is for a one-off operation between products that keep no
link for that person.

What it is, plainly: when 0xda-market has to tell 0x1 *who* is buying, it
cannot say "0x1's user N", because Market only knows its own name for the
person. AIS gives a **pass**: a short signed note that says "for this one
operation, this person is 0x1's `sub` X", sealed so that only 0x1 reads it.

| Claim     | Value                                                    |
| --------- | -------------------------------------------------------- |
| `iss`     | `https://auth.aiaiaiai.org`                              |
| `aud`     | the product that will act (`0x1`)                        |
| `sub`     | the person's pairwise `sub` **for that product**         |
| `azp`     | the product that asked (`0xda-market`)                   |
| `purpose` | `claims` or `order:<order id>`                           |
| `exp`     | 15 minutes                                               |
| `jti`     | unique; accepted once                                    |

Market cannot reuse it or read anything from it. Hub carries it in flight
and never keeps it; the product that asked keeps it with its own order. It
replaces `pub_dress` as the join key, which breaks on a rename or a prefix
change (and which `nilx-one/core#116` likewise refuses as proof of anything).

The 15 minutes are the life of the order's authorization, the same window an
order has today. If the issuer has not claimed the order by then (Market, Hub
or the issuer was down too long), the order ends as `recipient_expired`:
nothing was debited, and a new attempt is a new order with a new confirmation.
A repeat *after* the commit needs no valid pass: the issuer answers from its
own receipt by the order id.

## The family link

AIS keeps, for each person, which account they hold in each product of the
family. For 0x1 that account is the Bond. AIS keeps the link and nothing about
the account itself: no balance, no subscription, no game state.

- **0x1 reports the link** (`accounts.put`, through Hub) when a Bond is
  created or attached to an AIS identity (`nilx-one/core#116`): "my `sub` X is
  Bond B". `B` is 0x1's stable Bond reference, not the `pub_dress`, which a
  rename can move. Only 0x1 may write a 0x1 link. Each report carries the
  `as_of` time 0x1 made it; AIS ignores a report older than the one it holds,
  so an outbox replay never moves a link backward.
- **Market asks AIS once** (`people.link`, through Hub) with proof the person
  is here: fresh signed Telegram evidence, or its own `sub` from a sign-in
  through AIS. AIS answers `unknown`, or the Bond reference with its current
  `pub_dress`, if the registry lets Market see 0x1 links (`may_ask`). The
  answer holds Market's own `sub` and the Bond, **never 0x1's pairwise
  `sub`**: the Bond reference is 0x1's public account id, not a subject.
- **From then on Market talks to 0x1, not to AIS.** It keeps the Bond
  reference with its own account for that person and names the Bond in every
  request to 0x1: the wallet's balance, the subscription, an order's
  recipient. Hub routes each request and checks Market's grant for it; 0x1
  answers from its own wallet and state.

```json
{ "sub": "<Market's own pairwise sub>", "accounts": { "0x1": { "bond": "<Bond ref>", "pub_dress": "0x0sky" } } }
```

## Asking about a person

### Market first (Telegram)

```mermaid
sequenceDiagram
    autonumber
    actor P as Person in Telegram
    participant M as 0xda-market
    participant H as Prism Hub
    participant A as AIS
    participant X as 0x1

    P->>M: opens the Market Mini App
    X-)H: accounts.put (earlier, from 0x1's outbox: sub X is Bond B)
    H-)A: relay
    M->>H: people.link · evidence: signed Telegram initData
    H->>A: relay (verify signature + freshness, find the Telegram binding)
    A-->>H: unknown | { sub, accounts: { 0x1: { bond: B, pub_dress } } }
    H-->>M: the same (Market keeps Bond B with its own account)
    M->>H: 0x1 wallet.balance · bond B
    H->>H: grant check (may_ask)
    H->>X: relay
    X-->>H: { denomination: seeds, balance, as_of }
    H-->>M: the same
```

Market asks AIS once per person. Every later request names Bond B and goes to
0x1 through Hub.

- Evidence is Telegram's signed `initData` or a Telegram login payload, never
  an id. AIS checks it with Telegram's third-party validation (Telegram's
  public-key signature over `initData`), so it never holds Market's bot token.
  The exact verification is to be confirmed against Telegram's current
  documentation before it is built.
- `unknown` means no aiaiaiai identity holds this Telegram account. Market can
  send the person to AIS to sign in or create one.
- **The wallet is read, never handed over.** 0x1's balance answer is a
  snapshot for drawing prices. Seeds are spent only by an order 0x1 commits
  itself, for Bond B.

Exists in part: Market already takes orders in Telegram, and 0x1 checks that
the ordering Telegram account is still bound to the paying Bond
(`SpendAuthorization::ProviderLink`).

### 0x1 first (`0xda-market.nilx.one/zoloti`)

1. A player taps through from the game. 0x1 opens a visit (exists:
   `market_visit`) and asks the hub for a pass `aud=0xda-market`.
2. The one-time handoff code carries the pass, the context (Market point,
   issuer `0x1`, the page to return to) and the claims granted for this visit.
3. Market answers with its catalog for that context: categories, SKUs, prices.
4. A purchase is an order like any other. The return to the game is confirmed
   by an authenticated order-state response from its owning seller/issuer via Hub, not by navigation (exists today as
   `market_return_confirmed`).

### Claims in `hub.v1`

| Claim            | Owner  | Answer                                   | Fresh for            |
| ---------------- | ------ | ---------------------------------------- | -------------------- |
| `link`           | AIS    | the Bond reference and its `pub_dress`, or `unknown` | until 0x1 reports a change |
| `wallet.balance` | 0x1    | `{ denomination, balance, as_of }` for a Bond | a minute        |
| `subscription`   | 0x1    | Core's `subscription_status` result for a Bond | its `valid_until_ms` |
| `catalog`        | Market | categories and SKUs for a context        | Market's cache       |
| `identity.providers` | AIS | names and status of the person's bound providers the asker may see; never credentials or tokens | the request |

## Orders: any seller, any payment, any issuer

The hub relays every cross-product order; the seller/issuer persist their own order facts and states. Hub may retain only non-sensitive correlation metadata. Three roles meet in it:

- **seller**: who offered and priced it (Market, or a product's own app);
- **payment**: how it is paid, and who vouches for that;
- **issuer**: who fulfils it (the owner of what is bought).

```json
{
  "id": "ord_01JD7Q8M3K6ZB9R2T4V5W7X8Y0",
  "seller": "0xda-market",
  "issuer": "0x1",
  "sku": "0x1_special_3m",
  "term": { "months": 3, "policy": "calendar_months_utc" },
  "price": { "price_id": 7, "amount_minor": 1920 },
  "payment": { "method": "seeds" },
  "recipient": { "bond": "<Bond ref from the family link>" },
  "status": "pending"
}
```

| `payment.method` | Paid when                                                    | Vouched for by |
| ---------------- | ------------------------------------------------------------ | -------------- |
| `seeds`          | the issuer debits them in the fulfilling transaction         | 0x1            |
| `market_psp`     | Market's payment provider confirmed it                       | 0xda-market    |
| `app_store`      | the App Store's signed transaction verified by the selling product | the app's product |
| `google_play`    | the Play purchase token verified by the selling product      | the app's product |

Life of an order:

```text
pending → paid → processing → fulfilled
        ↘ rejected            ↘ rejected (never after a debit)
fulfilled → refunded   (only before activation, see below)
```

For `seeds` the order goes straight from `pending` to `processing`: payment
and fulfilment are the same transaction in 0x1.

The issuer **retrieves** orders from the seller's durable outbox through Hub,
re-checks everything under its own lock, commits keyed by the order id, and
reports via Hub. A crash after the commit only repeats `fulfilled`.
The seller retains the replayable order until acknowledged; Hub holds no
order queue or payload. Existing `nilx-one/core` `market_issuer` currently
pulls from Market directly and must migrate to Hub-routed retrieval.

Rejections are one closed list: `invalid_terms`, `recipient_unknown`,
`recipient_expired`, `recipient_mismatch`, `insufficient_funds`,
`session_changed`, `account_unlinked`, `already_active`. 0x1's codes map one
to one (`visit_*` → `recipient_*`, `insufficient_seeds` →
`insufficient_funds`, `special_active` → `already_active`).

Store rules: inside an iOS or Android app, digital goods are sold through the
store's own purchase. Seeds already earned in the game may be spent in the app
like any in-game currency. Which store rules apply where is checked per
platform before each product's integration, not fixed here.

## Entitlement: what reaches the game

A fulfilled order becomes an **entitlement** in the issuer. The issuer alone
decides what it is in the product; the protocol fixes its life:

```text
issued → in_transit → stored → activated      (and revoked, after a refund)
```

In 0x1 this exists as `paid_special_items` (`paid`, `in_transit`, `stored`,
`activated`): the paid Special is a thing collected at a Market point, carried
in the grid, handed to the Avaia, and activated, which starts the subscription
clock.

## Refunds

**There is no refund after activation** (owner decision, 2026-11-12).

- **Before activation** (`issued`, `in_transit`, `stored`): a refund is
  possible. The seller reports `order.refunded`. The issuer revokes the
  entitlement: the thing leaves the grid, and for `seeds` the seeds go back to
  the wallet. Both happen in one transaction keyed by the order id.
- **After activation**: our own channels refuse. For `seeds` and `market_psp`
  the seller does not offer a refund, and the issuer refuses a refund of an
  activated order with `already_activated`.
- **App stores decide refunds themselves**, and we cannot stop them. When the
  App Store asks for consumption information about a refund request, the
  selling product answers that the content was delivered and used, with the
  activation time. Google Play has no such step. If a store refunds anyway,
  the seller records `order.refunded` with `after_activation: true` and relays it through Hub and the
  issuer **removes the status** that order gave: for Special, its remaining
  Special time is set to zero and the entitlement becomes `revoked`. Exclusive
  and anything not bought by that order stay as they are. Nothing else
  happens: no ban, no limit on buying again, however often it repeats.

`core/docs/subscriptions.md` in `nilx-one/core` still calls early refunds an
open authority decision; it takes this rule in its own change.

## End to end: Special for seeds, bought on Market

```mermaid
sequenceDiagram
    autonumber
    actor P as Person
    participant M as 0xda-market
    participant H as Prism Hub
    participant X as 0x1

    Note over M: Market already knows this person's Bond B (the family link)
    P->>M: Special · 3 months · pay in Seed ₴€£ · confirm
    M->>M: order pending, recipient Bond B (Market's own database)
    X->>H: orders.claim (issuer 0x1, seller 0xda-market)
    H->>M: relay
    M-->>H: order (recipient Bond B)
    H-->>X: order
    X->>X: lock Bond B's wallet · special_purchase_open · debit · issue item (one transaction, key = order id)
    X->>H: orders.report fulfilled
    H->>M: relay
    M->>M: order fulfilled
    M-->>P: "оплачено, предмет чекає у грі"
    X-)H: event entitlement.issued (from 0x1's outbox)
    H-)P: via Porter and Publish: Special прибув, забери на точці маркету
    H--)X: delivered (0x1 clears the event from its outbox)
    P->>X: in the game: collect → carry → activate
    X->>X: SubscriptionClock grants 3 calendar months
    X-)H: event entitlement.state_changed (activated)
```

The same order bought in the 0x1 iOS app differs only in `seller: "0x1"`,
`payment.method: "app_store"`, and a `paid` step 0x1 records itself after it
verifies the App Store transaction. Seller and issuer are then the same
product, and Hub only carries the events.

## Events

Every product publishes events to the hub; the hub transiently relays them to
subscribers. The publisher retains the durable outbox. One envelope:

```json
{
  "spec": "hub.v1",
  "id": "01JD7Q8M3K6ZB9R2T4V5W7X8Y0",
  "type": "order.fulfilled",
  "source": "0x1",
  "time": "2026-11-11T12:00:00Z",
  "subject": "<the receiver's own pairwise sub, or absent>",
  "data": { }
}
```

The sender writes the event to its outbox in the same transaction as the
change. Delivery is at least once, signed as a compact JWS with the sender's
key (the hub with its own on fan-out); the receiver deduplicates by `id`. The
sender clears an event from its outbox only when Hub has answered that every
subscriber acknowledged it, and any required channel delivery was accepted.

`subject` is the one field Hub rewrites: for each receiver it asks AIS, as a
caller of its own, for that receiver's pairwise `sub`, puts it in the envelope
in flight, and keeps neither. It never opens or changes `data`. A receiver
never sees another product's `sub`.

| Type                         | Source  | Meaning                                    |
| ---------------------------- | ------- | ------------------------------------------ |
| `identity.created`           | AIS     | a person exists for this product           |
| `identity.prefix_changed`    | AIS     | the public address moved; `sub` did not    |
| `identity.deleted`           | AIS     | erase this `sub`'s data                    |
| `order.paid`                 | seller  | payment confirmed (not for `seeds`)        |
| `order.fulfilled`            | issuer  | the issuer committed                       |
| `order.rejected`             | issuer  | final refusal, with the shared code        |
| `order.refunded`             | seller  | money went back                            |
| `wallet.debited`             | 0x1     | seeds left a wallet, with the order id     |
| `entitlement.issued`         | issuer  | the person owns a thing or a term          |
| `entitlement.state_changed`  | issuer  | `in_transit`, `stored`, `activated`, `revoked` |
| `subscription.changed`       | 0x1     | the effective tier or its deadline moved   |

A product that does not know a type ignores it.

## What the hub must be, now that everything passes through it

- **Highly available**, without a payload outbox or order store; source-owned
  outboxes and idempotent recipients permit retries after an outage.
- **Stateless about money**: no balances, no prices, no catalog copies.
- **Versioned on the wire**: `hub.v1` routes live in `openapi/` next to
  `prism-hub.v1.yaml`, checked by `script/check_contract`.
- **Inside its own architecture**: products, orders and events are new
  domain values and use cases behind ports, like channels and publications.
  Prism (`prism-core`) stays free of them; `prism/docs/ecosystem.md` gets the
  hub's new role in its own change.

## What exists and what is to build

Exists: AIS sign-in and issuer; `aiaiaiai_sign_in`, the Market visit, the issuer
worker, the atomic debit and Special grant, paid Special items and their life
in the game, the subscription rules (`nilx-one/core`); Hub's service
principals, capability grants and Porter delivery (this repository).

To build, each its own pull request:

1. **prism-hub**: products in the registry, AIS token verification,
   `people.link` and 0x1 claim routing, order relay
   and correlation, transient event fan-out with source-owned outboxes, Porter
   presentation and Publish delivery for `order.*` and `entitlement.*` in flight.
2. **4x-ais**: `client_credentials` with `private_key_jwt`, person passes,
   the family link (`accounts.put`, `people.link`), Telegram
   bindings and evidence, the identity outbox; `identity.providers`; the 0x1 client id becomes `0x1` before AIS goes live
   and before the legacy Bond migration (`nilx-one/core#116`) is activated,
   because that migration stores the pairwise `sub`, which depends on the
   client id.
3. **nilx-one/core**: report the Bond link to AIS; answer `wallet.balance`
   and `subscription` for a Bond through the hub; retrieve seller-owned orders through the hub; accept a pass as the
   recipient; revoke before activation and refuse after it; App Store and Play verification for in-app purchases; events.
4. **0xda-market**: sign in through AIS; resolve and ask through the hub;
   keep its own orders with their passes; serve `orders.claim` and take
   `orders.report` through the hub.
5. **prism**: `docs/ecosystem.md` names the hub's family role.
6. **infra**: product keys in host-owned secrets; then the HMAC handoff is
   retired.

## Open questions

1. Whether the registry is edited by hand (configuration) or by an operator
   API in the hub.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
