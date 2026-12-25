# MailHog 1.0.1, built from the upstream source tarball of the v1.0.1 tag
# (checked against SHA256SUMS) with the dependencies vendored in that tarball,
# so the build needs no module download. The upstream mailhog/mailhog:v1.0.1
# image is linux/amd64 only; this build runs natively on amd64 and arm64.
#
# The runtime stage follows the upstream Dockerfile: alpine, a mailhog user
# with uid 1000, ports 1025 (SMTP) and 8025 (HTTP). No package is installed in
# either stage. vs-mailhog-probe is the seed and verify helper (Go standard
# library only), and /etc/mailhog/auth is the credential file the patched
# state passes with -auth-file; the vulnerable state does not read it.
#
# The state is chosen by the command line in contract.yaml, not here.

FROM golang:1.22.12-alpine3.21@sha256:1699c10032ca2582ec89a24a1312d986a3f094aed3d5c1147b19880afe40e052 AS build
ENV GO111MODULE=off CGO_ENABLED=0 GOPATH=/go GOFLAGS=-trimpath
WORKDIR /fetch
COPY SHA256SUMS ./
RUN set -eux; \
    wget -q -O MailHog-1.0.1.tar.gz https://github.com/mailhog/MailHog/archive/refs/tags/v1.0.1.tar.gz; \
    sha256sum -c SHA256SUMS; \
    mkdir -p /go/src/github.com/mailhog; \
    tar xzf MailHog-1.0.1.tar.gz -C /go/src/github.com/mailhog; \
    mv /go/src/github.com/mailhog/MailHog-1.0.1 /go/src/github.com/mailhog/MailHog
RUN cd /go/src/github.com/mailhog/MailHog \
 && go build -ldflags "-s -w -X main.version=1.0.1" -o /out/MailHog .
COPY vs-mailhog-probe /go/src/vs-mailhog-probe
RUN cd /go/src/vs-mailhog-probe \
 && go build -ldflags "-s -w" -o /out/vs-mailhog-probe .

FROM alpine:3.21.3@sha256:a8560b36e8b8210634f77d9f7f9efd7ffa463e380b75e2e74aff4511df3ef88c
COPY --from=build /out/MailHog /out/vs-mailhog-probe /usr/local/bin/
COPY auth /etc/mailhog/auth
RUN set -eux; \
    adduser -D -u 1000 mailhog; \
    chmod 0755 /usr/local/bin/MailHog /usr/local/bin/vs-mailhog-probe; \
    chmod 0644 /etc/mailhog/auth; \
    MailHog -version | grep -F '1.0.1'
USER mailhog
WORKDIR /home/mailhog
EXPOSE 1025 8025
CMD ["MailHog"]
