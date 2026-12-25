# php-src built from one commit of the development branch and served by the
# CLI built-in web server.
#
# ./SOURCE is a sha256sum line naming the GitHub source archive of the commit
# to build: "<sha256>  <40-character commit>.tar.gz". The vulnerable state
# ships the commit that added the code to ext/zlib/zlib.c, the patched state
# overlays the SOURCE of upstream's revert, its direct child. Nothing else
# differs between the two images.
#
# Both stages use the same digest-pinned debian:bullseye-slim. The toolchain
# comes from snapshot.debian.org at a fixed timestamp later than the image;
# apt still verifies the signed Release files. The runtime stage installs no
# package.

FROM debian:bullseye-20240612-slim@sha256:acc5810124f0929ab44fc7913c0ad936b074cbd3eadf094ac120190862ba36c4 AS build
ARG DEBIAN_FRONTEND=noninteractive
RUN printf '%s\n' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20240613T000000Z bullseye main' \
      'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/20240613T000000Z bullseye-security main' \
      > /etc/apt/sources.list \
 && apt-get -o Acquire::Retries=5 update \
 && apt-get install -y --no-install-recommends gcc libc6-dev make autoconf bison re2c pkg-config zlib1g-dev curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY SOURCE ./
RUN set -eux; \
    archive="$(awk '{print $2}' SOURCE)"; \
    commit="${archive%.tar.gz}"; \
    printf '%s' "$commit" | grep -Eq '^[0-9a-f]{40}$'; \
    curl -fsSL --retry 5 --retry-all-errors -o "$archive" "https://github.com/php/php-src/archive/$archive"; \
    sha256sum -c SOURCE; \
    mkdir php-src; \
    tar xzf "$archive" --strip-components=1 -C php-src; \
    rm "$archive"; \
    printf '%s\n' "$commit" > /src/COMMIT
RUN cd php-src \
 && ./buildconf --force \
 && ./configure --prefix=/usr/local --disable-all --disable-cgi --disable-phpdbg --with-zlib \
 && make -j"$(nproc)" \
 && make install-cli

FROM debian:bullseye-20240612-slim@sha256:acc5810124f0929ab44fc7913c0ad936b074cbd3eadf094ac120190862ba36c4
COPY --from=build /usr/local/bin/php /usr/local/bin/php
COPY --from=build /src/COMMIT /usr/local/share/php-src-commit
COPY index.php /var/www/html/index.php
RUN set -eux; \
    chmod 0644 /var/www/html/index.php /usr/local/share/php-src-commit; \
    php -m | grep -qx zlib
USER www-data
EXPOSE 8080
CMD ["php", "-S", "0.0.0.0:8080", "-t", "/var/www/html"]
