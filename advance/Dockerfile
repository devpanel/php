# 'BASE_IMAGE' defaults to 'base-image' which matches the named context
# provided by Docker Bake (contexts.base-image = "target:{v}-secure").
ARG BASE_IMAGE=base-image
FROM ${BASE_IMAGE}

ENV VARNISH_SIZE=100M
ARG DEBIAN_FRONTEND=noninteractive

USER root

# Retry up to 3 times to handle transient apt mirror/network failures (e.g. connection
# resets mid-download). seq generates the sequence so i takes values 1, 2, 3 in turn.
RUN echo 'Dpkg::Use-Pty "0";' > /etc/apt/apt.conf.d/01dpkg-no-pty \
    && for i in $(seq 1 3); do \
      apt-get update \
        && apt-get install -y --no-install-recommends lsb-release curl gpg \
        && break \
      || { [ "$i" -lt 3 ] && sleep 5; }; \
    done \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/apt/apt.conf.d/01dpkg-no-pty
#== Redis APT repository signing key
# Redis revoked its old key (https://packages.redis.io/gpg) on December 16, 2026, after it was
# compromised, and now publishes the key at https://packages.redis.io/keys/deb. The download is
# trusted only if it contains the key with this fingerprint, so a key served from a compromised
# server isn't trusted. When Redis changes its key, the build fails here: check the new
# fingerprint against Redis's announcement (https://github.com/redis/redis-debian#readme) before
# changing it. Only that key is exported, even if the download holds others.
ARG REDIS_KEY_FINGERPRINT=7D18B3118601AE8E7164060C1DAFBC586C45B649
RUN GNUPGHOME="$(mktemp -d)" \
    && export GNUPGHOME \
    && curl -fsSL https://packages.redis.io/keys/deb -o "$GNUPGHOME/redis.asc" \
    && gpg --batch --quiet --import "$GNUPGHOME/redis.asc" \
    && gpg --batch --export "$REDIS_KEY_FINGERPRINT" > /usr/share/keyrings/redis-archive-keyring.gpg \
    && if [ ! -s /usr/share/keyrings/redis-archive-keyring.gpg ]; then \
      echo "Redis's signing key isn't $REDIS_KEY_FINGERPRINT. Check its new fingerprint against Redis's announcement before changing REDIS_KEY_FINGERPRINT." >&2; \
      exit 1; \
    fi \
    && chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg \
    && rm -rf "$GNUPGHOME"
RUN echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/redis.list
# Retry up to 3 times to handle transient apt mirror/network failures (e.g. connection
# resets mid-download). seq generates the sequence so i takes values 1, 2, 3 in turn.
RUN echo 'Dpkg::Use-Pty "0";' > /etc/apt/apt.conf.d/01dpkg-no-pty \
    && for i in $(seq 1 3); do \
      apt-get update \
        && apt-get install -y --no-install-recommends redis supervisor \
        && break \
      || { [ "$i" -lt 3 ] && sleep 5; }; \
    done \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/apt/apt.conf.d/01dpkg-no-pty

COPY scripts/redis-start.sh /scripts/redis-start.sh

COPY supervisor/supervisor.conf /etc/supervisor/conf.d/supervisor.conf


USER $USER
WORKDIR ${APP_ROOT}

CMD ["sudo", "-E", "/usr/bin/supervisord"]
