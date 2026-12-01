# Fork: peer registration over WebSocket

This fork of [rustdesk/rustdesk-server](https://github.com/rustdesk/rustdesk-server) lets a
RustDesk client register and be reached through the WebSocket listener of `hbbs` alone. A
server that sits behind an HTTP reverse proxy or a tunnel, with no UDP and no raw TCP port
reachable from the clients, then works with the stock client and its **Use WebSocket** option.

Upstream keeps this for its Pro server: the open-source `hbbs` answers `NOT_SUPPORT` to a
registration that does not come by UDP
([#657](https://github.com/rustdesk/rustdesk-server/pull/657),
[#704](https://github.com/rustdesk/rustdesk-server/issues/704)). Everything else is upstream,
unchanged, under the same AGPL-3.0 licence.

## What changes

- `hbbs` accepts `RegisterPk` on the WebSocket listener (port 21118) with the same checks as
  over UDP. The connection stays open and becomes the delivery path of that peer: `PunchHole`,
  `RequestRelay` and `FetchLocalAddr` go through it instead of UDP.
- The server sends an empty frame every 12 seconds on a registered connection. The client
  echoes it, which keeps the peer online and the connection alive through proxies with an idle
  timeout. A connection silent for 40 seconds is closed and its peer is offline at once.
- A registered peer is found by its id, never by its address: behind a reverse proxy every
  client can carry the proxy's address without being mistaken for another.
- `OnlineRequest` is answered on the WebSocket listener too.
- `REAL_IP_HEADER` names the one header that carries the client address on the WebSocket
  listeners of `hbbs` and `hbbr`, for example `CF-Connecting-IP` behind Cloudflare. Unset,
  upstream's `X-Real-IP` then `X-Forwarded-For` applies.
- Registration over plain TCP (port 21116) stays unsupported: it needs the encrypted key
  exchange of the Pro server.

Sessions between two peers registered this way always go through the relay (`hbbr`, WebSocket
port 21119): the client disables direct connections in WebSocket mode.

## Deployment behind a reverse proxy

Route `/ws/id` to `hbbs:21118` and `/ws/relay` to `hbbr:21119`, with WebSocket upgrade, on one
host name. Nothing else needs to be reachable. Only the proxy may reach these two ports: the
address headers are trusted as they come.

On each client: ID server = the host name, Key = the server public key, **Use WebSocket** on.
The client uses `wss` only when its API server field starts with `https://`.

Give `hbbs` and `hbbr` the same key, for example the base64 secret key in `KEY`: `hbbr` then
refuses relay requests that do not carry the public key.

## Image

`ghcr.io/fouteox/rustdesk-server`, for amd64 and arm64, built by
`.github/workflows/build-image.yml` from the default branch. Same layout as upstream's
`rustdesk/rustdesk-server`: static binaries in `/usr/bin`, no shell, working directory `/root`.
Each version is signed with cosign (keyless, identity = that workflow on the default branch)
and carries its BuildKit provenance and a GitHub artifact attestation.

Versions are `<upstream version>-ws.<revision>`, for example `1.1.17-ws.1`.

## Following upstream

Merge `rustdesk/rustdesk-server` `master` into the default branch, run `cargo test`, then
publish a new revision with the workflow. The fork's code lives in `src/rendezvous_server.rs`
(everything named `stream_*` or `Stream*`, and `register_pk`), `src/peer.rs` (`via_stream`)
and `src/relay_server.rs` (`REAL_IP_HEADER`). The test `websocket_peer_registers_and_is_reached_on_its_connection`
covers the whole path.
