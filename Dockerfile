# syntax=docker/dockerfile:1

# PHP 8.4: what the live server runs; composer.json allows ^8.3.
ARG PHP_VERSION=8.4
# Keep in step with .nvmrc.
ARG NODE_VERSION=22

############################################
# 1. PHP libraries (cached until composer.lock changes)
############################################
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install \
        --no-dev \
        --no-scripts \
        --no-autoloader \
        --no-interaction \
        --no-progress \
        --prefer-dist

############################################
# 2. Front-end assets (Vite)
############################################
FROM node:${NODE_VERSION}-alpine AS assets
WORKDIR /app

# Node libraries (cached until package-lock.json changes). .npmrc keeps install scripts off.
COPY package.json package-lock.json .npmrc ./
RUN npm ci

# Tailwind scans Laravel's pagination views (resources/css/app.css @source), so they must be here.
COPY --from=vendor /app/vendor/laravel/framework/src/Illuminate/Pagination/resources/views \
                   ./vendor/laravel/framework/src/Illuminate/Pagination/resources/views
COPY vite.config.js ./
COPY resources ./resources
RUN mkdir -p public && npm run build

############################################
# 3. Production image: nginx + PHP-FPM on port 8080, running as www-data
############################################
FROM serversideup/php:${PHP_VERSION}-fpm-nginx AS app

# All PHP extensions the code needs (pdo_mysql, mbstring, dom, xml, fileinfo, iconv, ...)
# are part of this image already, so none are installed here.

ENV PHP_OPCACHE_ENABLE=1 \
    TRUSTED_PROXY=local

USER root
# Never run scripts from the uploads folder (replaces public/uploads/.htaccess, which nginx ignores).
COPY --chmod=644 docker/nginx/uploads.conf /etc/nginx/server-opts.d/uploads.conf

USER www-data
WORKDIR /var/www/html

# Libraries first, so code changes do not reinstall them.
COPY --chown=www-data:www-data --from=vendor /app/vendor ./vendor

# Application code, then the built assets.
COPY --chown=www-data:www-data . .
COPY --chown=www-data:www-data --from=assets /app/public/build ./public/build

# Optimised autoloader and package discovery (needs the code, so after the COPY above).
RUN --mount=type=bind,from=composer:2,source=/usr/bin/composer,target=/usr/bin/composer \
    composer dump-autoload --no-dev --optimize --no-interaction --no-scripts \
    && php artisan package:discover --ansi \
    && mkdir -p storage/app/private storage/app/public public/uploads \
                storage/framework/cache/data storage/framework/sessions \
                storage/framework/views storage/logs bootstrap/cache
