# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# ─── Artifact downloader ───────────────────────────────────────────────────
# Uses the digest-pinned php:${PHP_VERSION}-apache image as base so that downloads are fetched inside
# the same OS environment as the PHP version being built.  The Debian release
# is detected at CI time from the actual PHP image (via VERSION_CODENAME in
# /etc/os-release); each version gets the newest code-server it can support.
#
# This stage is referenced by every {version}/base/Dockerfile through the
# 'common-downloader' named context in docker-bake.hcl.  It is cached in
# the GitHub Container Registry but never pushed to Docker Hub.
ARG PHP_VERSION=8.3

# ─── Pre-downloaded artifacts context ─────────────────────────────────────────
# This stage provides an empty /pre-downloaded directory for standalone builds.
# In Docker Bake CI builds the 'downloads' named context is overridden with a
# runner-local directory pre-populated by actions/cache@v5 (via DOWNLOADS_DIR),
# which causes Docker to use those files instead of downloading from the internet.
# When no named context is provided (local docker build / local testing), this
# stage's empty /pre-downloaded directory causes all downloads to fall through to
# the normal network download path.
FROM alpine:3@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS downloads
RUN mkdir -p /pre-downloaded

# Official PHP images, pinned by digest. One stage per supported PHP version so
# Renovate can keep each digest current; PHP_VERSION selects the stage below.
FROM php:7.4-apache@sha256:c9d7e608f73832673479770d66aacc8100011ec751d1905ff63fae3fe2e0ca6d AS php-image-7.4
FROM php:8.0-apache@sha256:c87b4c94d53b35520467b6d026f38656ab9a6d446fa3a0fbba1bc633125f9ad2 AS php-image-8.0
FROM php:8.1-apache@sha256:72f0c0134922985022d55a39b0390d35dc7a10e961aa6c44fa35b4c3102f4268 AS php-image-8.1
FROM php:8.2-apache@sha256:b90981025fa445ad7784981110e9423656409177f761eb67b13dc98861049d00 AS php-image-8.2
FROM php:8.3-apache@sha256:e520186957084dc0a5baaea83b2ef0c20b16e78c1de31b6fdb21dc1240cce42e AS php-image-8.3
FROM php:8.4-apache@sha256:3550aedd1c7bdfe26283c7b1550ef76509e6c2b1284aef814e6f2e325b7c9688 AS php-image-8.4
FROM php:8.5-apache@sha256:0a785eab8b7eb4836f9c6093771c8ea15ff8ba7269444f3da70a1d33d15fe664 AS php-image-8.5
FROM php:8.6-apache@sha256:0b06b358a7d59cca80e0528aad0e49b43208c3a74754ffcd8a12d7727058511e AS php-image-8.6

# Debian Bullseye reached end of LTS in August 2026. Its main repository is
# archived, while the security suite is pinned to its final available snapshot.
FROM php-image-${PHP_VERSION} AS php-base
RUN if grep -q '^VERSION_CODENAME=bullseye$' /etc/os-release; then \
      sed -i \
        -e 's|deb.debian.org/debian-security|snapshot.debian.org/archive/debian-security/20260903T220410Z|g' \
        -e 's|deb.debian.org|archive.debian.org|g' \
        /etc/apt/sources.list \
      && echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99archive; \
    fi

FROM php-base AS downloader

ARG CODESERVER_VERSION=4.99.4
ARG CODESERVER_DEB_SHA256_AMD64=74c107b33643ed11223263b86431530fbc9c9f7c8202997579a6f0c41b4cb102
ARG CODESERVER_DEB_SHA256_ARM64=ae12d6300736dd742de3f5aef1b80c996c4b164ed385992e5de9d55f1e2077c3

# Download libsodium source (pinned release, identical for every PHP version)
# renovate: datasource=github-tags depName=jedisct1/libsodium extractVersion=^(?<version>\d+\.\d+\.\d+)-RELEASE$
ARG LIBSODIUM_VERSION=1.0.18
RUN mkdir -p /tmp/libsodium \
    && curl -fsSL "https://github.com/jedisct1/libsodium/archive/${LIBSODIUM_VERSION}-RELEASE.tar.gz" \
       | tar xzf - --strip-components=1 -C /tmp/libsodium

# Download code-server deb. The version is resolved by CI and passed via
# CODESERVER_VERSION; standalone builds use the Dockerfile default.
# /pre-downloaded (bind-mounted from the 'downloads' named context) holds files
# pre-seeded by CI via actions/cache@v5 so they are never re-downloaded for the
# same version even when Docker layers change.
RUN --mount=type=cache,id=code-server-debs,target=/var/cache/code-server-debs,sharing=locked \
    --mount=type=bind,from=downloads,source=/pre-downloaded,target=/pre-downloaded,readonly \
  set -e; \
  # code-server is required: fail build if version is empty
  [ -n "$CODESERVER_VERSION" ] || { echo "CODESERVER_VERSION is empty" >&2; exit 1; }; \
  DEB_ARCH="$(dpkg --print-architecture)"; \
  case "$DEB_ARCH" in amd64|arm64) ;; *) echo "Unsupported architecture for code-server: $DEB_ARCH" >&2; exit 1 ;; esac; \
  DEB_URL="https://github.com/coder/code-server/releases/download/v${CODESERVER_VERSION}/code-server_${CODESERVER_VERSION}_${DEB_ARCH}.deb"; \
  DEB_CACHE="/var/cache/code-server-debs/code-server_${CODESERVER_VERSION}_${DEB_ARCH}.deb"; \
  DEB_CACHE_TMP="${DEB_CACHE}.tmp"; \
  if [ ! -f "$DEB_CACHE" ]; then \
    DEB_PRELOADED="/pre-downloaded/code-server_${CODESERVER_VERSION}_${DEB_ARCH}.deb"; \
    if [ -f "$DEB_PRELOADED" ]; then \
      echo "Using pre-seeded code-server ${CODESERVER_VERSION} ${DEB_ARCH} from downloads context" >&2; \
      cp "$DEB_PRELOADED" "$DEB_CACHE"; \
    else \
      echo "Downloading code-server ${CODESERVER_VERSION} ${DEB_ARCH}" >&2; \
      curl -fsSL --retry 5 --retry-all-errors --connect-timeout 10 "$DEB_URL" -o "$DEB_CACHE_TMP" \
        && mv "$DEB_CACHE_TMP" "$DEB_CACHE" \
        || { rm -f "$DEB_CACHE_TMP"; echo "Failed to download code-server ${CODESERVER_VERSION} ${DEB_ARCH}" >&2; exit 1; }; \
    fi; \
  else \
    echo "Using cached code-server ${CODESERVER_VERSION} ${DEB_ARCH}" >&2; \
  fi; \
  cp "$DEB_CACHE" /tmp/code-server.deb; \
  case "$DEB_ARCH" in \
    amd64) DEB_SHA256="$CODESERVER_DEB_SHA256_AMD64"; SHA_ARG="CODESERVER_DEB_SHA256_AMD64" ;; \
    arm64) DEB_SHA256="$CODESERVER_DEB_SHA256_ARM64"; SHA_ARG="CODESERVER_DEB_SHA256_ARM64" ;; \
  esac; \
  [ -n "$DEB_SHA256" ] || { echo "${SHA_ARG} is empty — pass a matching hash when overriding CODESERVER_VERSION" >&2; exit 1; }; \
  if ! echo "$DEB_SHA256  /tmp/code-server.deb" | sha256sum -c -; then \
    ACTUAL_SHA="$(sha256sum /tmp/code-server.deb | awk '{print $1}')"; \
    rm -f "$DEB_CACHE"; \
    echo "SHA256 mismatch for code-server ${CODESERVER_VERSION} ${DEB_ARCH}:" >&2; \
    echo "  expected: ${DEB_SHA256}" >&2; \
    echo "  actual:   ${ACTUAL_SHA}" >&2; \
    echo "If you changed CODESERVER_VERSION, also update ${SHA_ARG} to match." >&2; \
    exit 1; \
  fi

# ─── Common PHP extensions stage ──────────────────────────────────────────────
# Builds the shared intermediate that all per-version Dockerfiles extend.
# Only packages and extensions that are IDENTICAL across all PHP versions are
# here. Version-specific items (avif/pcre packages, gd configure flags, oauth,
# xdebug) live in each {version}/base/Dockerfile.
#
# This stage is referenced as the 'common-php-ext' Bake named context.
# It is cached in GitHub Actions (type=gha) but never pushed to Docker Hub.
FROM php-base AS php-ext-common

#== System Environments
ARG DEBIAN_FRONTEND=noninteractive
ARG DEBIAN_FRONTEND=noninteractive
ENV USER=www
ENV GROUP=www
ENV UID=1000
ENV GID=1000
ENV HOME=/home/${USER}
ENV SHELL=/bin/bash
ENV LANG=en_US.UTF-8

#== Default Environments
ENV APP_ROOT=/var/www/html
ENV WEB_ROOT=$APP_ROOT
ENV PHP_CUSTOM_INI=$APP_ROOT/php.ini
ENV PHP_EXT_DIR=/usr/local/etc/php/conf.d

ENV PHP_MEMORY_LIMIT=4096M
ENV PHP_MAX_EXECUTION_TIME=600
ENV PHP_MAX_INPUT_TIME=600
ENV PHP_MAX_INPUT_VARS=3000
ENV PHP_UPLOAD_MAX_FILESIZE=64M
ENV PHP_POST_MAX_SIZE=64M
ENV PHP_CLEAR_ENV=false

ENV APACHE_START_SERVERS=3
ENV APACHE_MIN_SPARE=2
ENV APACHE_MAX_SPARE=5
ENV APACHE_MAX_WORKERS=12
ENV APACHE_MAX_CONN_PER_CHILD=500

ENV SERVER_NAME=default

ENV CODES_PORT=8080
ENV CODES_WORKING_DIR=$APP_ROOT
ENV CODES_USER_DATA_DIR=$APP_ROOT/.vscode
ENV CODES_ENABLE=yes

# Install runtime packages common to all PHP versions.
# NOTE: libavif-dev (8.1+), libpcre2-dev (8.0+), libpcre3/libpcre3-dev (7.4),
# and the gd build libraries (libjpeg62-turbo-dev, libpng-dev, libwebp-dev,
# libfreetype6-dev) are NOT included here — they are dev-only and are
# installed, used, and removed inside the per-version Dockerfiles where gd is
# built (gd configure flags differ by PHP version). libmagickwand-dev and
# libmagickcore-dev are similarly NOT included here — imagick also varies by
# PHP version and is installed in each per-version Dockerfile.
# Dpkg::Use-Pty "0" is the log-friendly dpkg configuration: it disables the
# PTY-based progress reporting that produces "(Reading database ... N%)" noise,
# while leaving all real dpkg output (package names, errors, warnings) intact.
# The config file is written at the start and removed at the end of the same RUN
# instruction so it never persists into the final image.
# Retry up to 3 times to handle transient apt mirror/network failures (e.g. connection
# resets mid-download). seq generates the sequence so i takes values 1, 2, 3 in turn.
# Within each attempt: apt-get install -f (fix-broken) runs after apt-get upgrade to
# resolve any unmet dependencies left by the upgrade (e.g. mariadb-client-10.5 requiring
# a higher mariadb-client-core version on Debian 11) before the main package install.
# libedit2 is a runtime dependency of code-server (BSD editline/history library);
# pre-installing it here ensures the later `dpkg -i code-server.deb` succeeds on
# the first attempt without needing the `apt-get install -f` fallback path.
RUN echo 'Dpkg::Use-Pty "0";' > /etc/apt/apt.conf.d/01dpkg-no-pty \
    && for i in $(seq 1 3); do \
      apt-get update && apt-get upgrade -y --fix-missing \
        && apt-get install -f -y --no-install-recommends \
        && apt-get install -y --fix-missing --no-install-recommends \
          apt-utils \
          libedit2 \
          sendmail-bin \
          sendmail \
          sudo \
          wget \
          zip unzip \
          git \
          rsync \
          ssh \
          locales \
          default-mysql-client \
        && break; \
      [ "$i" -lt 3 ] && sleep 5; \
    done \
    && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen \
    && locale-gen en_US.UTF-8 \
    && update-locale LANG=en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/apt/apt.conf.d/01dpkg-no-pty

#== Update PEAR for HTTP chunked response support in legacy PHP images
# Official php:8.6-apache (and newer) images drop --with-pear. PHP 8.6 installs
# third-party extensions with PIE in 8.6/base/Dockerfile, so this step does
# nothing when pear is absent. Older images still upgrade PEAR when they ship
# a release older than 1.10.18.
COPY resolve-pear-version.php /tmp/resolve-pear-version.php
ARG PEAR_MIN_VERSION=1.10.18
RUN if command -v pear >/dev/null 2>&1; then \
      installed_pear="$(pear version)" \
      && installed_pear="${installed_pear#PEAR Version: }" \
      && if dpkg --compare-versions "${installed_pear%%[[:space:]]*}" lt "$PEAR_MIN_VERSION"; then \
        PEAR_VERSION="$(php /tmp/resolve-pear-version.php "$PEAR_MIN_VERSION")" \
        && echo "Updating PEAR to ${PEAR_VERSION}" \
        && curl -fsSL --compressed --retry 5 --retry-all-errors --connect-timeout 10 \
          "https://pear.php.net/get/PEAR-${PEAR_VERSION}.tgz" -o /tmp/pear.tgz \
        && pear upgrade --offline --loose /tmp/pear.tgz \
        && mkdir -p "$(pear config-get cache_dir)" \
        && pear clear-cache \
        && rm -f /tmp/pear.tgz; \
      fi; \
    fi \
    && rm -f /tmp/resolve-pear-version.php

# Install development libraries, build all common PHP and PECL extensions,
# build libsodium from source, then remove the dev libraries and their
# automatically-added dependencies that are not needed at runtime.
#
# Strategy (mirrors the official PHP Docker images):
#   1. Record pre-build manually-installed packages (savedAptMark).
#   2. Install dev packages — apt marks these and their auto-deps as needed.
#   3. Build all extensions.
#   4. Mark ALL packages as auto (apt-mark auto '.*').
#   5. Re-mark the pre-build set as manual (restores runtime packages).
#   6. Scan every built .so with ldd; mark their shared-library packages as
#      manual so they are not removed even though they were auto-installed
#      as dependencies of dev packages.
#   7. apt-get purge --auto-remove removes the now-unmarked dev packages
#      and any of their dependencies that are no longer referenced.
#
# NOTE: gd is NOT built here — its configure flags differ by PHP version
# (avif support for 8.1+ vs no avif for 7.4/8.0). Each version's Dockerfile
# runs docker-php-ext-configure gd and docker-php-ext-install gd separately.
# NOTE: imagick is NOT built here — it uses different version pins across PHP
# versions (3.8.1 for 7.4–8.2; no pin for 8.3+). Each version's Dockerfile
# installs imagick, libmagickwand-dev, and libmagickcore-dev separately.
# NOTE: libsodium sources are mounted read-write from the 'common-downloader'
# stage via --mount=type=bind,rw so ./configure and make can write build
# artifacts into the mount without polluting the final image layer.
# NOTE: Images that ship pecl (PHP 8.5 and older) install redis, yaml,
# memcached, and libsodium with pecl. PHP 8.6 has no pecl. Its third-party
# extensions are installed with PIE in 8.6/base/Dockerfile. Sodium is bundled,
# and Packagist has no PIE package for it, so PHP 8.6 rebuilds it with
# docker-php-ext-install against the libsodium built just above.
# renovate: datasource=github-tags depName=phpredis/phpredis
ARG PECL_REDIS_VERSION=6.3.0
# renovate: datasource=github-tags depName=php/pecl-file_formats-yaml
ARG PECL_YAML_VERSION=2.3.0
# renovate: datasource=github-tags depName=php-memcached-dev/php-memcached extractVersion=^v(?<version>\d+\.\d+\.\d+)$
ARG PECL_MEMCACHED_VERSION=3.4.0
# renovate: datasource=github-tags depName=jedisct1/libsodium-php
ARG PECL_LIBSODIUM_VERSION=2.0.23
RUN --mount=type=bind,from=common-downloader,source=/tmp/libsodium,target=/tmp/libsodium,rw \
    echo 'Dpkg::Use-Pty "0";' > /etc/apt/apt.conf.d/01dpkg-no-pty \
    && savedAptMark="$(apt-mark showmanual)" \
    && for i in $(seq 1 3); do \
      apt-get update \
        && apt-get install -y --no-install-recommends \
          libbz2-dev \
          libgmp-dev \
          libicu-dev \
          libtidy-dev \
          libxslt1-dev \
          libyaml-dev \
          libzip-dev \
          libmemcached-dev \
          libssl-dev \
          libpq-dev \
          zlib1g-dev \
        && break \
      || { [ "$i" -lt 3 ] && sleep 5; }; \
    done \
    && docker-php-ext-install -j$(nproc) \
        bcmath bz2 calendar exif gettext gmp intl mysqli \
        pdo_mysql pdo_pgsql shmop soap sockets sysvmsg sysvsem sysvshm \
        tidy xsl zip pcntl \
    && if command -v pecl >/dev/null 2>&1; then \
         for i in $(seq 1 3); do \
           pecl channel-update https://pecl.php.net/channel.xml \
             && break \
           || { [ "$i" -lt 3 ] && sleep 5; }; \
         done \
         && pecl install -o -f "redis-${PECL_REDIS_VERSION}" \
         && pecl install -o -f "yaml-${PECL_YAML_VERSION}" \
         && pecl install -o -f "memcached-${PECL_MEMCACHED_VERSION}"; \
       fi \
    && rm -f /usr/local/etc/php/conf.d/*sodium.ini \
    && rm -f /usr/local/lib/php/extensions/*/*sodium.so \
    && apt-get remove libsodium* -y \
    && ( cd /tmp/libsodium/ && ./configure && make && make check && make install ) \
    && if command -v pecl >/dev/null 2>&1; then \
         pecl install -o -f "libsodium-${PECL_LIBSODIUM_VERSION}"; \
       else \
         docker-php-source extract \
         && docker-php-ext-install -j$(nproc) sodium \
         && docker-php-source delete; \
       fi \
    && docker-php-ext-enable \
        bcmath bz2 calendar exif gettext gmp intl mysqli \
        pdo_mysql pdo_pgsql shmop soap sockets sodium sysvmsg \
        sysvsem sysvshm tidy xsl zip pcntl \
    && if command -v pecl >/dev/null 2>&1; then \
         docker-php-ext-enable redis yaml memcached; \
       fi \
    && if ! php -r 'exit(extension_loaded("Zend OPcache") ? 0 : 1);'; then \
      docker-php-ext-enable opcache; \
    fi \
    && apt-mark auto '.*' > /dev/null \
    && echo "$savedAptMark" | xargs -r apt-mark manual \
    && { find /usr/local/lib/php/extensions -name '*.so' \
            -exec ldd '{}' ';' 2>/dev/null \
            | awk '/=>/ { print $(NF-1) }' \
            | grep '^/' \
            | sort -u \
            | while IFS= read -r lib; do dpkg-query --search "$(realpath "$lib" 2>/dev/null || echo "$lib")" 2>/dev/null; done \
            | cut -d: -f1 \
            | sort -u \
            | xargs -r apt-mark manual; } \
    && apt-get purge -y --auto-remove \
        -o APT::AutoRemove::RecommendsImportant=false \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/apt/apt.conf.d/01dpkg-no-pty

# Create the www user and configure sudo (root ops must happen before USER switch)
RUN groupadd -g ${GID} ${GROUP} \
    && useradd --system --shell /bin/bash --uid ${UID} --gid ${GROUP} \
               --create-home --home-dir /home/${USER} ${USER} \
    && adduser ${USER} www-data \
    && usermod -aG sudo ${USER} \
    && echo "$USER    ALL=(ALL:ALL) NOPASSWD:ALL" >> /etc/sudoers

RUN mkdir -p ${APP_ROOT} && chown -R ${UID}:${GID} ${APP_ROOT}

RUN a2enmod rewrite remoteip headers

# Copy shared assets from the 'common' build context (./base/ directory).
# Per-version Dockerfiles may overlay version-specific files on top.
# devpanel-$TARGETARCH is the CLI for this image, built from
# https://gitlab.com/devpanel-vn/cli (package cmd/devpanel-client).
# The build fails when that native binary is not in the repository.
ARG TARGETARCH
COPY --from=common bin/devpanel-${TARGETARCH} /usr/local/bin/devpanel
RUN chmod +x /usr/local/bin/devpanel && devpanel version
COPY --from=common templates /templates
COPY --from=common scripts   /scripts
COPY --from=common drush     /drush
COPY --from=common config/drush.yml /etc/drush/drush.yml
COPY --from=common config/mariadb-client.cnf /etc/mysql/conf.d/drupalforge.cnf

# Install BEE CLI (identical across all PHP versions), pinned to a commit.
# renovate: datasource=git-refs depName=https://github.com/backdrop-contrib/bee.git currentValue=1.x-1.x
ARG BEE_COMMIT=22a30283dc538885018900e725155dbaa25ea0aa
RUN mkdir /bee && git clone https://github.com/backdrop-contrib/bee.git /bee \
    && git -C /bee checkout --detach "${BEE_COMMIT}" \
    && chmod +x /bee/bee.php \
    && ln -s /bee/bee.php /usr/bin/bee

# Install code-server (pre-downloaded in the 'downloader' stage)
COPY --from=common-downloader /tmp/code-server.deb /tmp/code-server.deb
RUN echo 'Dpkg::Use-Pty "0";' > /etc/apt/apt.conf.d/01dpkg-no-pty \
    && { dpkg -i /tmp/code-server.deb \
         || { apt-get update && apt-get install -y -f --no-install-recommends \
              && rm -rf /var/lib/apt/lists/* && dpkg -i /tmp/code-server.deb; }; } \
    && rm /tmp/code-server.deb \
    && rm -f /etc/apt/apt.conf.d/01dpkg-no-pty

# Install Composer 2.x (default 2.3.10; PHP 8.3+ overrides it via self-update)
# and legacy Composer 1.x for projects that require it. Both are the pinned
# release phars from getcomposer.org.
# 'composer2' bash alias is set after USER switch below.
# renovate: datasource=github-releases depName=composer/composer versioning=semver extractVersion=^(?<version>2\.\d+\.\d+)$
ARG COMPOSER_VERSION=2.3.10
# renovate: datasource=github-releases depName=composer/composer versioning=semver extractVersion=^(?<version>1\.\d+\.\d+)$
ARG COMPOSER1_VERSION=1.10.16
RUN curl -fsSL "https://getcomposer.org/download/${COMPOSER_VERSION}/composer.phar" -o /usr/local/bin/composer \
    && curl -fsSL "https://getcomposer.org/download/${COMPOSER1_VERSION}/composer.phar" -o /usr/local/bin/composer1 \
    && chmod +x /usr/local/bin/composer /usr/local/bin/composer1

# Install WP-CLI (default 2.9.0; PHP 7.4 per-version Dockerfile overrides with 2.4.0)
# renovate: datasource=github-releases depName=wp-cli/wp-cli extractVersion=^v(?<version>.+)$
ARG WP_CLI_VERSION=2.9.0
RUN curl -fsSLO "https://github.com/wp-cli/wp-cli/releases/download/v${WP_CLI_VERSION}/wp-cli-${WP_CLI_VERSION}.phar" \
    && chmod +x "wp-cli-${WP_CLI_VERSION}.phar" \
    && mv "wp-cli-${WP_CLI_VERSION}.phar" /usr/local/bin/wp

ARG DRUSH_VERSION=8
RUN ln -s /drush/drush${DRUSH_VERSION}/vendor/bin/drush /usr/bin/drush \
    && mkdir -p /home/${USER}/.config/code-server \
    && rm -rf ${APP_ROOT} && mkdir -p ${APP_ROOT} \
    && chown -R ${USER}:${GROUP} /drush /bee /home/${USER} ${APP_ROOT}

USER ${USER}
WORKDIR ${APP_ROOT}

RUN touch /home/${USER}/.config/code-server/config.yaml

# Bash alias for Composer 2.  The binary is installed as root above;
# the alias is set here (as the app user) to keep it in ~/.bashrc.
# composer1 is directly accessible as /usr/local/bin/composer1.
RUN composer update --working-dir=/drush/drush8 \
    && echo "alias composer2=/usr/local/bin/composer" >> ~/.bashrc \
    && echo "alias drush8=/drush/drush8/vendor/bin/drush" >> ~/.bashrc
RUN composer update --working-dir=/drush/drush9 \
    && echo "alias drush9=/drush/drush9/vendor/bin/drush" >> ~/.bashrc
RUN composer update --working-dir=/drush/drush10 \
    && echo "alias drush10=/drush/drush10/vendor/bin/drush" >> ~/.bashrc
RUN composer update --working-dir=/drush/drush11 \
    && echo "alias drush11=/drush/drush11/vendor/bin/drush" >> ~/.bashrc

# renovate: datasource=github-tags depName=backdrop-contrib/backdrop-drush-extension
ARG BACKDROP_DRUSH_EXTENSION_VERSION=1.4.1
RUN wget "https://github.com/backdrop-contrib/backdrop-drush-extension/archive/refs/tags/${BACKDROP_DRUSH_EXTENSION_VERSION}.zip" \
    && unzip "${BACKDROP_DRUSH_EXTENSION_VERSION}.zip" -d /drush/drush${DRUSH_VERSION}/vendor/drush/drush/commands/backdrop \
    && /drush/drush${DRUSH_VERSION}/vendor/bin/drush cc drush

# Override the default MPM prefork config (the base image sets MaxRequestWorkers=150, too high for the available RAM).
# Limit the number of Apache processes to prevent the container from being OOMKilled.
# Values come from the APACHE_* environment variables and can be changed in the Deployment without rebuilding.
COPY templates/mpm_prefork.conf /etc/apache2/mods-available/mpm_prefork.conf
RUN apache2ctl configtest

CMD ["sudo", "-E", "/bin/bash", "/scripts/apache-start.sh"]
