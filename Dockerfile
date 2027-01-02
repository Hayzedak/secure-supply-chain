# syntax=docker/dockerfile:1
# Base images are pinned by digest so a re-pushed tag can't change what we build on.
FROM docker.io/library/golang:1.27-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src
COPY app/go.mod ./
RUN go mod download
COPY app/ ./
ARG VERSION=dev
ARG COMMIT=unknown
# Static, stripped, reproducible binary: no cgo, no build paths, no VCS stamping.
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -buildvcs=false \
      -ldflags="-s -w -X main.version=${VERSION} -X main.commit=${COMMIT}" \
      -o /out/app .

# Distroless: no shell, no package manager, runs as uid 65532.
FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5
COPY --from=build /out/app /app
# Numeric uid so Kubernetes runAsNonRoot can verify it without reading /etc/passwd.
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/app"]
