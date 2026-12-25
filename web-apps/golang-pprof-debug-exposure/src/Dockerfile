# A small Go service built from the standard library only. debug.go decides
# where net/http/pprof is served: the copy in this context puts it on the
# public mux, the patched state overlays one that serves it on 127.0.0.1:6060.
FROM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src
ENV CGO_ENABLED=0 GOFLAGS=-mod=mod GOPROXY=off GOTOOLCHAIN=local
COPY go.mod main.go debug.go ./
RUN go build -trimpath -o /out/ledger-api .

FROM alpine:3.23@sha256:ff7f0c727dd796aa36787bfcd9a64bf35a6ce72a73451b3359fde849b6703d63
COPY --from=build /out/ledger-api /app/ledger-api
USER 65534:65534
EXPOSE 8080
CMD ["/app/ledger-api", "-listen", ":8080", "-tenant", "acme-payments", "-upstream-token", "VS-PPROF-ARGV-7c1e5a90d2"]
