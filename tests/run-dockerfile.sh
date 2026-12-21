#!/usr/bin/env bash
# tests/run-dockerfile.sh — Functional (run) tests for Docker images.
#
# Starts each image as a short-lived container and verifies that core
# tools are present and executable.  Does NOT push any images.
#
# Images are expected to have been built by tests/build-dockerfile.sh
# first.  If the required local test tag is not found, the variant is
# skipped with a warning rather than failing — this allows
# `./test.sh run` to be called standalone with pre-pulled images too.
#
# Tested per variant:
#   base    — php --version, composer --version, apache2 -v
#   secure  — inherits base checks; mod_security2 library present
#   advance — inherits secure checks; redis-cli --version
#
# Options:
#   --version <v>           Test a single PHP version (e.g. 8.2).
#   --files <f1> [f2 ...]   Derive versions to test from changed file paths.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG_PREFIX="devpanel-php-test"

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------
TARGET_VERSION=""
EXTRA_FILES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      if [[ $# -lt 2 || "$2" == --* ]]; then
        echo "Error: --version requires an argument (e.g. --version 8.2)." >&2; exit 1
      fi
      TARGET_VERSION="$2"; shift 2 ;;
    --files) shift; while [[ $# -gt 0 && "$1" != --* ]]; do EXTRA_FILES+=("$1"); shift; done ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

# ---------------------------------------------------------------------------
# Determine which PHP versions to test
# ---------------------------------------------------------------------------
declare -A TEST_VERSIONS

if [[ -n "$TARGET_VERSION" ]]; then
  TEST_VERSIONS["$TARGET_VERSION"]=1
else
  DETECT_ARGS=()
  [[ ${#EXTRA_FILES[@]} -gt 0 ]] && DETECT_ARGS=(--files "${EXTRA_FILES[@]}")
  while IFS= read -r ver; do
    TEST_VERSIONS["$ver"]=1
  done < <(bash "$REPO_ROOT/tests/detect-versions.sh" "${DETECT_ARGS[@]+"${DETECT_ARGS[@]}"}")
fi

if [[ ${#TEST_VERSIONS[@]} -eq 0 ]]; then
  echo "No PHP versions to test." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Ensure Docker is available
# ---------------------------------------------------------------------------
if ! command -v docker &>/dev/null; then
  echo "ERROR: 'docker' is required to run functional tests." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Track images that this invocation actually uses, then clean up on exit.
# Only these tags are removed — pre-existing devpanel-php-test:* images
# built by earlier runs or pulled manually are left intact.
# To remove all devpanel-php-test:* images, run tests/cleanup-test-images.sh.
# ---------------------------------------------------------------------------
TESTED_IMAGES=()

cleanup_test_images() {
  if [[ ${#TESTED_IMAGES[@]} -gt 0 ]]; then
    bash "$REPO_ROOT/tests/cleanup-test-images.sh" "${TESTED_IMAGES[@]}"
  fi
}
trap cleanup_test_images EXIT

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
PASS=0
FAIL=0
SKIP=0

ok()   { echo "    ✔ $*"; (( PASS++ )) || true; }
err()  { echo "    ✘ $*" >&2; (( FAIL++ )) || true; }
skip() { echo "    - $* (skipped)"; (( SKIP++ )) || true; }

# run_in <image> <cmd...>  — run a one-shot container and capture output.
run_in() {
  local image="$1"; shift
  docker run --rm --entrypoint "" "$image" "$@" 2>&1
}

# assert_contains <image> <pattern> <description> <cmd...>
# Run cmd in the image; fail if output does not match the pattern.
assert_contains() {
  local image="$1" pattern="$2" desc="$3"; shift 3
  local output
  if output="$(run_in "$image" "$@" 2>&1)"; then
    if echo "$output" | grep -qE "$pattern"; then
      ok "$desc"
    else
      err "$desc — output did not match /$pattern/: $output"
    fi
  else
    err "$desc — command failed: $output"
  fi
}

# assert_empty <image> <description> <cmd...>
# Run cmd in the image; fail if output is non-empty (unexpected content found).
assert_empty() {
  local image="$1" desc="$2"; shift 2
  local output
  if output="$(run_in "$image" "$@" 2>&1)"; then
    if [[ -z "$output" ]]; then
      ok "$desc"
    else
      err "$desc — unexpected output: $output"
    fi
  else
    err "$desc — command failed: $output"
  fi
}

# assert_file_exists <image> <path> <description>
assert_file_exists() {
  local image="$1" path="$2" desc="$3"
  local output
  if output="$(run_in "$image" sh -c "test -e '$path' && echo EXISTS" 2>&1)"; then
    if echo "$output" | grep -q "EXISTS"; then
      ok "$desc"
    else
      err "$desc — $path not found in image"
    fi
  else
    err "$desc — could not check $path: $output"
  fi
}

# assert_fit <image> <expected> <description> <docker run options...>
# Work out PHP's memory limit and Apache's workers the way apache-start.sh does, in a container
# started with the given options; fail unless they're "<memory_limit> <workers>".
assert_fit() {
  local image="$1" expected="$2" desc="$3"; shift 3
  local output
  # shellcheck disable=SC2016
  if output="$(docker run --rm "$@" --entrypoint bash "$image" -c \
    '. /scripts/fit-memory.sh && fit_memory_defaults >/dev/null && echo "$PHP_MEMORY_LIMIT $APACHE_MAX_WORKERS"' 2>&1)"; then
    if [[ "$output" == "$expected" ]]; then
      ok "$desc"
    else
      err "$desc — expected '$expected', got: $output"
    fi
  else
    err "$desc — command failed: $output"
  fi
}

# ---------------------------------------------------------------------------
# Test suites per variant
# ---------------------------------------------------------------------------
test_base() {
  local image="$1" version="$2"

  if docker run --rm --entrypoint php -v "$REPO_ROOT:/pear-tests:ro" \
    "$image" /pear-tests/tests/resolve-pear-version.php; then
    ok "PEAR compatibility selection"
  else
    err "PEAR compatibility selection"
  fi

  # PHP CLI — version string must contain the expected major.minor
  assert_contains "$image" "PHP ${version}\." "PHP ${version} CLI available" \
    php --version

  # PHP can execute code
  assert_contains "$image" "hello-functional-test" "PHP code execution works" \
    php -r "echo 'hello-functional-test';"

  # Composer is installed and executable
  assert_contains "$image" "Composer version" "composer available" \
    composer --version

  # Apache binary present
  assert_contains "$image" "Apache" "apache2 binary present" \
    apache2 -v

  # PHP extensions: common extensions that should always be installed
  assert_contains "$image" "PDO" "PDO extension loaded" \
    php -m

  assert_contains "$image" "pdo_mysql" "pdo_mysql extension loaded" \
    php -m

  assert_contains "$image" "mbstring" "mbstring extension loaded" \
    php -m

  assert_contains "$image" "imagick" "imagick extension loaded" \
    php -m

  for extension in redis yaml memcached igbinary; do
    assert_contains "$image" "^${extension}$" "${extension} extension loaded" \
      php -m
  done

  assert_contains "$image" "^Zend OPcache$" "OPcache extension loaded" \
    php -m

  # PHP 8.6 has no pecl; the image ships PIE for installing extensions at runtime.
  if [[ "$version" == "8.6" ]]; then
    assert_contains "$image" "\(PIE\) [0-9]+\.[0-9]+" "pie --version works as default user" \
      pie --version
    assert_contains "$image" "\(PIE\) [0-9]+\.[0-9]+" "pie --version works as root" \
      sudo pie --version
    assert_contains "$image" "Loaded PIE extensions" "pie show lists installed extensions" \
      pie show
  fi

  # PHP's memory limit and Apache's workers fit the container's memory limit.
  assert_fit "$image" "4096M 12" "no memory limit: memory_limit 4096M, 12 workers"
  assert_fit "$image" "480M 4" "1 GiB, no editor: memory_limit 480M, 4 workers" \
    --memory=1g -e CODES_ENABLE=no
  assert_fit "$image" "288M 3" "1 GiB with the editor: memory_limit 288M, 3 workers" \
    --memory=1g -e CODES_ENABLE=yes
  assert_fit "$image" "256M 6" "values that are set are kept" \
    --memory=1g -e PHP_MEMORY_LIMIT=256M -e APACHE_MAX_WORKERS=6
  assert_fit "$image" "768M 2" "1 GiB, memory_limit set to 768M: 2 workers" \
    --memory=1g -e CODES_ENABLE=no -e PHP_MEMORY_LIMIT=768M
  assert_fit "$image" "480M 4" "1 GiB in the host's cgroup namespace: memory_limit 480M, 4 workers" \
    --memory=1g --cgroupns=host -e CODES_ENABLE=no
  local custom_ini
  custom_ini="$(mktemp)"
  printf 'memory_limit = "768M"\n' > "$custom_ini"
  chmod 644 "$custom_ini"
  assert_fit "$image" "768M 2" "1 GiB, memory_limit 768M in the custom php.ini: 2 workers" \
    --memory=1g -e CODES_ENABLE=no -e PHP_CUSTOM_INI=/tmp/custom.ini -v "$custom_ini:/tmp/custom.ini:ro"
  # shellcheck disable=SC2016
  printf 'memory_limit = "${APP_LIMIT}"\n' > "$custom_ini"
  assert_fit "$image" "768M 2" "1 GiB, memory_limit \${APP_LIMIT} in the custom php.ini, APP_LIMIT=768M: 2 workers" \
    --memory=1g -e CODES_ENABLE=no -e APP_LIMIT=768M -e PHP_CUSTOM_INI=/tmp/custom.ini -v "$custom_ini:/tmp/custom.ini:ro"
  rm -f "$custom_ini"
  assert_fit "$image" "128M 08" "1 GiB, 08 workers: read as 8, not octal" \
    --memory=1g -e CODES_ENABLE=no -e APACHE_MAX_WORKERS=08

  # At start, the fitted values reach PHP and Apache's prefork settings, Apache accepts them and answers requests.
  local started
  # shellcheck disable=SC2016
  if started="$(docker run --rm --memory=1g -e CODES_ENABLE=no --entrypoint bash "$image" -c '
      sudo -E bash /scripts/apache-start.sh >/dev/null 2>&1 &
      sleep 5
      printf "memory_limit=%s MaxRequestWorkers=%s\n" \
        "$(php -r "echo ini_get(\"memory_limit\");")" \
        "$(awk "/MaxRequestWorkers/ { print \$2 }" /etc/apache2/mods-available/mpm_prefork.conf)"
      sudo -E apache2ctl configtest 2>&1 | tail -n 1
      curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost/' 2>&1)"; then
    if [[ "$started" == *"memory_limit=480M MaxRequestWorkers=4"* && "$started" == *"Syntax OK"* \
      && "$started" =~ HTTP\ [1-5][0-9][0-9] ]]; then
      ok "apache-start.sh writes the fitted values"
    else
      err "apache-start.sh writes the fitted values — got: $started"
    fi
  else
    err "apache-start.sh writes the fitted values — command failed: $started"
  fi

  # Verify no PHP extension .so has unresolved shared-library dependencies.
  # A "not found" line from ldd means a runtime library was removed along with
  # the dev packages — the failure mode caused by the usrmerge path mismatch
  # in the dpkg-query scan that runs before apt-get purge --auto-remove.
  # This catches the regression even when the Docker layer cache masks it for
  # the per-extension php -m checks above.
  # shellcheck disable=SC2016
  assert_empty "$image" "no unresolved .so deps in PHP extensions" \
    sh -c 'ext=$(php -r "echo PHP_EXTENSION_DIR;") && find "$ext" -name "*.so" -exec ldd {} + 2>/dev/null | grep "not found" || true'
}

test_secure() {
  local image="$1" version="$2"

  # All base checks apply
  test_base "$image" "$version"

  # mod_security2 library should exist
  assert_file_exists "$image" \
    "/usr/lib/apache2/modules/mod_security2.so" \
    "mod_security2 module installed"
}

test_advance() {
  local image="$1" version="$2"

  # Inherit all secure checks (which in turn inherit base checks)
  test_secure "$image" "$version"

  # Redis CLI should be installed in advance
  assert_contains "$image" "[Rr]edis" "redis-cli available" \
    redis-cli --version
}

# ---------------------------------------------------------------------------
# Run tests per version
# ---------------------------------------------------------------------------
OVERALL_FAIL=0
# macOS ships Bash 3.2, which does not provide mapfile.
SORTED_VERSIONS=()
while IFS= read -r version; do
  SORTED_VERSIONS+=("$version")
done < <(printf '%s\n' "${!TEST_VERSIONS[@]}" | sort -V)

echo "Running functional tests for PHP version(s): ${SORTED_VERSIONS[*]}"
echo

for version in "${SORTED_VERSIONS[@]}"; do
  echo "=== PHP ${version} ==="
  for variant in base secure advance; do
    tag="${TAG_PREFIX}:${version}-${variant}"
    echo "  --- ${variant} ---"

    if ! docker image inspect "$tag" &>/dev/null; then
      skip "${version}/${variant} — image ${tag} not found locally (run build tests first)"
      echo
      continue
    fi

    TESTED_IMAGES+=("$tag")

    case "$variant" in
      base)    test_base    "$tag" "$version" ;;
      secure)  test_secure  "$tag" "$version" ;;
      advance) test_advance "$tag" "$version" ;;
    esac

    if [[ $FAIL -gt 0 ]]; then
      OVERALL_FAIL=1
    fi
    echo
  done
done

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo "========================================"
echo " Functional test results:"
echo "   Passed: ${PASS}"
echo "   Failed: ${FAIL}"
echo "   Skipped: ${SKIP}"
echo "========================================"

if [[ $OVERALL_FAIL -ne 0 ]]; then
  echo "One or more functional tests FAILED." >&2
  exit 1
fi
if [[ $PASS -eq 0 && $SKIP -gt 0 ]]; then
  echo "WARNING: all tests were skipped (no images found). Run build tests first." >&2
  exit 0
fi
echo "All functional tests passed."
