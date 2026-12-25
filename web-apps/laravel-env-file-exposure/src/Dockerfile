# A stock Laravel 13 application: the laravel/laravel 13.11.0 skeleton as
# `composer create-project` writes it, without the front-end tooling, the test
# suite and the require-dev packages, plus one view for the home page, one route that queries the
# database and a .env file. Served by Apache + mod_php from the official
# php:8.4 image, with the project in /var/www/html the way the image's own
# documentation copies an application in.
#
# ./composer.json and ./composer.lock pin every dependency (the lock records
# the exact version and source commit of each package); `composer install`
# resolves nothing, with the platform pinned to PHP 8.4.26 in composer.json.
# Both FROM lines are digest-pinned and multi-arch. The install is retried a
# few times because a single dist download timing out fails the whole run;
# a retry resumes from Composer's cache and installs the same lock.
# pdo_mysql is compiled from the PHP source shipped inside the base image.
#
# The image is the same in both states. Apache keeps the php image's stock
# configuration (/var/www/ with AllowOverride All and Options -Indexes); the
# only edits are mod_rewrite for Laravel's public/.htaccess and a virtual host
# whose DocumentRoot is read from APACHE_DOCUMENT_ROOT at start (docker/vhost.conf).
# APP_DEBUG comes from the container environment, which Laravel prefers over
# the value in .env. No database runs: 127.0.0.1:3306 refuses the connection,
# so /orders always raises a QueryException.

FROM composer:2.11.2@sha256:50ea4d33fdcde1adb0f045547295faa1548b33872e5f789dae5b02ce2fb5de93 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN set -eux; \
    n=0; \
    until composer install --no-interaction --no-progress --no-scripts --prefer-dist; do \
        n=$((n + 1)); \
        [ "$n" -lt 5 ]; \
        sleep 5; \
    done; \
    composer show laravel/framework | grep -E '^versions'

FROM php:8.4.26-apache@sha256:60111400ff77bdc44fa79b4f072afe49a42abba71e0846ad496be4761dc9c11a
WORKDIR /var/www/html
COPY . /var/www/html
COPY --from=vendor /app/vendor /var/www/html/vendor
RUN set -eux; \
    docker-php-ext-install pdo_mysql; \
    a2enmod rewrite; \
    mv docker/vhost.conf /etc/apache2/sites-available/000-default.conf; \
    rm -rf docker Dockerfile; \
    cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    chmod 0755 artisan; \
    php artisan package:discover; \
    chown -R www-data:www-data storage bootstrap/cache
