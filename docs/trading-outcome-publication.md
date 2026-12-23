# Publishing product signals to connected profiles

Status: the route is built and tested in Hub, and off: nothing is posted until a person permits a profile
and a product enables a rule. **It cannot post yet**: no build of `prism-runtime` with a Threads credential
is part of Hub's image (see [Not built](#not-built)).

## Who does what

Owner decision, 2026-12-22:

```mermaid
flowchart LR
    Person -->|connects and permits| AIS["4xAI Identity Service"]
    AIS -->|signed permission event| Hub["Prism Hub: rules and routing"]
    Lab["Product, such as Trading Lab: signals"] -->|artifact| Hub
    Hub <-->|artifact, text| Porter["Prism Porter: presentation"]
    Hub -->|one post| Publish["Prism Publish"]
    Publish --> Profile["The permitted profile"]
```

- **AIS** ties a person to their profiles and gives the permission
  ([design](https://github.com/aiaiaiai-org/4x-ais/blob/master/docs/meta-connected-profiles.md)). For these
  profiles AIS, not Hub's `SocialAccountAccess`, is the authority.
- **The product** is the source of signals. It measures results and registers its own rules.
- **Hub** routes. It knows no product, metric or threshold: all three are data a product registers, so the
  next product needs no code and no deployment.
- **Porter** owns the words. **Publish** owns the provider. Siblings never call each other: Hub mediates, and
  never calls a provider's publishing API itself.

Two parts of the target are not what the code does yet
([ecosystem contract](https://github.com/aiaiaiai-org/prism/blob/master/docs/ecosystem.md)): signals are to enter
through **Prism Signal** normalization invoked by Hub after authentication, where today
products submit directly without normalization; and **AIS** is to be the
vault for publishing credentials.

## Permission

AIS posts a security event to `POST /api/v1/ais/events`. There is no shared secret: the event is checked
against AIS's published key, and must name this Hub. Hub keeps the highest `revision` per product and
profile, so a late or repeated event changes nothing. Only an event that can never be valid is answered 400,
because AIS drops those; anything else it repeats.

## Rules

A client with `publications:publish`, bound to its AIS product, registers one rule per artifact kind and
profile. `GET /api/v1/publication-rules` shows its rules and the profiles people permitted it.

```
PUT /api/v1/publication-rules
{
  "artifact_kind": "trading.lead-close",
  "presentation_kind": "trading.lead-close-post",
  "metric": "follower_return",
  "above": "0.05",
  "locale": "uk-UA",
  "daily_limit": 3,
  "enabled": true,
  "profile": {"provider": "threads", "app_id": "<app>", "account_id": "<account>"}
}
```

- `metric` names a top-level payload field holding a decimal string. It must be **strictly** above `above`:
  `0.05` itself does not qualify. A null or missing metric is unknown, not zero, and never qualifies.
- Enabling needs a standing permission, and holds for the person who gave it: if the profile later belongs to
  somebody else, the rule stops until it is enabled again.
- `daily_limit` (1 to 50) bounds posts in any 24 hours. `enabled: false` is the pause.

This example is Trading Lab's: `follower_return` is the simulated net return of a follower, without leverage,
after fees, as a fraction. Above 5% is therefore `"0.05"`. It is not the lead trader's return, and not a real
trade of the owner. The public text says so, and says it is one chosen case.

## Signals

```
POST /api/v1/publication-signals
{"artifact": {"artifact_kind": "…", "artifact_id": "…", "payload": {…}},
 "observed_at": "2026-12-22T12:00:00Z", "expires_at": "2026-12-22T12:15:00Z"}
```

The answer has one result per enabled rule for that kind:

| `status` | Meaning | Repeat? |
| --- | --- | --- |
| `published` | Posted, with `url` when the provider gave one | Answers the same post |
| `ineligible` | `not_above_threshold`, `not_measured`, `before_rule`, `not_permitted`, `rule_disabled`, `daily_limit` | Judged again |
| `failed` | Definitely not posted; `error_code` says why | Tries again |
| `outcome_unknown` | May be public | Never tried again |
| `publishing` | Another request holds it, or Hub stopped midway | Never tried again |

- One artifact is posted at most once per rule. A changed text or threshold does not repeat it.
- The rule and the permission are checked again in the transaction that takes the right to post. A revocation
  Hub received before that stops the post. There is no fallback to another profile.
- Nothing observed before the rule was enabled is posted, so enabling publishes no history.
- `outcome_unknown` and a `publishing` that stays need a person to look at the profile.
- Hub stores the artifact's id, the outcome and the post's id and URL. It never stores the payload. A signal
  that got `failed` or no answer is the product's to repeat.

## Not built

- [ ] **The last step.** `prism-publish` has a Threads adapter, but `prism-runtime` registers no Threads
  provider and Hub's image ships no `prism-runtime`. Until then a qualifying signal answers `failed`.
- [ ] **Publishing credentials**: consent for `threads_content_publish`, encrypted storage and renewal in AIS,
  under the same Threads app id. AIS checks the authoritative current grant and issues the access token over authenticated TLS to Hub;
  Hub passes it privately to Publish (co-located stdin pipe). Both may handle it only in transient
  trusted memory, never persist or log it; Publish never calls AIS. Hub rechecks the local grant
  immediately before dispatch; provider scopes and expiry remain provider-defined. No raw token
  reaches the product, Signal, Porter, state, chat or a public response.
- [ ] **Signal normalization** at the authenticated Hub ingress for input artifacts; ordinary hub.v1 relays and signed AIS events stay direct.
- [ ] **Trading Lab's side**: registering the rule and sending closes here.
- [ ] Reconciling an unknown outcome with the provider.
- [ ] A controlled test post, approved by the owner, before any rule is enabled in production.

## References

- [Hub identity model](identity.md) and [architecture](architecture.md)
- [Prism Porter](https://github.com/aiaiaiai-org/prism-porter)
- [Prism Publish: Threads](https://github.com/aiaiaiai-org/prism-publish/blob/master/docs/providers/threads.md)

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
