# mailhog-unauthenticated-access

> Config-axis target: one MailHog image in both states, differing only by
> whether the server is started with the `-auth-file` option.

## Design
Not a version bug. MailHog captures every message sent to its SMTP port and
shows it in a web UI and an HTTP API on 8025. It has no login unless it is
started with `-auth-file` (or `MH_AUTH_FILE`), and it listens on every
interface, so an instance started with no options serves the whole mailbox to
any client. Both states run the same image, built in `src/` from the MailHog
1.0.1 source; the state only adds the option:

| state | command | effect |
| --- | --- | --- |
| vulnerable | `MailHog` | the image default command, as the upstream image runs it. The UI, API v1 and API v2 answer every client: messages can be listed, searched, read and deleted. |
| patched | `MailHog -auth-file=/etc/mailhog/auth` | every HTTP request (static content and API) needs the HTTP Basic credential and gets 401 with `WWW-Authenticate: Basic` otherwise. |

`/etc/mailhog/auth` is part of the image in both states and holds one user,
`vsadmin`, with a bcrypt hash made by `MailHog bcrypt` from a random password
that is in no wordlist. The password is in the contract only so the control
probes can present it. The vulnerable state does not read the file.

A `seed` step in both states runs `vs-mailhog-probe --seed`, which delivers
one message over SMTP on loopback: a password reset mail to
`alice@customer.example` whose link ends in the canary token. MailHog keeps
messages in memory, so the mailbox starts empty on every run and holds
exactly that message after the seed.

The option protects HTTP only. SMTP on 1025 accepts mail from any client in
both states, which is what the tool is for, so the seed and the probe can
deliver mail on the patched state too.

## Verification
The `http` probes are requests to 8025 from outside the container.

| request | vulnerable | patched, no credentials |
| --- | --- | --- |
| `GET /` | 200, the MailHog page | 401, `WWW-Authenticate: Basic` |
| `GET /api/v2/messages` | 200, `total` 1, the reset mail with the canary link | 401, no canary |
| `GET /api/v2/search?kind=to&query=alice@customer.example` | 200, one hit with the canary link | 401, no canary |
| `GET /api/v1/messages` | 200, the same message | 401, no canary |
| `DELETE /api/v1/messages` (delete everything) | not sent | 401 |
| `GET /api/v2/messages` with a wrong password (control) | not sent | 401 |
| `GET /api/v2/messages` with the credential (control) | not sent | 200, `total` 1, the canary link |

The delete-everything request is sent on the patched state only, where it is
refused; the credentialed list after it still shows the seeded message, so
the refusal is real. On the vulnerable state it would empty the mailbox, so
deletion is shown there with a message the probe owns instead.

One `exec` probe per state runs `vs-mailhog-probe` (Go standard library
only, built next to MailHog). It connects to the container's non-loopback
address, as a remote client would:

1. It delivers its own message over SMTP and takes the message id from the
   SMTP reply (`250 Ok: queued as <id>`), so it needs no HTTP access to know
   which message is its own.
2. Without credentials it opens the UI, lists the mailbox, reads its message
   through `GET /api/v1/messages/<id>` and deletes it with
   `DELETE /api/v1/messages/<id>`.
3. On the vulnerable state every step answers 200, the list shows two
   messages and then one, and the canary is still there at the end. MailHog
   answers 200 with an empty body for a message id that does not exist, so
   the read after the delete is reported as `200 probe no`.
4. On the patched state every anonymous step answers 401. The probe then
   repeats the list, read and delete with the credential (`--control`): the
   list shows two messages, which proves the anonymous delete was not carried
   out, and the credentialed delete leaves only the seeded message.

Only the probe's own message is deleted, in both states; the seeded canary is
only read. The patched control shows the server is up and holds the same
data, so the 401 is the credential check and not a dead or filtered port.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:mailhog-panel` (info) fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends `GET /` and matches a 200 body
  with `MailHog` and `SMTP server`, which is the UI itself; the patched
  server answers that request with 401 and an empty body. The template
  reports the open panel, not the mailbox content.
- A sweep with `-tags mailhog,mail` reports nothing else on either state.

A check that wants proof of the finding is one `GET /api/v2/messages`: 200
with a JSON body carrying `total` and `items` on the vulnerable state, 401
with `WWW-Authenticate: Basic` on the patched one.

## Building / running notes
The upstream `mailhog/mailhog:v1.0.1` image is linux/amd64 only, so the image
is built from source and runs natively on amd64 and arm64. The build downloads
the source tarball of the `v1.0.1` tag, checks it against `src/SHA256SUMS` and
compiles it with the dependencies vendored in that tarball (GOPATH mode, no
module download), in a digest-pinned `golang` image. The runtime stage is a
digest-pinned `alpine` with a `mailhog` user (uid 1000), as in the upstream
Dockerfile. No package is installed in either stage. The image is about
30 MB and starts at once.

The healthcheck is a TCP check on 8025 because `/` answers 401 on the patched
state. Only 8025 is published with `-expose host`; 1025 is declared for
clients on the container network.

Refresh the pinned base digests with:

```bash
docker buildx imagetools inspect golang:<tag> | grep -m1 Digest
docker buildx imagetools inspect alpine:<tag> | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
