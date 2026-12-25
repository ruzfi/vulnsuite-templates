FROM php:7.4.33-cli-alpine3.16@sha256:0d67d81f60f4a400f1b68e3a41e910c98c5e08f49e515f6855561a0f24d37852

RUN apk add --no-cache \
    libzip-dev \
    oniguruma-dev

RUN docker-php-ext-install \
    zip

WORKDIR /var/www/html

RUN set -eux; \
    curl -fsSL --retry 5 -o index.php \
      https://raw.githubusercontent.com/prasathmani/tinyfilemanager/232fc78f2e3d1d36171fe7c766283aa2d1424f0d/tinyfilemanager.php; \
    echo '94677b427bf60e3ee0980b3136273f580b38776e4aae5a6388d9c1528a7e2fe1  index.php' | sha256sum -c -

COPY site/ /var/www/html/
COPY vs-login-probe.sh /opt/vulnsuite/vs-login-probe.sh
RUN chmod 0755 /opt/vulnsuite/vs-login-probe.sh

EXPOSE 80
CMD ["sh", "-c", "php -S 0.0.0.0:80"]
