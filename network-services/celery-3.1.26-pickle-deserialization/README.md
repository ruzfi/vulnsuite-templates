# celery-3.1.26-pickle-deserialization

> One Celery worker with a one-task module and default settings, next to a
> Redis broker without a password. The two states differ only by the pip lock:
> Celery 3.1.26.post2 (accepts pickle by default) or Celery 4.0.2 (JSON only
> by default).

## Design
This is an insecure default, not a bug with an identifier of its own. A
Celery worker deserializes every message it takes off its queue, and the 3.1
series accepts `pickle`, `json`, `msgpack` and `yaml` content unless
`CELERY_ACCEPT_CONTENT` says otherwise. Unpickling runs code chosen by the
sender, so whoever can write to the broker runs code in the worker. Two
things are needed and both states provide them in the same way:

- A worker consuming the queue. `src/vsapp.py` is the whole application: a
  `Celery` app pointed at the broker and one task, `vsapp.add`. It sets no
  serializer or content option, so each state runs on its release's
  defaults. `src/start` runs `celery -A vsapp worker --loglevel=INFO
  --concurrency=2` as the unprivileged user `celery` and copies the worker's
  output to `/var/log/celery/worker.out`.
- An attacker who can write to the broker. The `celery-redis` sidecar is the
  stock `redis` image with no `requirepass`. That is the precondition, a
  deployment weakness that no Celery release changes, so it is the same in
  both states.

`src/vs-broker-relay` forwards the target's port 6379 to the Redis sidecar
byte for byte. vulnsuite publishes ports of the target container only, and
the broker is the one network surface here, so the relay is what lets a
scanner reach it at the target's address. The verify probes do not use the
relay.

`src/Dockerfile` builds on the multi-arch `python:3.6.15-slim-bullseye`
image pinned by digest and installs `requirements.txt` with
`--require-hashes --no-deps`. Python 3.6 is the newest interpreter the 3.1
stack runs on: kombu 3.0 ships a package named `kombu.async`, and `async` is
a reserved word from Python 3.7 on. The vulnerable lock is the last 3.1
release with the dependencies of its time (kombu 3.0.37, amqp 1.4.9,
billiard 3.3.0.23, anyjson 0.3.3) and redis-py 2.10.6.

The patched state overlays `files/patched/requirements.txt` onto the build
context: Celery 4.0.2, the last release of the first series whose defaults
are `task_serializer = 'json'` and `accept_content = ['json']`, again with
the dependencies of its time (kombu 4.0.2, amqp 2.1.4, billiard 3.5.0.2,
vine 1.1.3) and the same redis-py. Base image, task module, launcher, relay,
probe and broker are identical. This is the vendor's change, so the states
differ by a release and not by one line. The same effect is available on 3.1
without upgrading, by setting `CELERY_ACCEPT_CONTENT = ['json']` (and the
serializer settings to match), which is what the 3.1 security guide and the
warning the 3.1 worker prints at startup both ask for; this target shows
the default instead.

What the patched state does and does not cover:

- The broker is exactly as open as before. Anyone who reaches it can still
  queue any registered task with arguments of their choice, read or delete
  queued messages and stop the work. Securing the broker (authentication,
  network restriction, TLS) is still required; the JSON default only removes
  the step from broker access to code execution through deserialization.
- An application that sets `accept_content` to include `pickle` on Celery 4
  or later is back in the vulnerable state.
- Neither 3.1 nor 4.0 is a maintained series. The pair is chosen to isolate
  the default, not as an upgrade recommendation.

## Verification
| check | vulnerable (3.1.26.post2) | patched (4.0.2) |
| --- | --- | --- |
| `vs-celery-probe inject <format>` (exec, raw Redis client) | broker answers `PING` and takes two `LPUSH`es without `AUTH`; worker drains the queue | same |
| control: `add(1300, 37)` in the release's default client format | task protocol 1, pickle body: `succeeded`, result 1337 | task protocol 2, JSON body: `succeeded`, result 1337 |
| injected: task protocol 1, pickle body carrying a reduce call | unpickled: marker holds `vs1337-<task id>-<worker pid>`; its `add(2, 3)` also `succeeded` | `Can't decode message body: ContentDisallowed('Refusing to deserialize untrusted content of type pickle (application/x-python-serialize)',)`; marker absent |

Both probes are `src/vs-celery-probe`, run with the image's Python (standard
library only; no Celery, kombu or redis-py import).

- `inject` plays the attacker and touches nothing but the broker. It opens a
  plain TCP connection to `celery-redis:6379`, speaks the Redis protocol
  itself, checks that `PING` works without credentials, waits until a
  consumer is blocked on the `celery` queue, and `LPUSH`es two hand-built
  messages for `vsapp.add` with fresh task ids. It then waits for the list
  to be empty again, which shows the worker took both. The control is built
  the way each release's own client builds a task message by default, so it
  shows a legitimate producer's message being executed in both states. The
  injected message is the same in both states.
- The injected body is a pickled task dictionary with one extra value that
  pickles as a call (`__reduce__`):
  `pathlib.Path.write_text(PosixPath(marker), "vs%d-%s-%d" % (operator.mul(7, 191), task id, os.getpid()))`.
  No shell and no child process are involved.
- `--expect-vulnerable` / `--expect-patched` run on the worker side. They
  wait for the worker log to report the outcome of both messages, read the
  marker file and delete it.
  - **vulnerable** passes when the control returned 1337, the marker holds
    `vs1337-<injected task id>-<pid>`, and that pid is a `celery ... worker`
    process. `1337` is not in the message, so the content proves the calls
    were evaluated during unpickling; the task id ties the marker to this
    run and the pid shows the worker wrote it, not the probe.
  - **patched** is a positive assertion: the control returned 1337 (the
    worker is alive, consumes the queue and runs tasks), the worker logged
    the `ContentDisallowed` refusal for the pickle content type with this
    run's id in the message headers, and no marker exists. A target whose
    worker never started or never received the message cannot pass.

The injected message only writes one small file under `/tmp` in the target
container, and the probe removes it.

## Detection
`custom-only`. The installed nuclei templates (v3.11.1, 2026-12-25) have no
template for this finding. The ones that mention Celery are the Flower
dashboard checks (`flower-detect`, `unauth-celery-flower`), which need a
Flower web interface this target does not run, and `CVE-2020-11981`, which
pushes a task for Apache Airflow's `execute_command` onto a queue named
`default`; run once against each state it was silent, as expected, since no
worker here consumes that queue.

The Redis templates report the precondition, not the flaw:
`exposed-redis` fired on the vulnerable state and on the patched state (one
run each), because the broker is open in both. A scanner that stops there
cannot tell the two states apart. A check for this finding has to send a
pickle task message and observe a side effect (an out-of-band callback, for
example), or read the worker's banner, where 3.1 prints the pickle
deprecation warning.

## Provenance
vulhub's
[celery3_redis_unauth environment](https://github.com/vulhub/vulhub/tree/master/celery/celery3_redis_unauth)
(MIT, © phith0n) is cited as the reference setup: a Celery 3.1 worker next
to a Redis without a password. This target builds its own images from PyPI
releases and does not use vulhub's image, task module or exploit script.

## Building / running notes
- The build downloads from PyPI, checked against the hashes in the lock.
  anyjson and billiard are installed from source distributions; the slim
  base has no compiler and none is needed on Python 3.
- To regenerate a lock after changing its `requirements.in` (here for the
  vulnerable one, in `src/`):

  ```bash
  docker run --rm -v "$PWD:/w" -w /w python:3.6.15-slim-bullseye sh -c \
    'pip install pip-tools==6.4.0 && pip-compile --allow-unsafe --generate-hashes --no-header --no-annotate -o requirements.txt requirements.in'
  ```

- Refresh the digests with
  `docker buildx imagetools inspect python:3.6.15-slim-bullseye` and
  `docker buildx imagetools inspect redis:7-alpine`.
- The healthcheck is a TCP connect to the relay; the worker is ready a few
  seconds later, and the inject probe waits for it.
- State lives inside the containers, so every start is an empty broker.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
