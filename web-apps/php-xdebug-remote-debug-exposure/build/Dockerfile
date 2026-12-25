# Official PHP + Apache image with the Xdebug extension built from the pinned
# PECL release. The only variable between the states is xdebug.ini: the
# vulnerable state ships step debugging with client discovery, the patched
# state overlays an xdebug.ini that turns Xdebug off.
FROM php:8.4.29-apache-trixie@sha256:1811802e779f3f1926156ff8d1b299437cc161cd8272c2db0144bb79273fcff9
RUN curl -fsSL -o /tmp/xdebug-3.5.3.tgz https://pecl.php.net/get/xdebug-3.5.3.tgz \
 && echo "f073de91bea046106abf4d6071c963ea71e58571df6ce58948ceca89d121cb2d  /tmp/xdebug-3.5.3.tgz" | sha256sum -c - \
 && pecl install /tmp/xdebug-3.5.3.tgz \
 && rm -rf /tmp/xdebug-3.5.3.tgz /tmp/pear
COPY xdebug.ini /usr/local/etc/php/conf.d/xdebug.ini
COPY index.php /var/www/html/index.php
COPY dbgp_probe.php /opt/vs/dbgp_probe.php
EXPOSE 80
