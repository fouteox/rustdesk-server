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

`.github/workflows/sync-upstream.yml` runs every day and needs no secret:

1. `.github/scripts/import-upstream.sh` takes the upstream `master` commits that are at least
   72 hours old and applies their diff as one commit, without anything under `.github/`. The
   last imported upstream commit is recorded in `.github/upstream-commit`. Upstream can never
   add or change a workflow of this repository.
2. `cargo test` runs on the result. A conflict or a failing test stops the run before anything
   is pushed, and the published image stays the previous one.
3. The import is pushed to `master`, then `build-image.yml` publishes the next revision when
   the code differs from the last published version. A change merged by hand is published the
   same way, on the next run or with "Run workflow".
4. Renovate proposes the new version to fouteox/gitops, where it is merged by hand.

Each run enables the workflow again: GitHub disables a schedule after 60 days without activity
in a public repository, and upstream can stay quiet that long.

The fork does not merge upstream, so GitHub shows it behind `rustdesk/rustdesk-server`. That
is expected: `.github/upstream-commit` is the reference.

After a conflict, import by hand, on a branch of `master`:

```sh
last=$(cat .github/upstream-commit)
git fetch https://github.com/rustdesk/rustdesk-server.git master
target=<the upstream commit named by the failed run>
git diff --binary "$last" "$target" -- . ':(exclude).github' ':(exclude)libs/hbb_common' | git apply --3way --index
git update-index --cacheinfo "160000,$(git rev-parse "$target:libs/hbb_common"),libs/hbb_common"
echo "$target" > .github/upstream-commit
```

Resolve the conflicts, run `cargo test`, commit, merge. The fork's code lives in
`src/rendezvous_server.rs` (everything named `stream_*` or `Stream*`, and `register_pk`),
`src/peer.rs` (`via_stream`) and `src/relay_server.rs` (`REAL_IP_HEADER`). The test
`websocket_peer_registers_and_is_reached_on_its_connection` covers the whole path.
