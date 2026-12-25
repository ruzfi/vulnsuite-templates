# mosquitto-unauthenticated-access

> Config-axis target: the same official `eclipse-mosquitto` image in both
> states. The vulnerable one runs the `mosquitto.conf` the image ships
> (`allow_anonymous true`); the patched one overlays a copy with
> `allow_anonymous false` and a password file.

## Design
Not a version bug. Mosquitto 2.x refuses anonymous clients unless the
configuration says otherwise, but the configuration file inside the official
Docker image opens a listener on 1883 with `allow_anonymous true`, and the
same two lines are what most quick-start guides tell people to write. Whoever
reaches the port can then subscribe to `#` and `$SYS/#`, read every retained
message and publish to any topic.

- vulnerable: the image's own `/mosquitto/config/mosquitto.conf`, untouched.
  It also defines a second listener, the broker's HTTP API and dashboard on
  9883, which follows the same setting and serves the listener table and the
  `$SYS` tree without credentials.
- patched: `files/patched/mosquitto.conf`, the shipped file with
  `allow_anonymous false` and `password_file /mosquitto/config/passwd` (the
  shipped comments are dropped). `files/patched/passwd` holds one user,
  `vs-operator`, as the salted hash `mosquitto_passwd` writes. The password is
  a random string that is not in any scanner wordlist.

Both states seed one retained message, `vs/canary`, so there is data to read.

What the patched state does and does not cover, as observed on this release:

- An anonymous CONNECT, or one with a wrong password, is answered with
  CONNACK return code 5 (MQTT 3.1.1) or reason code 0x87 (MQTT 5) and the
  connection is closed. The HTTP API answers 401 until it is given the same
  user and password as HTTP Basic credentials.
- It is authentication, not authorization. There is no `acl_file`, so every
  authenticated user can still read and write every topic.
- The listener is still plain TCP, so the credentials cross the network in
  clear text. A production broker adds TLS.

The broker starts as root and drops to the `mosquitto` user itself, as it does
in a stock deployment.

## Verification
The `net` probes on 1883 send hand-built MQTT packets. The sessions that
subscribe are opened by `vs-mqtt-probe` (an `exec` probe,
`files/common/vs-mqtt-probe`) with the image's own `mosquitto_sub` and
`mosquitto_pub`, one action per session, against the container's non-loopback
address. A `net` probe cannot do that part: a contract string cannot carry a
byte above 0x7f, which the SUBSCRIBE packet type (0x82) and a CONNECT with a
user name (flags 0xc2) both need.

| request | vulnerable | patched, anonymous | patched, login (control) |
| --- | --- | --- | --- |
| CONNECT, MQTT 3.1.1, no credentials | CONNACK return code 0 | CONNACK return code 5 | |
| PUBLISH `vs/probe`, QoS 1, same session | PUBACK | not sent | |
| CONNECT, MQTT 5, no credentials | CONNACK reason code 0 | CONNACK reason code 0x87 | |
| `GET :9883/api/v1/listeners` | 200, listener 1883 with `"allow_anonymous": true` | 401 | 200, `"allow_anonymous": false` |
| `GET :9883/api/v1/systree` | 200, the `$SYS` counters | 401 | |
| subscribe `$SYS/broker/version` | `mosquitto version` and the release | `Connection Refused: not authorised` | the same as vulnerable |
| subscribe `vs/canary` | the canary value | `Connection Refused: not authorised` | the canary value |
| subscribe `#` | `vs/canary` and its value | `Connection Refused: not authorised` | `vs/canary` and its value |
| subscribe `vs/probe` (before) | nothing retained | `Connection Refused: not authorised` | nothing retained |
| publish `vs/probe` retained, QoS 1 | accepted | `Connection Refused: not authorised` | accepted |
| subscribe `vs/probe` | `1337` | `Connection Refused: not authorised` | `1337` |
| publish empty retained `vs/probe` | accepted | `Connection Refused: not authorised` | accepted |
| subscribe `vs/probe` (after) | nothing retained | `Connection Refused: not authorised` | nothing retained |

The vulnerable probes show what the finding means: the broker's own state and
stored messages are readable and messages can be published without
credentials. The only writes are one QoS 1 message nobody is subscribed to and
one retained marker, cleared again by the same run; the seeded canary is only
read. No will message, no persistent session and no `$CONTROL` request is
sent.

The patched assertions are positive: the broker's own refusal code for each
anonymous CONNECT and its 401 for the HTTP API. A second run with the right
user and a wrong password is refused the same way. The control then logs in
and runs the same actions successfully, which shows the broker is up, holds
the same data and is fully working, so the refusals are the configuration and
not a dead or filtered port. Its `before` line shows that the anonymous
publish did not land.

## Detection
Run with nuclei v3.11.1 against both states, three times each (2026-12-25):

- `nuclei:unauth-mqtt-broker` fires on the vulnerable state (3/3) and stays
  silent on the patched one (0/3). It sends an MQTT 3.1.1 CONNECT with an
  empty client id and a SUBSCRIBE for `$SYS/#` and looks for `SYS/broker` in
  what comes back. On patched the broker answers CONNACK return code 5 and
  closes. The version it extracts on vulnerable has one digit too many: the
  regex runs on into the header byte of the next retained message.
- No other template tagged `mqtt` reported anything on either state.

The template takes the port from the target, so point it at the published
1883 port, not at the HTTP one.

## Building / running notes
The base is the official multi-arch `eclipse-mosquitto` image pinned by its
index digest, so the target runs natively on amd64 and arm64. Nothing is built
beyond the overlay layer. Every start is a fresh broker and the seed step runs
again. Port 1883 is marked `publish: true` because the HTTP port is the one
vulnsuite treats as primary.

On patched the broker logs three warnings about `/mosquitto/config/passwd`
(world readable, owner and group not `mosquitto`): an overlay file is copied
in as root. This release still loads the file; the log says a future one will
not. Subscribing to a topic with no retained message waits two seconds for
the timeout, so each `exec` probe takes about five seconds. To refresh the
digest:

```bash
docker buildx imagetools inspect eclipse-mosquitto:2.1.4-alpine
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
