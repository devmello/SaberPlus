# SaberPlus Sync: a home server for your notes, such as on an Umbrel.
# See docs/peer_sync.md. Build from the repository's root:
#   docker build -f sync_server/Dockerfile -t saberplus-sync .
# and run with a folder for the notes:
#   docker run -p 47615:47615 -v "$PWD/data:/data" --user 1000:1000 saberplus-sync

# Built on the machine doing the build, for the target's CPU.
FROM --platform=$BUILDPLATFORM dart:3.14 AS build
ARG TARGETARCH
WORKDIR /src
COPY sync_server/docker_pubspec.yaml pubspec.yaml
RUN dart pub get
COPY lib/data/peer_sync/peer_server.dart lib/data/peer_sync/peer_store.dart \
     lib/data/peer_sync/
COPY sync_server/server.dart sync_server/pairing_page.dart sync_server/
RUN arch=$([ "$TARGETARCH" = amd64 ] && echo x64 || echo "$TARGETARCH") \
 && dart compile exe sync_server/server.dart \
      --target-os linux --target-arch "$arch" -o /saberplus-sync

FROM gcr.io/distroless/cc-debian12:nonroot
COPY --from=build /saberplus-sync /saberplus-sync
ENV SABERPLUS_SYNC_DATA=/data
EXPOSE 47615
ENTRYPOINT ["/saberplus-sync"]
