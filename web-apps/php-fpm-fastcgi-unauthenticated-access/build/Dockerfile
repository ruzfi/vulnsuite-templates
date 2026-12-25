# Official PHP-FPM image with nginx from the Debian 13 package in front of it,
# the usual two-process PHP deployment. FPM keeps the image's own listener
# (9000/tcp on every address). The only variable between the states is
# fpm-pool.conf: the patched state overlays a copy that adds
# listen.allowed_clients.
#
# The base is pinned by digest and apt is frozen to the snapshot.debian.org
# timestamp the base image itself was built from, so the nginx package cannot
# drift; apt still verifies the signed Release files.
FROM php:8.4.29-fpm-trixie@sha256:5361cdab417e1b2b01e23634a5e093b12ad3a8c1fbcac4ee9e0e954fad2ba5d7
ARG DEBIAN_FRONTEND=noninteractive
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20261218T000000Z trixie main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20261218T000000Z trixie-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends nginx-light \
 && rm -rf /var/lib/apt/lists/* /etc/nginx/sites-enabled/default
COPY default.conf /etc/nginx/conf.d/default.conf
COPY index.php /var/www/html/index.php
COPY fcgi_probe.php /opt/vs/fcgi_probe.php
COPY fpm-pool.conf /usr/local/etc/php-fpm.d/zz-vs-pool.conf
EXPOSE 80 9000
CMD ["sh", "-c", "php-fpm -D && exec nginx -g 'daemon off;'"]
