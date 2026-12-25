# A stock Symfony 7.4 (LTS) application: the symfony/skeleton 7.4 project
# as `composer create-project` writes it, plus symfony/web-profiler-bundle
# in require-dev (the way Symfony's own documentation installs it), one
# controller for the home page and one parameter in config/services.yaml.
# Served by Apache + mod_php from the official php:8.4 image.
#
# ./composer.json and ./composer.lock pin every dependency (the lock records
# the exact version and source commit of each package); `composer install`
# resolves nothing, with the platform pinned to PHP 8.4.26 in composer.json.
# Both FROM lines are digest-pinned and multi-arch. The install is retried a
# few times because a single dist download timing out fails the whole run;
# a retry resumes from Composer's cache and installs the same lock.
#
# The image is the same in both states. Dev dependencies are installed, as on
# a host that was deployed with a plain `composer install`; whether the
# profiler exists is decided at run time by APP_ENV, through the skeleton's
# own config/bundles.php (WebProfilerBundle is registered for dev and test
# only) and config/routes/web_profiler.yaml (when@dev). APP_ENV, APP_DEBUG,
# APP_SECRET and DATABASE_URL come from the container environment and are
# handed to PHP with PassEnv (docker/vhost.conf).

FROM composer:2.11.2@sha256:50ea4d33fdcde1adb0f045547295faa1548b33872e5f789dae5b02ce2fb5de93 AS vendor
WORKDIR /app
COPY composer.json composer.lock symfony.lock ./
RUN set -eux; \
    n=0; \
    until composer install --no-interaction --no-progress --no-scripts --prefer-dist; do \
        n=$((n + 1)); \
        [ "$n" -lt 5 ]; \
        sleep 5; \
    done; \
    composer show symfony/framework-bundle | grep -E '^versions'; \
    composer show symfony/web-profiler-bundle | grep -E '^versions'

FROM php:8.4.26-apache@sha256:60111400ff77bdc44fa79b4f072afe49a42abba71e0846ad496be4761dc9c11a
WORKDIR /var/www/app
COPY . /var/www/app
COPY --from=vendor /app/vendor /var/www/app/vendor
RUN set -eux; \
    mv docker/vhost.conf /etc/apache2/sites-available/000-default.conf; \
    rm -rf docker Dockerfile /var/www/html; \
    cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    chmod 0755 bin/console; \
    APP_ENV=prod APP_DEBUG=0 APP_SECRET=build php bin/console cache:warmup; \
    APP_ENV=dev APP_DEBUG=1 APP_SECRET=build php bin/console cache:warmup; \
    chown -R www-data:www-data var
