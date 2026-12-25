# frp 0.36.2 from the project's GitHub release archive for the build
# architecture, checked against SHA256SUMS. The archive carries frps, frpc and
# the example configuration files; nothing is compiled or patched.
#
# One container runs the server (frps: 7000 for clients, 7500 for the
# dashboard) and one client (frpc) that registers a single tcp proxy with a
# marker name, so the dashboard API has something to disclose. The release's
# own frps.ini is kept as /opt/frp/frps.ini.dist so a verify probe can compare
# it with the file the server runs with; the patched state overlays its own
# frps.ini.

FROM alpine:3.23@sha256:ff7f0c727dd796aa36787bfcd9a64bf35a6ce72a73451b3359fde849b6703d63

COPY SHA256SUMS /tmp/SHA256SUMS
RUN set -eux; \
    case "$(apk --print-arch)" in \
      x86_64) a=amd64 ;; \
      aarch64) a=arm64 ;; \
      *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    f="frp_0.36.2_linux_$a.tar.gz"; \
    cd /tmp; \
    wget -q -O "$f" "https://github.com/fatedier/frp/releases/download/v0.36.2/$f"; \
    grep " $f\$" SHA256SUMS | sha256sum -c -; \
    mkdir -p /opt/frp /etc/frp; \
    tar -xzf "$f" -C /opt/frp --strip-components 1; \
    mv /opt/frp/frps.ini /opt/frp/frps.ini.dist; \
    rm "$f" SHA256SUMS

COPY frps.ini frpc.ini /etc/frp/
COPY vs-start.sh vs-internal.sh vs-wait-proxy.sh vs-dashboard-probe.sh /opt/vs/
RUN chmod 0644 /etc/frp/frps.ini /etc/frp/frpc.ini \
 && chmod 0755 /opt/vs/*.sh

USER nobody
EXPOSE 7000 7500
CMD ["/opt/vs/vs-start.sh"]
