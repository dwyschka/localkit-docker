# PHP 8.5 on FrankenPHP (Caddy with PHP built in: no S6, no php-fpm, no nginx).
# Configured with CADDY_* variables; NGINX_* and the S6 tooling do not apply here.
FROM serversideup/php:8.5-frankenphp-v5.2.2 AS frankenphp-8.5

ENV AUTORUN_ENABLED=true
ENV CADDY_HTTP_PORT=80
ENV CADDY_HTTPS_PORT=443
ENV SSL_MODE=mixed

USER root

RUN install-php-extensions intl gd


FROM serversideup/php:8.5-fpm-nginx-v5.2.2 AS fpm-8.5

ENV AUTORUN_ENABLED=true
ENV NGINX_HTTP_PORT=80
ENV NGINX_HTTPS_PORT=443
ENV SSL_MODE=mixed

USER root

RUN install-php-extensions intl gd


# PHP 8.4 on FPM/Nginx: this is what :latest means, and localkit builds
# FROM ghcr.io/dwyschka/localkit-docker:latest, so it must stay 8.4 on
# serversideup v5 (S6 Overlay 3.2.3.2, s6-rc.d + user-bundles.d layout).
# Deliberately the last stage so a plain `docker build .` yields this image.
FROM serversideup/php:8.4-fpm-nginx-v5.2.2 AS fpm-8.4

ENV AUTORUN_ENABLED=true
ENV NGINX_HTTP_PORT=80
ENV NGINX_HTTPS_PORT=443
ENV SSL_MODE=mixed

USER root

RUN install-php-extensions intl gd
