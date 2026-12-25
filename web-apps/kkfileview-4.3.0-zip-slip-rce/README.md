# kkfileview-4.3.0-zip-slip-rce

> Version-axis target: kkFileView built from the upstream source archive of a
> release tag, with LibreOffice installed the way upstream's base image
> installs it. The two states are two releases of kkFileView; nothing else
> differs.

## Design
kkFileView is a preview server: it is handed the URL of a document, fetches
it, converts it and shows the result. Its start page also carries a small
demo file manager with an upload form (`POST /fileUpload`), which is enabled
unless the operator sets `file.upload.disable`, and which asks for no login.
Uploaded files are served back under `/demo/`, so anything uploaded can be
previewed with `GET /onlinePreview?url=<base64 of the /demo/ URL>`.

For an archive the preview extracts every entry on the server, into a
directory named after the archive below the `file` directory. The vulnerable
release builds each output path by string concatenation of that directory and
the entry name as stored in the archive, creates the parent directories and
opens the file for appending. Three things follow:

1. An entry named with `../` sequences is written outside the extraction
   directory, anywhere the server's user may write. Upstream's image runs the
   server as root.
2. Because the file is opened in append mode, an existing file is not
   replaced: the entry's content is added at its end.
3. Appending is enough for code execution. LibreOffice ships a Python
   runtime, and an office worker imports `program/uno.py` when its Python
   loader starts, which happens during the first conversion the worker
   handles. Python source with a statement appended at the end is still
   valid Python, so the appended statement runs inside the worker.

`src/` builds the image:

- `Dockerfile`, build stage: the Maven image pinned by digest downloads the
  source archive of the tag named in `kkfileview-release`, checks it against
  a SHA-256 and against the commit id recorded in the archive, and runs
  upstream's `mvn package`. `server/LibreOfficePortable`, the Windows
  LibreOffice that only the Windows zip contains, is left out when
  unpacking; nothing in the source is changed. Maven dependencies are the
  ones the release's `pom.xml` names, fetched from Maven Central and from
  the Aspose repository the `pom.xml` points at.
- `Dockerfile`, runtime stage: follows upstream's `docker/kkfileview-jdk`
  image of the vulnerable release: Ubuntu 20.04, the LibreOffice 7.5.3.2
  packages from The Document Foundation's download archive under
  `/opt/libreoffice7.5` (checked against the published SHA-256), and the
  Linux distribution tarball of the build unpacked under `/opt`. Two
  deviations: the distribution's OpenJDK 8 replaces the Oracle JRE upstream
  fetches from its own site, and the proprietary and CJK font packages are
  left out.
- `entrypoint.sh`: starts the server with the arguments of upstream's
  `Dockerfile` (`-Dspring.config.location=.../config/application.properties
  -jar .../bin/kkFileView-<version>.jar`), as root, with the configuration
  file as shipped.
- `vs-kk-probe`: the verify probe.

| state | kkFileView | entry name of an archive |
| --- | --- | --- |
| vulnerable | 4.3.0 | concatenated to the extraction directory as is |
| patched | 4.4.0 | resolved against the extraction directory, normalised, and refused if the result leaves it |

The patched state overlays `kkfileview-release` (`files/patched/`), so the
same Dockerfile builds the other tag. Base images, LibreOffice, Java and the
entrypoint are identical in both states.

What the pair does and does not show, stated plainly:

- The two releases are a year and a half apart and differ in far more than
  the fix (front end components, the office conversion options, the
  download code, new filters). Upstream published no release that carries
  only the fix: the fix commit is listed in `metadata.references` and came
  one day after a pre-release that is still affected. The probe therefore
  runs a control in both states (see below) so that a difference in its
  output can be attributed to the handling of the entry name.
- Upload stays open in both states. Disabling it is the operator-side
  mitigation and not part of the release.
- The fixed release stops at the first refused entry and reports the whole
  archive as unprocessable; entries that precede it have been extracted by
  then.

## Verification
One `exec` probe, `vs-kk-probe` (Python, standard library only), run inside
the container against `127.0.0.1:8012`. It sends no credentials. One line
per step:

| step | vulnerable | patched |
| --- | --- | --- |
| `GET /index` | `status: up, kkFileView 4.3.0` | `status: up, kkFileView 4.4.0` |
| upload a ZIP with three entries | `upload: archive accepted without credentials` | the same |
| request the preview of the ZIP; look for the first entry, a plain file name | `preview: archive listed, control entry extracted` | `preview: archive refused, control entry extracted` |
| second entry, `../` eight times then `tmp/vs-kk-marker-<nonce>.txt` | `traversal: entry written to /tmp, outside the file directory` | `traversal: entry not written` |
| third entry, `../` eight times then `opt/libreoffice7.5/program/uno.py` | `uno.py: probe code appended` | `uno.py: unchanged` |
| upload a small ODT document and request its preview | `convert: document converted by LibreOffice` | the same |
| look for the file the appended code writes | `exec: appended code ran in LibreOffice as 0 root` | `exec: nothing appended, nothing to run` |
| remove what the probe created | `cleanup: uno.py restored, probe files removed` | the same |

The control entry is the first entry of the archive and has an ordinary
name. It is extracted in both states, which shows that the upload, the
preview request and the extraction itself work in the patched state too and
that only the entries with a traversing name are treated differently.

The marker entry proves the write outside the extraction directory: the
probe reads `/tmp/vs-kk-marker-<nonce>.txt` from the container's file system
and compares it with the content it put into the archive. The nonce is new
on every run.

The third entry carries two lines of Python: `import os` and one
`os.system` call that writes the output of `id -u` and `id -un` to
`/tmp/vs-kk-exec-<nonce>.txt`. The probe checks that `uno.py` now ends with
exactly these lines, then has a document converted and reads that file.
Nothing else is executed. This is the public exploitation path with a
harmless command.

An office worker imports `uno.py` once in its lifetime. The server keeps two
workers and recycles one after 200 conversions, so on a target that has
already converted documents with both workers the appended code is not run
until a worker is recycled. The probe looks at the memory map of every
`soffice.bin` process: if at least one has not loaded the Python runtime
yet, it converts up to one document per worker and requires the appended
code to run; if all of them have, it prints
`exec: skipped, every office worker had loaded uno.py before this run`
instead. The contract accepts both lines for the vulnerable state. On a
freshly started target, which is what `stamp` and `run` verify, the code
runs; the skip line appears from the third probe run against the same
container on. The write outside the extraction directory and the change to
`uno.py` are required on every run.

Cleanup runs in every case, also when a step fails: `uno.py` is restored
from a copy taken before the upload and its SHA-256 is compared with the
value from before, the compiled `uno` module cache is deleted, and the
uploaded files, the extracted and converted files and both markers are
removed. A worker that imported the modified `uno.py` keeps the two appended
statements in memory until it is recycled; they are not executed again.

## Detection
`detection: custom-only`. The nuclei templates checkout has no template for
this flaw. nuclei v3.11.1, 2026-12-25, three runs per state with every
template tagged `kkfileview`:

| template | vulnerable | patched |
| --- | --- | --- |
| `nuclei:kkfileview-panel` | 3/3 | 3/3 |
| `nuclei:CVE-2022-43140` | 3/3 | 3/3 |
| `nuclei:CVE-2022-42149` | 2/3 | 3/3 |

None of these looks at the archive preview, and all of them fire in both
states: the panel template matches the start page, the other two report
that the server fetches a URL it is given, which both releases do in their
default configuration (the two fetch a page from an external host, so their
result depends on that host answering). A remote check has to upload an archive and
observe a side effect of the write, for example by appending to a file below
the `file` directory that the server serves back; that leaves data on the
target, so a template for it would be intrusive.

## Building / running notes
The image is `linux/amd64` only: the archive preview depends on the native
7-Zip binding, and the artifact the release bundles
(`sevenzipjbinding-all-platforms` 16.02-2.01) contains no Linux build for
arm64. On an arm64 host kkFileView starts, but every archive preview fails
before extraction. LibreOffice 7.5.3.2 is also published for x86-64 only.
On an arm64 host the target builds and runs under emulation.

Each state downloads a 350 MB source archive and runs a full Maven build,
and the runtime stage downloads a 200 MB LibreOffice archive; a first build
took about twelve minutes under emulation on an arm64 host, and the image is
about 2 GB uncompressed. Startup takes about ten seconds under emulation.

The server logs `Office process died with exit code 81; restarting it` twice
at startup. That is LibreOffice restarting itself after creating its user
profile and is expected. In the patched state every probe run logs one
`Unsafe path detected` stack trace.

The Maven build resolves the dependencies of the release's `pom.xml` at
build time; they are not pinned by hash beyond what Maven verifies.

<!-- No CVE facts, severity, or version boundaries here: see contract.yaml metadata. -->
