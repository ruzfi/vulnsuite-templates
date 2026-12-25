# ECShop release archive on the official PHP 5.6 Apache image (multi-arch,
# pinned).
#
# ecshop-release.txt names the ECShop version and the SHA-256 of its release
# archive on the vulhub file mirror. The build context has 3.6.0; the patched
# state overlays the file with 4.0.6. Nothing else differs between the states.
#
# The shop is installed into the MariaDB sidecar by the contract's seed step
# (vs-seed.sh), which posts ECShop's own unattended installer;
# vs-referer-probe.sh is the verify probe. Both are the same in both states.
# No distribution packages are added.

FROM php:5.6-apache@sha256:0a40fd273961b99d8afe69a61a68c73c04bc0caa9de384d3b2dd9e7986eec86d
RUN docker-php-ext-install -j"$(nproc)" mysql mysqli

COPY ecshop-release.txt /opt/vulnsuite/ecshop-release.txt
RUN set -eux; \
    read -r ver sum < /opt/vulnsuite/ecshop-release.txt; \
    url="https://file.vulhub.org/download/ecshop/ecshop-${ver}.tar.gz"; \
    n=0; \
    until curl -fsSL --retry 5 --connect-timeout 30 -m 600 -o /tmp/ecshop.tgz "$url" \
          && echo "${sum}  /tmp/ecshop.tgz" | sha256sum -c -; do \
      n=$((n + 1)); [ "$n" -lt 6 ]; sleep 10; \
    done; \
    mkdir /tmp/ecshop; \
    tar -xzf /tmp/ecshop.tgz -C /tmp/ecshop --no-same-owner; \
    rm -rf /var/www/html /var/www/appserver; \
    mv /tmp/ecshop/ecshop /var/www/html; \
    mv /tmp/ecshop/appserver /var/www/appserver; \
    rm -rf /tmp/ecshop /tmp/ecshop.tgz; \
    grep -q "'VERSION', 'v${ver}'" /var/www/html/includes/cls_ecshop.php; \
    chown -R www-data:www-data /var/www/html /var/www/appserver; \
    printf '%s\n' 'date.timezone = UTC' > /usr/local/etc/php/conf.d/ecshop.ini

COPY vs-seed.sh vs-referer-probe.sh /opt/vulnsuite/
