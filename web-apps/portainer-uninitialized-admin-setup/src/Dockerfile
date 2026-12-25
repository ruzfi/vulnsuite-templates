FROM busybox:1.37.0-musl@sha256:ab3c17bffe320906cb217e1ef8d840a2c188a4a133b53216f6f10acb6360981d AS busybox

FROM portainer/portainer-ce:2.11.1@sha256:3ff080a0cd2a45bd0bde046069973b3fe642c3e4d43c5b429dd7b77f0057c7d7
COPY --from=busybox /bin/busybox /bin/busybox
COPY vs-restart-always /usr/local/bin/vs-restart-always
RUN ["/bin/busybox", "chmod", "0755", "/usr/local/bin/vs-restart-always"]
ENTRYPOINT ["/bin/busybox", "sh", "/usr/local/bin/vs-restart-always"]
