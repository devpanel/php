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
#   Several heavy requests at once still can; production apps should set both values (README).
# - Apache gets one worker for that request plus one for every 128 MiB of the other half,
#   2 to 12 workers. 128 MiB is a typical busy worker; workers that use less leave room spare.
# - A memory_limit in the custom php.ini (PHP_CUSTOM_INI) wins over PHP_MEMORY_LIMIT, because that
#   file is read last, so the workers are worked out from it when it's there.
# The reserve and the 128 MiB are estimates. To tune them, measure the app's memory, then set
# PHP_MEMORY_LIMIT and APACHE_MAX_WORKERS.

# Print the container's memory limit in MiB, or return 1 when it has none.
# The limit is the smallest one on the process's own cgroup or any cgroup above it. The
# process's cgroup comes from /proc/self/cgroup, so this also works when the container
# shares the host's cgroup namespace (for example docker run --cgroupns=host), where
# /sys/fs/cgroup is the host's root rather than the container's own cgroup.
_fit_memory_limit_mib() {
  local root="${1:-/sys/fs/cgroup}" proc="${2:-/proc/self/cgroup}" mountinfo="${3:-/proc/self/mountinfo}"
  local path dir file max host_kib mount_root
  local min=""
  if [ -e "$root/cgroup.controllers" ]; then
    # cgroup v2: the line "0::<path>"; memory.max holds bytes, or "max" for no limit.
    path="$(awk -F: '$1 == "0" { print $3; exit }' "$proc" 2>/dev/null)"
    dir="$root"
    file=memory.max
  elif [ -d "$root/memory" ]; then
    # cgroup v1: the memory controller's line; a huge number means no limit.
    path="$(awk -F: '$2 ~ /(^|,)memory(,|$)/ { print $3; exit }' "$proc" 2>/dev/null)"
    dir="$root/memory"
    file=memory.limit_in_bytes
  else
    return 1
  fi
  # /proc/self/cgroup gives the path from the top of the hierarchy, but the mount may hold
  # only part of it (its root, the fourth field of /proc/self/mountinfo). Make the path
  # relative to what's mounted.
  mount_root="$(awk -v mp="$dir" '$5 == mp { print $4; exit }' "$mountinfo" 2>/dev/null)"
  if [ -n "$mount_root" ] && [ "$mount_root" != / ]; then
    case "$path" in
      "$mount_root") path=/ ;;
      "$mount_root"/*) path="${path#"$mount_root"}" ;;
    esac
  fi
  # Look at the process's cgroup, then each cgroup above it, then the mounted root. A path
  # that isn't under the mount (as in a private namespace on cgroup v1) is simply skipped.
  path="${path%/}"
  while :; do
    if [ -r "$dir$path/$file" ]; then
      max="$(cat "$dir$path/$file")"
      if [[ "$max" =~ ^[0-9]+$ ]] && { [ -z "$min" ] || (( max < min )); }; then
        min="$max"
      fi
    fi
    [ -z "$path" ] && break
    path="${path%/*}"
  done
  [ -n "$min" ] || return 1
  # A limit at or above the host's memory is no limit.
  host_kib="$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null)"
  if [[ "$host_kib" =~ ^[0-9]+$ ]] && (( min / 1024 >= host_kib )); then
    return 1
  fi
  echo $(( min / 1048576 ))
}

# Print a PHP memory_limit value (bytes, or a number with K, M or G) in MiB, or "unlimited"
# for -1. Return 1 when it can't be read.
_fit_php_mib() {
  local v="$1" n unit
  [ "$v" = -1 ] && { echo unlimited; return 0; }
  [[ "$v" =~ ^([0-9]+)([KkMmGg]?)$ ]] || return 1
  # Base 10, so a value such as 0512M isn't read as octal.
  n=$(( 10#${BASH_REMATCH[1]} )); unit="${BASH_REMATCH[2]}"
  case "$unit" in
    K|k) echo $(( n / 1024 )) ;;
    M|m) echo "$n" ;;
    G|g) echo $(( n * 1024 )) ;;
    *) echo $(( n / 1048576 )) ;;
  esac
}

# Print the memory_limit a php.ini file sets, as PHP reads it, or return 1 when the file can't be
# read, doesn't set one, or sets one that isn't a size. PHP's own INI parser reads the file, so
# ${VARIABLE} references, constants, quotes and comments work as they do when the site runs.
# php -n loads no ini files, so the file being read can't change PHP's own limits.
_fit_ini_memory_limit() {
  local file="$1" v
  [ -n "$file" ] && [ -r "$file" ] || return 1
  command -v php >/dev/null 2>&1 || return 1
  # The $ signs are PHP's.
  # shellcheck disable=SC2016
  v="$(php -n -r '
    $ini = @parse_ini_file($argv[1]);
    if (is_array($ini) && isset($ini["memory_limit"]) && is_scalar($ini["memory_limit"])) {
      echo $ini["memory_limit"];
    }' "$file" 2>/dev/null)"
  [ -n "$v" ] && _fit_php_mib "$v" >/dev/null || return 1
  echo "$v"
}

# _fit_clamp <value> <min> <max>
_fit_clamp() {
  local v="$1"
  (( v < $2 )) && v="$2"
  (( v > $3 )) && v="$3"
  echo "$v"
}

# fit_memory_defaults [cgroup root] [cgroup file of the process] [mountinfo file]
# Exports PHP_MEMORY_LIMIT and APACHE_MAX_WORKERS where they're "auto", and keeps Apache's
# StartServers, MinSpareServers and MaxSpareServers within the number of workers.
fit_memory_defaults() {
  local limit reserve budget php=4096 workers=12 source="no container memory limit"
  [ -n "${PHP_MEMORY_LIMIT:-}" ] || PHP_MEMORY_LIMIT=auto
  [ -n "${APACHE_MAX_WORKERS:-}" ] || APACHE_MAX_WORKERS=auto
  # Numbers below are read in base 10 (10#), so a value such as 08 isn't taken for octal.
  local custom_limit=""
  custom_limit="$(_fit_ini_memory_limit "${PHP_CUSTOM_INI:-}")" || custom_limit=""

  if [ "$PHP_MEMORY_LIMIT" = auto ] || [ "$APACHE_MAX_WORKERS" = auto ]; then
    if limit="$(_fit_memory_limit_mib "${1:-}" "${2:-}" "${3:-}")"; then
      reserve=64
      [ "${CODES_ENABLE:-yes}" = yes ] && reserve=$(( reserve + 384 ))
      budget=$(( limit - reserve ))
      (( budget < 128 )) && budget=128
      # PHP's memory limit: half the budget, or less when the workers are set and need room.
      php="$(_fit_clamp $(( budget / 2 )) 128 4096)"
      if [ "$PHP_MEMORY_LIMIT" = auto ] && [[ "$APACHE_MAX_WORKERS" =~ ^[0-9]+$ ]]; then
        local room=$(( budget - (10#$APACHE_MAX_WORKERS - 1) * 128 ))
        (( room < php )) && php="$(_fit_clamp "$room" 128 4096)"
      fi
      # Workers: one for a request at PHP's memory limit, whether worked out or set, plus one
      # for every 128 MiB left. With no PHP limit (-1), one for every 128 MiB of the budget.
      # The limit that applies is the custom php.ini's, then PHP_MEMORY_LIMIT's.
      local php_mib="$php"
      if [ -n "$custom_limit" ]; then
        php_mib="$(_fit_php_mib "$custom_limit")" || php_mib="$php"
      elif [ "$PHP_MEMORY_LIMIT" != auto ]; then
        php_mib="$(_fit_php_mib "$PHP_MEMORY_LIMIT")" || php_mib="$php"
      fi
      if [ "$php_mib" = unlimited ]; then
        workers="$(_fit_clamp $(( budget / 128 )) 2 12)"
      else
        workers="$(_fit_clamp $(( 1 + (budget - php_mib) / 128 )) 2 12)"
      fi
      source="container memory limit ${limit} MiB"
    fi
    if [ "$PHP_MEMORY_LIMIT" = auto ] && [ -n "$custom_limit" ]; then
      # The custom php.ini sets it; report that value, which is the one PHP uses.
      PHP_MEMORY_LIMIT="$custom_limit"
      echo "fit-memory: PHP memory_limit ${PHP_MEMORY_LIMIT} (from ${PHP_CUSTOM_INI})"
    elif [ "$PHP_MEMORY_LIMIT" = auto ]; then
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
    local w=$(( 10#$APACHE_MAX_WORKERS ))
    [[ "${APACHE_START_SERVERS:-}" =~ ^[0-9]+$ ]] && (( 10#$APACHE_START_SERVERS > w )) && APACHE_START_SERVERS="$w"
    [[ "${APACHE_MAX_SPARE:-}" =~ ^[0-9]+$ ]] && (( 10#$APACHE_MAX_SPARE > w )) && APACHE_MAX_SPARE="$w"
    if [[ "${APACHE_MIN_SPARE:-}" =~ ^[0-9]+$ ]] && (( 10#$APACHE_MIN_SPARE >= w )); then
      APACHE_MIN_SPARE=$(( w > 1 ? w - 1 : 1 ))
    fi
    export APACHE_START_SERVERS APACHE_MIN_SPARE APACHE_MAX_SPARE
  fi
  return 0
}
