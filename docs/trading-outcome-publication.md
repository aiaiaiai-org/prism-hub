# Selected trading outcomes → social publication (TODO)

Status: proposed first product integration; not a live publication route.
No exchange order, provider authorization, or automatic publish is enabled by
this document.

## Intent

Publish selected successful, closed trades belonging to an explicitly
authorized owner on that owner's selected Threads profile. This is a
marketing channel for the Market product; it is not an all-trades feed.
The initial pilot uses one managed channel connected under a personal AIS
identity. Connecting another social profile must not enable cross-posting.

## Ownership and event flow

```mermaid
flowchart LR
    Market["0xda-market / Trading Lab: verified owner outcome"] --> Signal["Prism Signal: typed ingress"]
    Signal --> Hub["Prism Hub: policy, queue, channel, receipt"]
    Hub <--> AIS["4x-ais: account grant + credential authority"]
    Hub --> Porter["Prism Porter: Threads presentation"]
    Porter --> Hub
    Hub --> Publish["Prism Publish: provider-neutral execution"]
    Publish --> Threads["Threads: selected profile"]
```

- Market is the authority for a real trade only when it has verified
  execution, fees, funding where applicable, and final closing evidence.
  Trading Lab owns explicitly labeled paper trades and simulated outcomes.
  A followed trader's position is not the owner's trade. A signal, an
  agreement to observe, or a profitable historical replay is not a fill.
- The producer supplies immutable owner, trade/close identity, timestamps,
  source environment and final financial fields via Signal. It supplies no social
  provider credentials or concrete account IDs.
- Hub resolves the verified owner, queries AIS for the active social-account
  grant and operation-specific protected credentials, and checks the explicit
  channel and enabled rule; enqueues, validates, deduplicates,
  schedules and persists receipt/reconciliation state. One human may have
  many connected profiles; only the selected granted channel is eligible.
- Porter creates a deterministic, channel-specific presentation. Formatting,
  language, brevity, tone and CTA can vary; the instrument, side, return,
  source, evidence and realized/paper status cannot be invented or changed.
- Publish uses the existing provider adapter. It does not own user identity,
  trade-selection rules or market calculations.
- AIS owns human sign-in identity, managed profile ownership/grants and the
  target encrypted provider credential vault. Trading-specific configuration,
  marketing rules and publication state belong outside AIS. No direct Prism
  sibling calls; Hub mediates the route and never calls provider publish APIs.

## Eligibility (first rule, opt-in)

1. The owner explicitly accepted/entered the trade and the final close is
   recorded for that same owner. Do not substitute leader performance.
2. The outcome is final and the clean realized return (or the separately
   labeled simulated net return) is strictly greater than 5%. For a margined
   position, document the denominator as net PnL / committed margin; never
   interchange price movement, gross return on exposure, and return on margin.
   Where an instrument uses another denominator, the producer must declare
   it and the rule must explicitly accept it before publication.
3. Deduct verified applicable fees and funding; paper outcomes use the
   simulation's documented costs and assumptions. Missing, inconsistent or
   provisional cost/close/ownership evidence is ineligible, not zero. No
   synthetic, test, or replay event publishes by default.
4. The selected profile is connected with a current provider publishing
   permission and the owner has enabled this exact rule and channel.
   Losing trades and results at or below the threshold remain internal;
   retain all results for honest measurement. Present posted successes as
   individual cases, not a representative track record, guaranteed return,
   or evidence of overall profitability. No compulsory all-trades link or
   report in each post.

## Event and presentation contract (proposed, version before implementation)

| Field | Purpose |
| --- | --- |
| outcome_id, close_revision | Stable deduplication identity |
| owner_ref | Trusted owner reference, never rendered |
| result_kind | realized or paper, never inferred |
| instrument, direction | Verified instrument and LONG/SHORT |
| opened_at, closed_at | Source event times |
| gross_pnl, fees, funding, net_pnl | Decimal amounts and currency, with coverage status |
| net_return_pct, return_basis | Producer-computed decimal plus explicit denominator |
| source, final, evidence_ref | Provenance and finality; private evidence stays private |

The initial Threads adapter supports text posts up to 500 characters. Example
fixture (illustrative only, not a real result):

> BTC · SHORT ✅  
> +6.24% net return on margin · paper simulation  
> 0xda-market / Trading Lab

A real outcome instead uses the verified realized label. Output may use
approved product CTA text, but not new financial claims or personal balances.
Generate a preview exactly as it would be published, with no provider call.

## Delivery and safety

- Persistent deduplication key based on owner, stable outcome ID and
  destination; presentation versions and correction handling must not
  accidentally republish the same close. New version requires a separate
  explicit correction policy.
- Check current account grant, channel and toggle again at dispatch, not
  only at enqueue; failure never falls back to another social profile.
- If creation failed before a publish call, bounded retry may be safe. If
  the final provider outcome is unknown, reconcile the container/post before
  retrying. Store redacted receipt and public post ID/URL, not access tokens.
- Keep queue pending, paused, failed, published and outcome-unknown distinct.
  Provide per-channel pause and disable, a bounded cadence, no historic
  backfill by default, and audit outcome/source/permission changes.
- The target credential authority is AIS. Hub brokers a bounded protected
  execution envelope/capability to Publish alone; no raw token in the
  producer, Signal, shared state, Hub logs, chat, Porter or public responses.

## Implementation order and acceptance

- [ ] Establish the owner/connected-profile authorization and credential
  lifecycle in AIS, typed Signal ingress, and explicit Hub channel binding. Validate the selected Threads credential via
  no-publish preflight.
- [ ] Define producer schema and fixtures for accepted owner trades versus
  copied leader events, exact 5% boundary, below threshold, negative,
  missing fee/funding data, duplicate close, wrong owner, stale/provisional
  outcome, paper versus realized label and unsupported return denominator.
- [ ] Add deterministic Porter Threads presentation; validate length and
  compare numeric text to event fields. No generative model rewrites facts.
- [ ] Implement durable Hub event inbox/queue, exact channel authorization,
  policy toggle off by default, dedupe, pause, rate limit and receipt.
- [ ] Run end-to-end test provider fixtures, including timeout after publish,
  revoke before dispatch, duplicate delivery, channel mismatch and retry.
  No live post during ordinary CI.
- [ ] User selects one verified profile, reviews a preview and approves a
  controlled test post. Verify provider post URL and Hub receipt separately.
  Enable automatic selected successes only after explicit owner activation.

## References

- [Trading Lab research and paper-only boundary](https://github.com/0xda-market/trading-lab/blob/master/README.md)
- [Market product documentation](https://github.com/0xda-market/docs)
- [Target Prism ecosystem contract](https://github.com/aiaiaiai-org/prism/blob/master/docs/ecosystem.md)
- [Hub identity/social-account model (current persistence)](identity.md)
- [Hub architecture](architecture.md)
- [Prism Porter](https://github.com/aiaiaiai-org/prism-porter)
- [Prism Publish Threads adapter](https://github.com/aiaiaiai-org/prism-publish/blob/master/docs/providers/threads.md)

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
