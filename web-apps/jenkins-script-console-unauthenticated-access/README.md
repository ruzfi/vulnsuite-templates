# jenkins-script-console-unauthenticated-access

> Config-axis target: the official Jenkins LTS image in both states, differing
> only by one `init.groovy.d` script: security off ("Anyone can do anything")
> or Jenkins' own user database with "Logged-in users can do anything" and
> anonymous read off.

## Design
Not a version bug. The script console runs Groovy in the controller JVM for
anyone who holds Overall/Administer, and a Jenkins with security turned off
gives that permission to every client. Both states run the multi-arch
`jenkins/jenkins` LTS image pinned by digest, with the setup wizard skipped
(`-Djenkins.install.runSetupWizard=false`) and no plugins installed. The
security configuration is applied at startup by one Groovy init script, which
the image copies from `/usr/share/jenkins/ref/init.groovy.d/` into
`JENKINS_HOME`.

- vulnerable: `files/vulnerable/security.groovy` sets
  `SecurityRealm.NO_AUTHENTICATION` and `AuthorizationStrategy.UNSECURED`,
  which is what unticking security (older releases) or choosing "Anyone can
  do anything" stores. The anonymous user can open `/script`, post to
  `/scriptText` and use every other administrative page.
- patched: `files/patched/security.groovy` sets `HudsonPrivateSecurityRealm`
  with sign-up disabled and one account (`vsadmin`), and
  `FullControlOnceLoggedInAuthorizationStrategy` with anonymous read
  disabled. Anonymous requests to anything but the login page and a few
  unprotected endpoints get 403 with a redirect to `/login`. The password is
  a long random string that is not in any scanner wordlist.

The only other file is `files/common/vs-jenkins-probe`, the verify probe,
overlaid into both states.

What the patched state does and does not cover:

- Every logged-in user is still an administrator and can use the script
  console, which the control below shows. Finer-grained authorization needs
  a plugin (Matrix Authorization, Role Strategy) that this target does not
  install.
- CSRF protection (the crumb issuer) is on in both states, as Jenkins
  ships it. It does not protect the vulnerable state: an anonymous client
  gets a crumb for its own session from `/crumbIssuer/api/json` or from any
  page.
- Jenkins serves plain HTTP here, so the patched credentials travel
  unencrypted. The agent port 50000 is not declared or published.

## Verification
An `http` probe asks for `/scriptText` with no credentials, and an `exec`
probe (`vs-jenkins-probe`, POSIX shell and the image's curl) uses Jenkins on
the container's non-loopback address as a network client would, with one
cookie jar:

| step | vulnerable | patched, no credentials | patched, `vsadmin` (control) |
| --- | --- | --- | --- |
| `GET /whoAmI/api/json` | 200, `anonymous` | 200, `anonymous` | 200, `vsadmin` |
| `GET /whoAmI/` (crumb in the page head) | 200, crumb held | 200, crumb held | 200, crumb held |
| `GET /crumbIssuer/api/json` | 200, the same crumb | 403, needs `Hudson.Read` | 200, the same crumb |
| `GET /script` | 200, the script form | 403, needs `Hudson.Read` | 200, the script form |
| `POST /scriptText` without a crumb | 403, no valid crumb | 403, no valid crumb | 403, no valid crumb |
| `POST /scriptText` with the crumb | 200, `vs-jenkins-1337 by jenkins on <version>` | 403, needs `Hudson.Read` | 200, `vs-jenkins-1337 by jenkins on <version>` |

The Groovy expression is a single `println` of `7 * 191`, the `user.name`
system property and `Jenkins.VERSION`. The output shows that the code ran in
the controller: the arithmetic was evaluated, the user is the one the JVM
runs as, and the version is read from the running instance. It starts no
process, writes no file and makes no network request. The probe keeps its
cookie jar and response files in a temporary directory that it removes on
exit.

`/whoAmI/` is one of the pages Jenkins serves without any permission, and
its HTML carries a crumb bound to the session. The probe takes the crumb
from there so that the anonymous client on patched also sends a valid
crumb. The final 403 on patched is therefore the authorization decision
(`X-You-Are-Authenticated-As: anonymous`, `X-Required-Permission:
hudson.model.Hudson.Read`) and not the CSRF filter, whose own 403 is the
separate step above it.

On patched, two more `http` probes from outside show that a wrong password
is refused with 401 and that the configured credentials get the same 200
from `/scriptText` as the vulnerable state gives to anyone. The control
repeats the whole sequence as `vsadmin`, which shows the patched server is
up and its script console still works, so the refusals come from access
control and not from a broken or filtered service.

## Detection
`scanner`. With the installed nuclei templates (v3.11.1, 2026-12-25), three
runs per state:

| template | vulnerable | patched |
| --- | --- | --- |
| `jenkins-script` (`/script/`, critical) | fires 3/3 | silent 3/3 |
| `unauthenticated-jenkins` (dashboard title, high) | fires 3/3 | silent 3/3 |
| `jenkins-api-panel` (`/api/xml`, info) | fires 3/3 | silent 3/3 |
| `jenkins-detect`, `jenkins-login` (version, info) | fire | fire |
| `jenkins-users-exposure`, `jenkins-asyncpeople` (`/asynchPeople/`) | silent | silent |
| `jenkins-openuser-register`, `jenkins-stack-trace`, `jenkins-default` | silent | silent |

`jenkins-detect` and `jenkins-login` report the product and version, which
both states expose on the login page, so they do not tell the states apart.
The `/asynchPeople/` templates look for a page this Jenkins release no
longer serves. Sign-up is disabled on patched and there is no default
account, so `jenkins-openuser-register` and `jenkins-default` stay silent.

## Building / running notes
The image is about 250 MB compressed per architecture. Jenkins needs about
20 to 40 seconds to start; the healthcheck waits for `/whoAmI/api/json`,
which answers 200 in both states once initialization (including the init
script) has finished. `JENKINS_HOME` is the image's anonymous volume, so
each run starts from an empty home.

To refresh the pinned digest:

```bash
docker buildx imagetools inspect jenkins/jenkins:2.580.3-lts-jdk21 | grep -m1 Digest
```

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
