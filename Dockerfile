# Image of the fork: static binaries built from this checkout, same layout as upstream's
# rustdesk/rustdesk-server (scratch, binaries in /usr/bin, working directory /root).
# Built natively for each architecture; the Rust image is pinned by digest and matches rust-toolchain.toml.
ARG RUST_IMAGE=rust:1.100.1-alpine3.24@sha256:18f976945a72e7862f00f6aa3b3c96e4abb0db4316dbb098498b0eb1b936c915
FROM ${RUST_IMAGE} AS build
RUN apk add --no-cache build-base linux-headers perl pkgconfig openssl-dev openssl-libs-static
ENV OPENSSL_STATIC=1
WORKDIR /src
COPY . .
# Offline query checks use the committed db_v2.sqlite3 through DATABASE_URL in .env.
RUN cargo build --release --locked --bins \
 && mkdir /out \
 && cp target/release/hbbs target/release/hbbr target/release/rustdesk-utils /out/ \
 && for bin in /out/*; do ! ldd "$bin" 2>/dev/null | grep -q '=>' || { echo "$bin is not static"; exit 1; }; done

FROM scratch
COPY --from=build /out/hbbs /out/hbbr /out/rustdesk-utils /usr/bin/
WORKDIR /root
ENV HOME=/root
