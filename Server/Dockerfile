# Aus dem Hauptordner bauen: docker build -f Server/Dockerfile .
FROM swift:6.2-noble AS build
WORKDIR /src
COPY NahWegKit NahWegKit
COPY Server Server
RUN cd Server && swift build -c release --product NahWegServer \
    && cp "$(swift build -c release --show-bin-path)/NahWegServer" /NahWegServer

FROM swift:6.2-noble-slim AS base
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /NahWegServer /usr/local/bin/NahWegServer
ENV DATA_DIR=/data
EXPOSE 8080
HEALTHCHECK CMD curl -fsS http://localhost:8080/health
CMD ["NahWegServer"]

# Home Assistant bindet /data mit Rechten für root ein.
FROM base AS homeassistant
ARG VERSION=0
LABEL io.hass.type="app" io.hass.arch="amd64" io.hass.version="$VERSION" \
    org.opencontainers.image.source="https://github.com/moppel1306/NahWeg"

FROM base AS server
RUN (id -u 1000 >/dev/null 2>&1 || useradd --uid 1000 --user-group nahweg) \
    && mkdir /data && chown 1000:1000 /data
USER 1000:1000
