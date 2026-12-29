# Builds the push relay. The build context is this package's folder.
FROM swift:6.4-noble AS build
ARG SWIFT_BUILD_JOBS=2
WORKDIR /workspace
COPY Package.swift Package.resolved ./
RUN --mount=type=cache,id=phoneio-relay-swift-6.4,target=/workspace/.build,sharing=locked \
    swift package resolve --force-resolved-versions
COPY Sources Sources
COPY Tests Tests
RUN --mount=type=cache,id=phoneio-relay-swift-6.4,target=/workspace/.build,sharing=locked \
    swift build -c release --product phoneio-relay --static-swift-stdlib --jobs "$SWIFT_BUILD_JOBS" \
    && mkdir /output \
    && cp "$(swift build -c release --show-bin-path)/phoneio-relay" /output/phoneio-relay

FROM ubuntu:noble AS runtime
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 10001 --user-group --no-create-home relay
COPY --from=build /output/phoneio-relay /usr/local/bin/phoneio-relay
USER 10001:10001
ENV PORT=8080
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/phoneio-relay"]
