# Build the API as a static binary, then ship it on a distroless base.
#
# The result is a single binary plus CA certificates and tzdata. tzdata matters
# more than it looks: all scheduling is done in Europe/Athens, and a container
# without the zone database would silently fall back to UTC and materialize
# every recurring trip an hour or two off.

# The Expo web build, served by the API under /app so that a phone without
# the APK (every iPhone) can use the app in a browser. EXPO_PUBLIC_API_URL has
# no port, which src/api/baseUrl.ts reads as "the API is this page's origin".
FROM node:22-bookworm-slim AS web

WORKDIR /src/app
COPY app/package.json app/package-lock.json ./
RUN npm ci --legacy-peer-deps --no-audit --no-fund
COPY app/ ./
# The XYZ tile template the maps draw from (src/map/tiles.ts). There is no
# default: the key belongs to whoever deploys. Empty means every map shows its
# fallback. Expo inlines it into the bundle, so it is public once served.
ARG EXPO_PUBLIC_MAP_TILES_URL=""
# The provider's credit that goes with it. Empty means the OpenStreetMap credit.
ARG EXPO_PUBLIC_MAP_ATTRIBUTION=""
RUN EXPO_WEB_BASE_URL=/app EXPO_PUBLIC_API_URL=https://carpool.haroldpoi.dev \
      EXPO_PUBLIC_MAP_TILES_URL="${EXPO_PUBLIC_MAP_TILES_URL}" \
      EXPO_PUBLIC_MAP_ATTRIBUTION="${EXPO_PUBLIC_MAP_ATTRIBUTION}" \
      npx expo export --platform web --output-dir /out/web

FROM golang:1.25-bookworm AS build

WORKDIR /src

# Dependencies first, so a code change does not re-download the module cache.
COPY go.mod go.sum ./
RUN go mod download

COPY . .

# CGO off keeps the binary static; trimpath and -s -w drop local paths and debug
# tables from the image.
RUN CGO_ENABLED=0 GOOS=linux go build \
      -trimpath -ldflags="-s -w" \
      -o /out/api ./cmd/api
# The operator's tool for QR stops: docker compose exec -T api /guest-stop …
RUN CGO_ENABLED=0 GOOS=linux go build \
      -trimpath -ldflags="-s -w" \
      -o /out/guest-stop ./cmd/guest-stop

FROM gcr.io/distroless/static-debian12:nonroot

COPY --from=build /out/api /api
COPY --from=build /out/guest-stop /guest-stop
# Region fixtures are seeded at boot when REGION_FIXTURE points at one.
COPY --from=build /src/fixtures /fixtures
COPY --from=web /out/web /web
ENV WEB_DIR=/web

USER nonroot:nonroot
EXPOSE 8080

ENTRYPOINT ["/api"]
