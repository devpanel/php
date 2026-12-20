# devpanel/php

PHP Docker images for [DevPanel](https://devpanel.com) — multi-version,
multi-variant images covering PHP 7.4 through 8.6 with Apache, ModSecurity,
Redis, code-server (VS Code in the browser), Composer, Drush, WP-CLI and more.

---

## Table of Contents

- [Image variants](#image-variants)
- [Quick start (users)](#quick-start-users)
- [Environment variables](#environment-variables)
- [Contributing](#contributing)
- [Testing](#testing)
- [CI / CD](#ci--cd)
- [Agent notes](#agent-notes)
- [Code-server artifact pinning](#code-server-artifact-pinning)

---

## Image variants

Each PHP version ships three layered variants.

| Variant   | Tag suffix  | What it adds |
|-----------|-------------|--------------|
| `base`    | `X.Y-base`  | PHP + Apache + code-server + Composer + Drush + WP-CLI |
| `secure`  | `X.Y-secure`| `base` + ModSecurity / OWASP Core Rule Set |
| `advance` | `X.Y-advance`| `secure` + Redis + Supervisor |

Release candidate tags end with `-rc` (e.g. `8.3-base-rc`).

Each image includes the native `devpanel` CLI built from
[devpanel-vn/cli on GitLab](https://gitlab.com/devpanel-vn/cli)
(`base/bin/devpanel-${TARGETARCH}`). The image build fails when that
binary is not available.

Available PHP versions: **7.4 · 8.0 · 8.1 · 8.2 · 8.3 · 8.4 · 8.5 · 8.6**

---

## Quick start (users)

```bash
# Pull the latest stable PHP 8.6 advance image
docker pull devpanel/php:8.6-advance

# Run with code-server enabled on port 8080
docker run -p 80:80 -p 8080:8080 devpanel/php:8.6-advance
```

Open `http://localhost` for the web application and `http://localhost:8080`
for the browser-based editor.

---

## Environment variables

| Variable | Default | Description |
|---|---|---|
| `APP_ROOT` | `/var/www/html` | Application root directory |
| `WEB_ROOT` | `$APP_ROOT` | Document root for Apache |
| `PHP_MEMORY_LIMIT` | `auto` | PHP `memory_limit`. `auto` fits it to the container's memory limit at start (below) |
| `PHP_MAX_EXECUTION_TIME` | `600` | PHP `max_execution_time` |
| `PHP_MAX_INPUT_TIME` | `600` | PHP `max_input_time` |
| `PHP_MAX_INPUT_VARS` | `3000` | PHP `max_input_vars` |
| `PHP_UPLOAD_MAX_FILESIZE` | `64M` | PHP `upload_max_filesize` |
| `PHP_POST_MAX_SIZE` | `64M` | PHP `post_max_size` |
| `PHP_CLEAR_ENV` | `false` | PHP-FPM `clear_env` |
| `APACHE_MAX_WORKERS` | `auto` | Apache `MaxRequestWorkers`. `auto` fits it to the container's memory limit at start (below). `APACHE_START_SERVERS` (3), `APACHE_MIN_SPARE` (2), `APACHE_MAX_SPARE` (5) and `APACHE_MAX_CONN_PER_CHILD` (500) set the rest of Apache's prefork settings, and are kept within the number of workers |
| `PHP_XDEBUG_MODE` | `off` | Xdebug `xdebug.mode` (for example `debug`). Xdebug is installed in PHP 8.3 and later |
| `SERVER_NAME` | `default` | Apache `ServerName` |
| `GIT_BRANCH` | `master` | Default Git branch |
| `CODES_PORT` | `8080` | code-server listen port |
| `CODES_ENABLE` | `yes` | Set to `no` to disable code-server |
| `CODES_AUTH` | _(unset)_ | Set to `yes` to require a password (code-server reads it from `PASSWORD`) |
| `CODES_WORKING_DIR` | `$APP_ROOT` | Folder the editor opens |
| `CODES_USER_DATA_DIR` | `$APP_ROOT/.vscode` | code-server's settings and extensions |
| `CODES_APP_NAME` | `DevPanel Editor` | Editor name in the browser tab, on the login page and in window titles |
| `CODES_LOGIN_TEXT` | _Copy the editor password from the page where you opened this editor, and paste it here._ | Login page instructions. Needs code-server 4.102.0 or later; older versions keep their default text |
| `CODES_RESTRICTED_MODE` | `no` | Set to `yes` to keep VS Code's Restricted Mode (Workspace Trust) and Cline's question about trusting the editor's folder |
| `CODES_SECONDARY_SIDE_BAR` | `hidden` | Whether the side panel on the right (Chat) starts open: `hidden` or `visible`. Empty leaves VS Code's default. Ignored by code-server versions whose VS Code doesn't have the setting |
| `CODES_TERMINAL_DIR` | _(unset)_ | Folder new terminals start in. Use it with `CODES_WORKING_DIR` to show one folder in the editor while commands such as `composer` and `drush` run from the app root |
| `DP_VSCODE_EXTENSIONS` | _(unset)_ | Comma-separated extensions (optionally `id@version`) installed from Open VSX at start |
| `CODES_CLINE_SETUP` | `yes` | When `DP_AI_VIRTUAL_KEY` is set, sets up Cline to use it, hides Cline's welcome message, and trusts the editor's folder in Cline (see below). `no` leaves Cline alone |
| `CODES_AI_BASE_URL` | `https://ai.drupalforge.org` | LiteLLM server that `DP_AI_VIRTUAL_KEY` belongs to |
| `CODES_AI_MODEL` | `openai/gpt-5.6-luna` | Model Cline uses with that key |
| `CODES_AI_REASONING_EFFORT` | `none` | Reasoning effort Cline asks that model for. Empty leaves the model's default |

`CODES_SECONDARY_SIDE_BAR` and `CODES_TERMINAL_DIR` are added to people's own editor settings
(`$CODES_USER_DATA_DIR/User/settings.json`) only where those settings aren't set yet, so a choice made in the editor
is kept. Other settings in that file are kept as they are.

When the platform gives an app an AI key (`DP_AI_VIRTUAL_KEY`, a LiteLLM key), the editor sets up the Cline
extension to use it: `LITELLM_API_KEY` is set from it, so the key isn't written to a file, and Cline's own settings
(`~/.cline/data/globalState.json`) get the LiteLLM provider, server, model and reasoning effort. They're filled in only when no provider
is set yet, so a provider that people chose is kept. Approvals are left to Cline's own default: it reads and edits files
without asking, and asks before running commands. Checked
with Cline 4.1.28; these are Cline's internal settings, so check them when Cline changes.

Unless `CODES_CLINE_SETUP=no`, the editor also hides the "Welcome to Cline" message, because nobody can tell whether
the person opening the editor has seen it before. When Cline's settings have no record of a version it ran before
(`clineVersion`), the newest installed Cline's version is written there. Cline then keeps it up to date itself, so
"Cline has been updated" and the "what's new" banner in its panel still appear as usual. Checked with Cline 4.1.30.

Cline also asks "Do you trust the files in this folder?" in place of its chat until a folder is on its own list
(`~/.cline/data/settings/trusted-workspaces.json`), separately from VS Code's Workspace Trust. Like Restricted Mode, the
question protects nothing here, because anyone who can open the editor already has a terminal as the app user. Unless
`CODES_CLINE_SETUP=no` or `CODES_RESTRICTED_MODE=yes`, the editor's folder (`CODES_WORKING_DIR`, as given and with links
followed) is added to that list at start; other folders on it are kept. Checked with Cline 4.1.30.

### Memory

With `PHP_MEMORY_LIMIT` and `APACHE_MAX_WORKERS` at `auto`, the start script reads the container's memory limit
and fits both to it, so that one heavy request doesn't get the container killed. It sets aside 64 MiB for Apache,
plus 384 MiB when code-server runs. PHP's memory limit is half of what's left (128M to 4096M). Apache gets one worker
for that request plus one for every 128 MiB of the other half (2 to 12). Without a memory limit, they're 4096M and
12, as before. For example, with a 1 GiB limit and code-server off, PHP's memory limit is 480M and Apache has 4
workers; with a 2 GiB limit and code-server on, 800M and 7.

A value that's set is used as it is, and the other is worked out to fit with it: a memory limit that's set counts as
the one heavy request, and a number of workers that's set leaves room for them. A `memory_limit` in the custom
php.ini (`PHP_CUSTOM_INI`) wins over `PHP_MEMORY_LIMIT`, because PHP reads that file last, so the workers are worked
out from it when it sets one.

`auto` protects against one heavy request at a time, not several. Several heavy requests at once can still use more
memory than the container has, and the container is then restarted. That's a fair trade for development copies, where
a low memory limit would break imports and updates more often than several heavy requests would arrive together.

**Production apps should set their own values.** Measure the app's memory when it's busy, then set both variables so
that they fit the container's memory limit:

- **To survive any mix of requests:** the number of workers times PHP's memory limit, plus 64 MiB (and 384 MiB if
  code-server runs), must fit in the container's memory limit. For example, 2 GiB with code-server off:
  `PHP_MEMORY_LIMIT=256M` and `APACHE_MAX_WORKERS=7`.
- **If that leaves too few workers:** set PHP's memory limit to what the app's heaviest page really needs, and the
  workers so that one request at that limit, plus the others at what a busy worker really uses, fits. That's the
  rule `auto` follows, with measurements in place of its estimates.
- Leave code-server off in production (`CODES_ENABLE=no`), so its memory goes to PHP.

---

## Contributing

### Repository layout

```
<php-version>/
  base/       # Base image sources (per-version overlay)
  secure/     # Secure image sources (per-version overlay)
  advance/    # Advance image sources (per-version overlay)
base/         # Shared base stage sources (common across all versions)
secure/       # Shared secure stage sources
advance/      # Shared advance stage sources
docker-bake.hcl  # Docker Bake build matrix
.github/
  workflows/  # GitHub Actions CI / build workflows
.githooks/    # Git hooks (activated with ./setup-hooks.sh)
tests/
  baselines/           # Stored violation counts for each linter
  detect-versions.sh   # Shared version-detection script (used by tests and CI)
  *.sh                 # Lint, build, and functional test scripts
  compare-baseline.py  # Shared baseline-comparison helper
test.sh           # Run all checks locally
setup-hooks.sh    # Configure Git to use .githooks/ (run once after cloning)
.yamllint.yml     # yamllint configuration
```

### Adding a new PHP version

1. Copy an existing version directory (e.g. `cp -r 8.3 8.4`).
2. Update the `FROM` line and any version-specific package pins.
3. Update `docker-bake.hcl` if any bake variables need adjusting (the matrix
   auto-generates build targets for every `X.Y/` directory; no per-version
   workflow files are needed).
4. Run `./test.sh` to make sure there are no new lint or build violations.
5. If the new Dockerfiles introduce violations that are intentional or
   unavoidable, update the baseline:

   ```bash
   ./test.sh --update-baseline
   git add tests/baselines/
   ```

### Updating a baseline

Run any individual suite with `--update-baseline`:

```bash
bash tests/lint-dockerfile.sh --update-baseline
bash tests/lint-shell.sh      --update-baseline
bash tests/lint-yaml.sh       --update-baseline
```

Or update all baselines at once:

```bash
./test.sh --update-baseline
```

Commit the changed `tests/baselines/*.json` files together with the code
change that justifies the update.

---

## Testing

### Prerequisites

| Tool | Purpose | Install |
|---|---|---|
| `shellcheck` | Shell script linting | `apt install shellcheck` |
| `yamllint` | YAML linting | `pip install yamllint` |
| `docker` **or** `hadolint` | Dockerfile linting | [docker.com](https://docs.docker.com/get-docker/) or [hadolint releases](https://github.com/hadolint/hadolint/releases) |
| `docker` | Docker build tests | [docker.com](https://docs.docker.com/get-docker/) |

### Running all checks

```bash
./test.sh
```

### Running a single suite

```bash
./test.sh yaml        # YAML lint only
./test.sh shell       # Shell lint only
./test.sh dockerfile  # Dockerfile lint only
./test.sh build       # Docker build tests only
./test.sh run         # Docker functional (run) tests only
./test.sh build run --version 8.2  # Build and run tests for a single PHP version
```

### Build tests

`tests/build-dockerfile.sh` builds every Dockerfile in the repository (without
pushing) to verify the images are buildable.  Images are built in dependency
order per PHP version using `docker buildx bake`:

```
base  →  secure (built FROM base)  →  advance (built FROM secure)
```

Locally-created test tags are cleaned up by `run-dockerfile.sh` after
functional tests complete (only the images tested in that invocation are
removed).  To remove all `devpanel-php-test:*` images at once, run:

```bash
bash tests/cleanup-test-images.sh
```

The image build copies the committed native binary
`base/bin/devpanel-${TARGETARCH}`, which `update-devpanel-cli.yml` builds
from [devpanel-vn/cli on GitLab](https://gitlab.com/devpanel-vn/cli). A
platform whose binary is missing is skipped with a warning.

Build tests take several minutes per PHP version because the images download
packages (code-server, composer, etc.).  Run a single version during
development to keep the feedback loop short:

```bash
./test.sh build --version 8.2
```

### Functional (run) tests

`tests/run-dockerfile.sh` starts each built image as a short-lived container
and verifies core tools and extensions are working:

| Variant | Checks |
|---|---|
| `base` | `php --version`, PHP code execution, `composer --version`, `apache2 -v`, `pdo`/`mbstring` extensions |
| `secure` | All base checks + `mod_security2.so` present |
| `advance` | All base checks + `redis-cli --version` |

Run tests require images built by the build suite.  Run both together:

```bash
./test.sh build run --version 8.2
```

> **Tip:** Set `DEVPANEL_BUILD_ON_PUSH=1` before a `git push` to have the
> pre-push hook also run build and functional tests for any changed Dockerfiles.
> By default the hook runs lint only (fast); CI always runs the full suite.

### How baseline tracking works

Lint checks cover **all severities including style warnings**.  Each baseline
file (`tests/baselines/*.json`) records the number of times each lint rule
fires per file.  A check **fails only when the count for any rule/file pair
*increases* above its baseline value** — or when a rule appears in a file
where it was not present before.  Reducing violations (improving the code) is
always accepted silently.

This means:
- Existing known violations do not block your push or the CI build.
- Any *new* violation introduced by your change will block the push and must
  be fixed (or explicitly added to the baseline with a justification commit).

### Installing the Git pre-push hook

```bash
./setup-hooks.sh
```

This sets `core.hooksPath = .githooks` in the local Git config so the hooks
in `.githooks/` are used directly — no copying needed.  The hooks stay in
sync with the repository automatically.

After running `setup-hooks.sh`, `git push` will automatically lint only the
files you changed.  Set `DEVPANEL_BUILD_ON_PUSH=1` to also run Docker build
and functional tests for any changed Dockerfiles.

---

## CI / CD

### Workflow overview

| Workflow | Trigger | Purpose |
|---|---|---|
| `test.yml` | push to `main`/`develop`; pull_request (any branch) | Lint, build & functional checks (required) |
| `docker-build.yml` | push to `main` or `develop`; `workflow_dispatch` | Detect changed versions and build images |
| `cache-devpanel-cli.yml` | merged CLI update PR (`pull_request_target: closed`) | Record the merged upstream revision in the destination branch cache |

`test.yml` runs lint, build, and functional tests in parallel.  Configure branch protection
rules in GitHub to require the `Test` workflow checks to pass before pull
requests to `main` or `develop` can be merged, ensuring no broken Dockerfile
or script reaches the publish workflows.  (`Test` is the check name shown in the
branch protection UI.)  See the
[GitHub docs on required status checks](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches#require-status-checks-before-merging)
for setup instructions.

### Secrets required

| Secret | Description |
|---|---|
| `DOCKERHUB_USERNAME` | Docker Hub username |
| `DOCKERHUB_TOKEN` | Docker Hub access token |

---

## Agent notes

- Source files live under both per-version directories (`7.4/`, `8.0/`, …) and
  shared top-level directories (`base/`, `secure/`, `advance/`).  Changes to
  a shared directory affect all versions; changes under `X.Y/` affect only
  that version.  Version selection for both local tests and CI is handled by
  `tests/detect-versions.sh`.
- Lint baselines are stored as JSON in `tests/baselines/`.  Update them with
  `./test.sh --update-baseline` whenever you make a change that intentionally
  alters lint counts.
- Build tests (`tests/build-dockerfile.sh`) try to build every Dockerfile
  without pushing.  Functional tests (`tests/run-dockerfile.sh`) then start each
  built image and verify PHP, Apache, Composer, and extensions work.
  Run `./test.sh build run --version <v>` to test a single PHP version quickly.
- The build workflow is `docker-build.yml`, which handles both push-triggered
  and manual dispatch builds.  It runs a detect → build (per-platform,
  parallel) → merge pipeline.  ARM64 builds use native `ubuntu-26.04-arm`
  runners; AMD64 builds use `ubuntu-26.04`. Each image copies
  `base/bin/devpanel-${TARGETARCH}` and fails when that file is missing.
  The workflow skips a platform and warns when its native binary is absent.
  QEMU is set up only for a target platform that has no matching runner.
  Native AMD64 and ARM64 builds skip QEMU.
- `update-devpanel-cli.yml` rebuilds one lowest-compatible
  `base/bin/devpanel-$arch` binary per architecture. Its `platforms` input
  selects the list; an empty input uses the `PLATFORMS` repository variable, or
  `linux/amd64,linux/arm64` when that variable is unset. Variants of one
  architecture share one binary, and 32-bit ARM is built with `GOARM=5` so it
  runs on v5, v6, and v7. Each architecture has its own revision cache key, so
  a cached architecture is skipped and the others still build. It builds from
  the latest [GitLab CLI repository](https://gitlab.com/devpanel-vn/cli)
  default branch HEAD. Run it manually on a branch; tags are left unchanged.
  `linux/amd64` builds on `ubuntu-26.04` and `linux/arm64` builds on
  `ubuntu-26.04-arm`. A platform without a matching runner is cross-compiled on
  `ubuntu-26.04` and checked with QEMU. Each build compiles
  `cmd/devpanel-client` for Linux with CGO disabled. This client path is based
  on the existing binary’s metadata and must be confirmed against the GitLab
  source. Every build uses the same resolved commit and the Go version from its
  `go.mod`. The workflow caches each architecture separately after its binary
  reaches that branch, and skips an architecture on its own cache hit. Delete
  that architecture’s cache entry to rebuild its binary for the same commit. A
  new run cancels one already in progress. Set the `GITLAB_TOKEN` repository
  secret to a GitLab access token with `read_repository` access. The workflow
  authenticates Git requests with GitLab’s `oauth2` username. The workflow
  resolves the default-branch HEAD using authenticated Git access, so it does
  not require GitLab API access. The workflow token commits the binaries.
  GitLab credentials are scoped to GitLab Git requests and not stored in global
  Git configuration. The checkout is placed outside this repository, and the
  selected platforms build in parallel. This workflow does not change which
  binary the Dockerfile copies into images. If branch protection rejects the
  direct push, it opens or updates a CLI PR. A later subset for the same
  revision keeps binaries already on that update branch. If the target branch
  already has a newer binary for one of those architectures, the rebase merge
  fails. It finds the PR’s Test run for the generated head SHA, and approves it
  using `GHCR_TOKEN` (a PAT with `repo` scope). With auto-merge enabled, it
  requests rebase auto-merge and exits without waiting for tests to finish. It
  confirms and caches an immediate merge; otherwise it leaves deferred caching
  to `cache-devpanel-cli.yml`, which handles merged PR events after the updater
  exits. With auto-merge disabled, it watches the PR test before merging and
  saves the revision cache only after confirming the tested commit merged into
  the target branch. The updater does not rely on a PR event from the workflow
  token. The cache workflow validates the bot-authored update’s commit metadata
  and branch name without checking out PR code.
- The `advance` variant depends on `secure`, which depends on `base`. The build
  chain is enforced via the bake target dependency graph.

---

## Code-server artifact pinning

`base/Dockerfile` defines `CODESERVER_VERSION` (currently `4.99.4`) as the default version.
SHA256 checksum verification is always applied during the build.
The CI "Verify code-server .deb hashes" job independently downloads both platform packages and confirms they match the hashes stored in the Dockerfile.

For the pinned hash version, keep both hashes in sync:

- `CODESERVER_DEB_SHA256_AMD64`
- `CODESERVER_DEB_SHA256_ARM64`

If you choose to pin another version the same way, compute new hashes with:

```bash
VERSION=4.99.4
for arch in amd64 arm64; do
	TMPDIR=$(mktemp -d)
	curl -fsSL --retry 5 --retry-all-errors --connect-timeout 10 \
		"https://github.com/coder/code-server/releases/download/v${VERSION}/code-server_${VERSION}_${arch}.deb" \
		-o "${TMPDIR}/code-server_${VERSION}_${arch}.deb"
	shasum -a 256 "${TMPDIR}/code-server_${VERSION}_${arch}.deb"
	rm -rf "${TMPDIR}"
done
```

Then update `CODESERVER_VERSION`, `CODESERVER_DEB_SHA256_AMD64`, and `CODESERVER_DEB_SHA256_ARM64` in `base/Dockerfile`.
