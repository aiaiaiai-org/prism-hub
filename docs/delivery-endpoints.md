# Delivery endpoints

Hub does not know its clients. Each client tells Hub, once, where to deliver the messages Hub renders for
it, and Hub keeps that as data. A new client is a new row, never a new environment variable or a new
deployment of Hub.

## Registering

A client authenticates with its own credential (it needs the `delivery_endpoints:manage` capability) and:

```
PUT /api/v1/delivery-endpoint
{"origin": "https://client.example.org", "path_prefix": "/bot", "secret": "<32-256 printable characters>"}
```

- `origin` is an https origin on a public DNS name: no path, credentials, query or fragment, and no IP
  address, `localhost` or internal suffix (`.local`, `.internal`, …). Hub will connect to it, so it must not be
  a way into a private network.
- `path_prefix` is empty or slash-separated segments (`/bot`), for a client served behind a shared host.
- `secret` is what Hub sends in `x-prism-bot-delivery-secret`. The client verifies it. Generate it with
  `openssl rand -hex 32`.

Registering again replaces the endpoint. `GET` returns the origin, prefix and update time, never the secret.
`DELETE` removes it; deliveries for that client then stay queued (`hub.delivery_endpoint.unregistered`)
rather than going anywhere else.

A client can only read and change its own endpoint.

## How a delivery finds its endpoint

A delivery targets a surface binding, the binding belongs to a bot instance, and the bot instance belongs to
a client. Hub sends to that client's endpoint. A client without one falls back to the single bot Hub was
configured with before this existed (`PRISM_BOT_ORIGIN`, `PRISM_BOT_DELIVERY_SECRET`,
`PRISM_BOT_PATH_PREFIX`); once every client has registered, that fallback can be removed.

## The secret at rest

The secret is sealed with AES-256-GCM under a key Rails derives from `SECRET_KEY_BASE`. No new deployment
secret exists. Rotating `SECRET_KEY_BASE` makes stored secrets unreadable: deliveries fail with
`hub.delivery_endpoint.secret_unreadable` until each client registers again.

## What it deliberately does not do

The wire format of a delivery is still the bot contract (`POST <origin><prefix>/api/v1/delivery` with a chat
id, text and idempotency key). A client that needs another transport is a separate gateway, chosen by the same
endpoint record when that is needed.

<!-- © 2026 aiaiaiai · aiaiaiai.org -->
