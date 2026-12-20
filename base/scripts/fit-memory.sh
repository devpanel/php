#!/bin/bash
# Fit PHP's memory limit and Apache's workers to the container's memory limit.
# Sourced by apache-start.sh; call fit_memory_defaults before the config files are written.
#
# PHP_MEMORY_LIMIT and APACHE_MAX_WORKERS default to "auto" (an empty value counts as "auto").
# A value that's set is kept. With "auto":
# - With no memory limit on the container, PHP gets 4096M and Apache 12 workers, as before.
# - Otherwise, from the container's limit, a reserve is set aside for everything but PHP's
#   requests: 64 MiB for Apache itself, plus 384 MiB when code-server runs (CODES_ENABLE=yes).
#   What's left is the budget, at least 128 MiB.
# - PHP's memory limit is half the budget (128M to 4096M), so one heavy request can't use it all.
# - Apache gets one worker for that request plus one for every 128 MiB of the other half,
#   2 to 12 workers. 128 MiB is a typical busy worker; workers that use less leave room spare.
# The reserve and the 128 MiB are estimates. To tune them, measure the app's memory, then set
# PHP_MEMORY_LIMIT and APACHE_MAX_WORKERS.

# Print the container's memory limit in MiB, or return 1 when it has none.
_fit_memory_limit_mib() {
  local root="${1:-/sys/fs/cgroup}" max host_kib
  if [ -r "$root/memory.max" ]; then
    # cgroup v2: a number of bytes, or "max" for no limit.
    max="$(cat "$root/memory.max")"
  elif [ -r "$root/memory/memory.limit_in_bytes" ]; then
    # cgroup v1: a number of bytes; a huge number means no limit.
    max="$(cat "$root/memory/memory.limit_in_bytes")"
  else
    return 1
  fi
  [[ "$max" =~ ^[0-9]+$ ]] || return 1
  # A limit at or above the host's memory is no limit.
  host_kib="$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null)"
  if [[ "$host_kib" =~ ^[0-9]+$ ]] && (( max / 1024 >= host_kib )); then
    return 1
  fi
  echo $(( max / 1048576 ))
}

# _fit_clamp <value> <min> <max>
_fit_clamp() {
  local v="$1"
  (( v < $2 )) && v="$2"
  (( v > $3 )) && v="$3"
  echo "$v"
}

# fit_memory_defaults [cgroup root]
# Exports PHP_MEMORY_LIMIT and APACHE_MAX_WORKERS where they're "auto", and keeps Apache's
# StartServers, MinSpareServers and MaxSpareServers within the number of workers.
fit_memory_defaults() {
  local limit reserve budget php=4096 workers=12 source="no container memory limit"
  [ -n "${PHP_MEMORY_LIMIT:-}" ] || PHP_MEMORY_LIMIT=auto
  [ -n "${APACHE_MAX_WORKERS:-}" ] || APACHE_MAX_WORKERS=auto

  if [ "$PHP_MEMORY_LIMIT" = auto ] || [ "$APACHE_MAX_WORKERS" = auto ]; then
    if limit="$(_fit_memory_limit_mib "${1:-}")"; then
      reserve=64
      [ "${CODES_ENABLE:-yes}" = yes ] && reserve=$(( reserve + 384 ))
      budget=$(( limit - reserve ))
      (( budget < 128 )) && budget=128
      php="$(_fit_clamp $(( budget / 2 )) 128 4096)"
      workers="$(_fit_clamp $(( 1 + (budget - php) / 128 )) 2 12)"
      source="container memory limit ${limit} MiB"
    fi
    if [ "$PHP_MEMORY_LIMIT" = auto ]; then
      PHP_MEMORY_LIMIT="${php}M"
      echo "fit-memory: PHP memory_limit ${PHP_MEMORY_LIMIT} (${source})"
    fi
    if [ "$APACHE_MAX_WORKERS" = auto ]; then
      APACHE_MAX_WORKERS="$workers"
      echo "fit-memory: Apache MaxRequestWorkers ${APACHE_MAX_WORKERS} (${source})"
    fi
  fi
  export PHP_MEMORY_LIMIT APACHE_MAX_WORKERS

  # Apache's other prefork numbers can't be more than its workers.
  if [[ "$APACHE_MAX_WORKERS" =~ ^[0-9]+$ ]]; then
    local w="$APACHE_MAX_WORKERS"
    [[ "${APACHE_START_SERVERS:-}" =~ ^[0-9]+$ ]] && (( APACHE_START_SERVERS > w )) && APACHE_START_SERVERS="$w"
    [[ "${APACHE_MAX_SPARE:-}" =~ ^[0-9]+$ ]] && (( APACHE_MAX_SPARE > w )) && APACHE_MAX_SPARE="$w"
    if [[ "${APACHE_MIN_SPARE:-}" =~ ^[0-9]+$ ]] && (( APACHE_MIN_SPARE >= w )); then
      APACHE_MIN_SPARE=$(( w > 1 ? w - 1 : 1 ))
    fi
    export APACHE_START_SERVERS APACHE_MIN_SPARE APACHE_MAX_SPARE
  fi
  return 0
}
