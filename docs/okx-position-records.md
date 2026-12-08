# OKX position observations

Hub accepts public position pages from the separate `prism-signal-okx` collector.
The collector is stateless. A failed invocation is not an empty page.

`ObserveOkxPositions` validates the entire page before writing to Prism state.
The record kind is `exchange.position`, the subject is
`okx/<trader>/<sub-position-id>`, the subscription key is `okx/<trader>`.
The origin is `prism-signal`. Version 1 means first observed, not necessarily
opened live. The product must distinguish a baseline or late discovery from a
fresh opening using exchange time and its own subscription/observation history.

A new current position issues a record; changes to its disclosed facts supersede
that record; a history row with an explicit close time resolves it. Missing
positions, partial pages, failed reads and old unrelated history do not resolve
or issue records. Hidden fields do not erase prior known facts. The observed
time is the source page time, not the state service write time. No prices are
inferred and no paper or real trades are made by Prism.

`openTime` and `closeTime` come from OKX's clock and `observed_at` from ours, so a
time up to 60 s after the read is accepted as clock skew. `posSide` `net` names
no direction. A stale page is judged against the time of the last change, not of
the last read, which is why the order below matters.

The collector's exit names what to do: `hub.okx.collector.refused` (69, OKX
refused for good, such as a trader that no longer exists: stop reading it),
`hub.okx.collector.retry_later` (75) and `hub.okx.collector.untrusted` (65).
Clients cannot issue or revise `exchange.position` records: the kind is the
hub's own, so no client can take a position's subject first.

The scheduler must serialize calls per trader, process pages in observation
order, and retry a failed page before advancing its cursor. Already committed
versions of a retried page are skipped. A stale version conflict is a failure,
not an acknowledgement. Trading Lab will consume the ordered state versions
through Hub, maintain recipient-specific subscriptions, research and simulation,
and control notification freshness.

This change introduces the tested adapter and state-writing use case only. It
does not enable a worker, add an HTTP endpoint, change the deployed collector
pin, or replace the existing Trading Lab watcher. Those are separate cutover
steps and must not run both position writers for the same production feed.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
