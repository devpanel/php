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
# compromised, and now publishes the key at https://packages.redis.io/keys/deb. It's downloaded
# at every build rather than kept in this repository, so a key Redis revokes is never used.
# apt-get update below checks the repository's signature against it.
RUN curl -fsSL https://packages.redis.io/keys/deb -o /tmp/redis-archive-keyring.asc \
    && gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg /tmp/redis-archive-keyring.asc \
    && chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg \
    && rm -f /tmp/redis-archive-keyring.asc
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
