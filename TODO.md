# TODO

Use this file to track work that needs to be done. Lint scripts automatically append baseline-cleanup entries here when all violations for a linter reach zero.

# Task: Trust the editor's folder in Cline

Requested by Darren Oh. Cline 4.1.30 asks "Do you trust the files in this folder?" in place of its chat, separately from VS Code's Workspace Trust, which the images already turn off. Every editor should open with Cline ready to use.

## Steps
- [x] At start, add `CODES_WORKING_DIR` (as given and with links followed) to Cline's `settings/trusted-workspaces.json` in its data folder, keeping other entries; skipped with `CODES_CLINE_SETUP=no` or `CODES_RESTRICTED_MODE=yes`, or when Cline isn't installed.
- [x] Check the file format and path against Cline 4.1.30's source (`sdk/packages/shared/src/storage/workspace-trust.ts`).
- [x] Test the script's PHP on its own: new file, no duplicates, other entries kept, `CODES_RESTRICTED_MODE=yes`, malformed files (not an object, a list that isn't an array, entries that aren't strings).
- [x] Document it in `README.md` and `AGENTS.md`.
- [ ] Build and run an image in CI, and open its editor: Cline shows its chat, not the trust question.

## Definition of Done
- New and restarted editors open with Cline's chat, not its folder-trust question.
- Lint and build/run tests pass in CI.

# Task: Hide Cline's welcome message

Requested by Darren Oh. Nobody can tell whether the person opening an editor has seen "Welcome to Cline" before, so it shouldn't appear. Cline's update message and "what's new" banner stay as they are.

## Steps
- [x] At start, when Cline's `globalState.json` has no `clineVersion`, write the newest installed Cline's version there, keeping other settings; skipped with `CODES_CLINE_SETUP=no`.
- [x] Do it in the same block as the AI key setup, so Cline's settings file is found, read and written once.
- [x] Document it in `README.md` and `AGENTS.md`.
- [x] Check with code-server 4.151.0 and Cline 4.1.30: a fresh install shows no message; an editor whose Cline last ran 4.0.9 still shows "Cline has been updated to v4.1.30".
- [ ] Build and run an image in CI, and open its editor.

## Definition of Done
- New editors start without "Welcome to Cline"; Cline's update message and banner are unchanged.
- Lint and build/run tests pass in CI.

# Task: Turn Xdebug off by default

Requested by Darren Oh.

## Steps
- [x] Add `xdebug.mode = {{PHP_XDEBUG_MODE}}` to `base/templates/php.ini`, with `ENV PHP_XDEBUG_MODE=off` in `base/Dockerfile`.
- [x] Substitute it in `base/scripts/apache-start.sh` every time, falling back to `off` when the variable is empty.
- [x] Document `PHP_XDEBUG_MODE` in `README.md` and `AGENTS.md`.
- [x] Check the substitution with empty, `debug` and `debug,develop` values, and that PHP without Xdebug ignores the setting. Shell syntax checks pass.
- [ ] Build and run an image with Xdebug (8.3–8.6) and confirm `php -r 'echo ini_get("xdebug.mode");'` prints `off` after start, and `debug` with `PHP_XDEBUG_MODE=debug`.

## Definition of Done
- Images with Xdebug start with `xdebug.mode=off`; `PHP_XDEBUG_MODE` turns it on.
- Images without Xdebug (7.4–8.2) start without warnings.
- Lint and build/run tests pass in CI.

# Task: Allow merged CLI cache workflow to start

## Steps
- [x] Confirm the public-repository run fails before job startup because `pull_request_target` is restricted by the Actions policy.
- [x] Replace the restricted trigger with `pull_request: types: [closed]`; the workflow still validates the bot author, same-repository head, and deterministic update branch.
- [x] Run workflow YAML validation and confirm the workflow is accepted.

## Definition of Done
- The merged CLI cache workflow uses an event that public-repository pull requests can start automatically.
- It caches only validated same-repository CLI update PR merges.

# Task: Binary-search code-server versions for older Debian releases

Requested by Darren Oh. The "Detect versions" job took 8 minutes when code-server 4.151.0 came out, because finding the newest release that runs on bullseye (PHP 7.4 and 8.0) tested about 50 releases one at a time. Priorities: first, find the newest compatible release; second, find it quickly; cache only if it helps.

## Steps
- [x] Fetch every page of code-server releases, not only the 100 newest, so an older Debian release can always reach its answer.
- [x] Replace the one-by-one search in `.github/actions/preseed-downloads/action.yml` with a binary search over minor versions (latest patch of each, sorted by version number).
- [x] Consider only the latest patch of each minor: code-server fixes problems only in its newest minor, so an earlier patch is a superseded release.
- [x] Fail the job when a release can't be downloaded, rather than skipping it or substituting another release.
- [x] No new cache: a remembered answer would save about a minute per code-server release, but could hide a newer compatible release if the compatibility check changes.
- [x] Test locally with stand-ins for the API, downloads, `dpkg-deb` and Docker.
- [x] Run YAML lint (matches baseline) and shellcheck on the changed steps (no new warnings).
- [x] Document the search in `AGENTS.md`.
- [x] Confirm in CI that bullseye still gets code-server 4.106.3: Test run 50077455878 (all versions, no preseed cache) selected 4.106.3 after 7 checks; the download step took 65 seconds instead of 455.

## Definition of Done
- The search picks the newest minor version whose latest patch works on each older Debian release, from all of code-server's releases.
- For bullseye it takes about 7 compatibility checks instead of about 50.
- CI passes.

# Task: Name the editor, explain its login and stop Restricted Mode

## Steps
- [x] Pass `--app-name` from `CODES_APP_NAME` (default "DevPanel Editor").
- [x] Replace the login page's "Password was set from $PASSWORD." with `CODES_LOGIN_TEXT`, through `--i18n`, only on code-server 4.102.0 or later (older versions stop on an unknown option).
- [x] Pass `--disable-workspace-trust` unless `CODES_RESTRICTED_MODE=yes`, and `--disable-getting-started-override`.
- [x] Close the right-hand side panel (Chat) by default with `CODES_SECONDARY_SIDE_BAR`, added to people's own settings only where they aren't set, without losing other settings.
- [x] Add `CODES_TERMINAL_DIR`, so an app such as DrupalPod can open the editor on its project folder while terminals start in the app root.
- [x] When `DP_AI_VIRTUAL_KEY` is set, set up Cline to use it through LiteLLM, without overriding a provider people chose; approvals stay at Cline's default (`CODES_CLINE_SETUP`, `CODES_AI_BASE_URL`, `CODES_AI_MODEL`, `CODES_AI_REASONING_EFFORT`).
- [x] Document the variables in `README.md` and `AGENTS.md`.
- [x] Shell lint matches the baseline.
- [x] Run the new start-up code against code-server 4.150.0 and 4.99.4: name and text appear on 4.150.0; 4.99.4 shows the name, keeps its default text and still starts; no Restricted Mode or Coder advertisement on either. On 4.150.0 the Chat panel starts closed and a new terminal starts in `CODES_TERMINAL_DIR`; settings that aren't plain JSON are left alone.
- [x] CI builds and run tests pass.

- [x] Address Copilot's review: defaults go into User settings only where unset (Machine settings override people's choices), nested JSON objects are kept, and Cline's data folder is found as Cline finds it (`CLINE_DATA_DIR`, `CLINE_DIR`).

## Definition of Done
- The login page and browser tab show the editor's name and the instructions set by the platform, on every image whose code-server supports them, and no image fails to start because of the new options.
- The editor opens without Restricted Mode, without Coder's advertisement and with the Chat panel closed.
- With `CODES_TERMINAL_DIR` set, new terminals start in that folder.
- With `DP_AI_VIRTUAL_KEY` set, Cline starts ready to use it.
- Lint matches the baseline and CI passes.

# Task: Add PHP 8.6 image support

## Steps
- [x] Confirm an official `php:8.6-apache` tag exists (PHP 8.6.0 GA, not an RC).
- [x] Compare PHP 8.6 with the 8.5 overlay. No removed PHP extensions and no Debian 11 secure-stage tweak. Official `php:8.6-apache` is ZTS, omits mbstring, and no longer ships PEAR/PECL. gd/avif and Composer self-update stay the same. Released PECL redis 6.3.0, yaml 2.3.0, memcached 3.4.0, igbinary 3.2.16, Xdebug 3.5.3, and Imagick 3.8.1 do not compile on PHP 8.6.
- [x] Add `8.6/base/Dockerfile` from the 8.5 overlay, plus mbstring (libonig-dev). PHP 8.6 does not ship pecl, so third-party extensions are installed with PIE 1.5.5 instead of installing PEAR. Redis, yaml, memcached, and igbinary are pinned to the unreleased commits that compile on PHP 8.6. Xdebug is pinned to 3.6.0alpha1. Imagick is pinned to the same commit and compiled with `-Dzval_dtor=zval_ptr_dtor_nogc` because upstream still calls the removed function. Sodium is bundled and rebuilt with `docker-php-ext-install` against libsodium 1.0.18; Packagist has no PIE package for it. Older images keep pecl.
- [x] Add 8.6 to the `VERSIONS`, `VERSIONS_BASE`, and `VERSIONS_SECURE` defaults. Include 8.4 and 8.5, which already have directories but were missing from those defaults. No `LATEST_PHP_VERSION` variable exists, and no floating `latest` tag is published.
- [x] Update version lists in `AGENTS.md`, `README.md`, and the preseed-downloads example so they include 8.6 and no longer name 8.3 as the latest.
- [x] Run Dockerfile/YAML/shell lint, refresh the hadolint baseline, and parse the bake file. Dockerfile, YAML, and shell lint match the baseline. Bake resolves `devpanel/php:8.6-base`, `8.6-secure`, and `8.6-advance` from `php:8.6-apache`.
- [x] Build the 8.6 images with `./test.sh build --version 8.6` (exit 0), including the rebuild after switching PHP 8.6 from PECL to PIE. `./test.sh run --version 8.6` passed 48 functional checks and failed 0 both times. Cache export to `localhost:0` failed and was non-fatal.

## Definition of Done
- `devpanel/php:8.6-base`, `8.6-secure`, and `8.6-advance` are produced from `php:8.6-apache` (8.6.0 GA) by the existing bake matrix.
- `8.6/base/Dockerfile` carries the 8.5 extension overlay plus mbstring, and installs redis, yaml, memcached, igbinary, Xdebug, and Imagick with PIE. There is no `8.6/secure/Dockerfile`. The shared stage does not install PEAR when `pear` is absent. Older images still use pecl.
- Bake defaults list every version directory, including 8.6 as the highest version. Images stay version-tagged; 8.6 does not become a floating `latest` tag.
- Lint matches the baseline. `./test.sh build --version 8.6` and `./test.sh run --version 8.6` both exited 0.

# Task: Cache immediately merged CLI auto-merge PRs

## Steps
- [x] Inspect updater control flow, existing tests, and repository validation commands.
- [x] Confirm merged-PR cache creation after either synchronous merge path while leaving deferred auto-merge nonblocking.
- [x] Add regression coverage and update workflow documentation/TODO.
- [x] Run focused tests and relevant workflow validation; scan changed files for secrets.
- [x] Run CodeQL and review the final diff.

## Definition of Done
- An auto-merge request that completes synchronously is confirmed against the expected PR head and target branch before caching.
- Deferred auto-merges still exit without waiting and do not cache until a subsequent merge event.
- Focused validation passes and changed files contain no secrets.

# Task: Reopen closed CLI update PRs before force-push

## Steps
- [x] Inspect updater workflow and existing control-flow tests.
- [x] Reopen existing closed PRs before force-pushing the update branch.
- [x] Add regression coverage and validate the workflow changes.
- [x] Scan changed files for secrets; none detected.
- [x] Run CodeQL; no alerts were reported.
- [x] Review the final diff, commit, and push.

## Definition of Done
- A closed, unmerged update PR is reopened before the workflow force-pushes its branch.
- The control-flow regression test and relevant workflow validation pass.

# Task: Rebase auto-merge CLI update pull requests

## Steps
- [x] When repository auto-merge is enabled, dispatch Test and request guarded rebase auto-merge without polling or watching Test.
- [x] Preserve the wait-for-Test and rebase-merge fallback when repository auto-merge is disabled; update regression coverage and docs.
- [x] Validate nonblocking auto-merge and fallback paths, YAML, and embedded Bash.
- [x] Request rebase auto-merge using the workflow token and matching its head SHA.
- [x] Cover successful scheduling and failed Test/merge requests; update workflow documentation.
- [x] Run focused regression tests, YAML lint, and embedded Bash validation.
- [x] Check repository prerequisites: rebase merging and auto-merge are enabled.

## Definition of Done
- Protected-branch updates request rebase auto-merge without bypassing branch requirements.
- Auto-merge-enabled repositories do not wait for Test; disabled repositories wait before attempting a rebase merge.
- The PAT remains limited to Test dispatch; direct pushes and revision-cache behavior are unchanged.
- Repository auto-merge must be enabled for PRs that still have outstanding requirements.

# Task: Dispatch CLI updater tests only for protected branches

## Steps
- [x] Keep Test dispatch and waiting in the protected-branch fallback only.
- [x] Update regression coverage and workflow documentation.
- [x] Run focused updater tests, YAML/shell validation, and embedded Bash syntax/ShellCheck; baseline warnings are unchanged.
- [x] Explain that protected-branch PRs are manually merged by maintainers.
- [x] Scan changed files for secrets; none detected. CodeQL reported no alerts.
- [x] Reply to both review comments.

## Definition of Done
- Direct binary pushes do not manually dispatch or wait for Test.
- A protected-branch fallback still creates/updates its PR, then dispatches Test once and waits for its result.
- Focused validation passes and changed files contain no secrets.

# Task: Fix protected-branch CLI updater failure

## Steps
- [x] Use the workflow token for all pushes and PR operations, limiting GHCR_TOKEN to the protected-path Test dispatch.
- [x] Create or update the PR before dispatching Test once and waiting for its head SHA's run.
- [x] Validate revised authentication, new/existing/reopened PR paths, direct pushes, and Test failures; update documentation.
- [x] Diagnose the failing push from Actions logs: the required `Test` check remains expected after dispatching it on a temporary branch.
- [x] Replace the protected-branch retry push with a pull request from the tested temporary branch.
- [x] Save the revision cache only after the target branch is updated; update workflow documentation.
- [x] Validate YAML and shell changes, including Bash syntax for the embedded updater script.
- [x] Scan changed files for secrets; none were detected.
- [x] Run CodeQL; no alerts were reported.

## Definition of Done
- Unprotected branches still receive direct binary updates.
- Protected branches receive a PR rather than a failing direct-push retry.
- Protected-branch updates dispatch Test once, after the PR exists, with the PAT used only for that dispatch.
- The revision cache is not saved until the target branch contains the updated binaries.
- Focused validation passes and changed files contain no secrets.

# Task: Restore branch-aware CLI updates

## Steps
- [x] Restore the dispatch-selected branch for checkout, destination pushes, and revision-cache keys.
- [x] Use a temporary branch and pre-push Test wait only when the direct target push is rejected.
- [x] Update documentation and validate direct/protected success and failure paths; YAML/shell checks pass with only existing baseline warnings.
- [x] Scan changed files for secrets; none found.
- [x] Run CodeQL; no alerts were reported.
- [x] Reply to the review comment.

## Definition of Done
- Unprotected branches receive a direct push without a temporary branch.
- Protected branches are updated only after Test passes on a temporary branch.
- Revision caching remains scoped to the selected branch and follows successful target push.

# Task: Push tested CLI binaries directly to target branch

## Steps
- [x] Test the generated binary commit on a temporary branch, then push the exact tested commit to `main`.
- [x] Remove PR creation and update updater documentation.
- [x] Run focused validation (YAML lint, Bash syntax/ShellCheck, and mocked pass/fail pushes), scan for secrets, and review the diff.
- [x] Run CodeQL; no alerts were reported.

## Definition of Done
- The updater pushes to `main` only after the exact commit passes `Test`.
- The target push is non-force and the cache is saved only after it succeeds.
- Focused validation passes and changed files contain no secrets.

# Task: Wait for CLI updater Test result

## Steps
- [x] Find the newly dispatched Test run for the generated update commit.
- [x] Wait for the run to finish and stop before the revision cache is saved unless Test passes.
- [x] Update workflow documentation and run focused YAML/shell validation plus mocked success/failure paths.
- [ ] Scan changed files for secrets, run CodeQL, and review the final diff.

## Definition of Done
- The updater waits for Test on the generated branch commit and fails unless that run succeeds.
- The revision cache is saved only after Test succeeds.
- Focused validation passes and changed files contain no secrets.

# Task: Fix protected-branch CLI updater failure

## Steps
- [x] Push rebuilt binaries directly to the target branch when permitted; use a temporary branch and create or update a pull request only when branch protection prevents a direct push.
- [x] Dispatch the required `Test` workflow for the update branch before saving the built-revision cache.
- [x] Run focused workflow validation: YAML lint, shell syntax/ShellCheck, and a mocked PR-dispatch fixture.
- [x] Scan changed files for secrets and review the final diff.
- [ ] Run CodeQL and address any actionable findings.

## Definition of Done
- Unprotected target branches receive direct pushes.
- When branch protection prevents a direct push, the generated-binary pull request receives the required `Test` status check.
- Focused validation passes and changed files contain no secrets.

# Task: Restore DevPanel CLI and enable QEMU on ARM runners

## Steps
- [x] Restore unconditional CLI installation and remove architecture-specific omission tests.
- [x] Enable QEMU on ARM runners and document the runtime emulation requirement.
- [x] Restore the Dockerfile lint baseline; YAML/Dockerfile/shell lint, shell syntax and ARM64 Bake parsing pass.
- [x] Scan changed files for secrets (none); independent review found no significant issues. Automated review unavailable; CodeQL has no analyzable changes.
- [x] Record validation limitation: native ARM runner execution cannot be verified in this AMD64-only sandbox.

## Definition of Done
- All image builds install and verify the bundled CLI.
- ARM runners register QEMU before Buildx; native AMD64 builds still skip it.
- Focused checks pass; unavailable full-build verification is explicitly reported.

# Task: Use native ARM runners for ARM64 builds

## Steps
- [x] Inspect platform routing and composite build setup.
- [x] Route ARM64 builds to ARM runners and skip QEMU for native builds.
- [x] Document native runner selection and the cross-platform fallback.
- [x] Run focused workflow checks, secret scanning, and code/security review.

## Definition of Done
- ARM64 build matrix jobs use `ubuntu-24.04-arm`; AMD64 jobs retain `ubuntu-latest`.
- Native ARM64 and AMD64 builds skip QEMU; cross-platform builds retain it.
- Focused validation passes and changed files contain no secrets.

# Task: Run builds after an all-versions dispatch

## Steps
- [x] Update the `build` and `merge` job conditions in `.github/workflows/docker-build.yml`.
- [x] Run relevant workflow validation and review the final diff.

## Definition of Done
- The downstream jobs can run when `prepare` is intentionally skipped, but only if `detect` succeeded, versions were detected, and the run was not cancelled.
- Existing validation passes and the changed files contain no secrets.

- [ ] Remove shellcheck baseline comparison: delete tests/baselines/shellcheck-baseline.json and the baseline comparison logic from tests/lint-shell.sh, and update the script to fail when shellcheck reports any violations (fail when the generated JSON is non-empty). After that, any new shellcheck violation will be an immediate CI failure.

# Task: Fix Bullseye security package source

## Steps
- [x] Keep the Bullseye main repository on Debian's archive and accept expired metadata.
- [x] Pin the Bullseye security suite to the final available Debian security snapshot.
- [x] Update PHP 7.4 and 8.0 PostgreSQL sources to the PGDG archive.
- [x] Run focused Dockerfile lint/configuration validation and review the final diff.
- [x] Scan changed files for secrets.
- [x] Run parallel code validation.

## Definition of Done
- Bullseye builds use the Debian archive and pinned security snapshot, and PHP 7.4/8.0 use the archived PGDG repository.
- Focused validation passes and changed files contain no secrets.

# Task: Fix failing Test workflow

## Steps
- [x] Identify matrix failures from GitHub Actions logs.
- [x] Use `--force` in the Copilot Chat functional test to handle a newer preinstalled extension.
- [x] Keep PHP 8.1 extension installation failures from being hidden by the optional dependency-marking fallback.
- [x] Point Bullseye PostgreSQL client installs at the PGDG archive.
- [x] Refresh PECL channel metadata before extension installs.
- [x] Scope the best-effort apt-mark fallback in all PHP version Dockerfiles.
- [x] Run Dockerfile/shell lint, shell syntax, Bake checks, and secret scanning; attempt a PHP 8.1 image build (sandbox DNS prevented GitHub download).
- [x] Run parallel code/security validation; no review findings, and CodeQL had no analyzable code.
- [x] Review Test run 39724432825; Redis 5.3.7 failed on PHP 8.4/8.5, and shared PECL channel refreshes returned malformed XML on multiple versions.
- [x] Upgrade the shared Redis extension to a PHP 8.4-compatible release, retry the shared PECL refresh, and remove redundant per-version refreshes.
- [ ] Validate the follow-up Test run and complete focused checks, secret scanning, and parallel validation.

## Definition of Done
- The CI failures from Test run 39719313157 have targeted fixes.
- The affected image builds and functional tests pass in CI; modified files contain no secrets.

# Task: Address build and Copilot Chat feedback

## Steps
- [x] Inspect the latest CI failures and the ten PR commits.
- [x] Use HTTPS for PECL channel metadata and remove unnecessary extension pins.
- [x] Remove separate Copilot Chat downloads, installation, and verification.
- [x] Run focused lint/build checks and refresh affected baselines; PHP 7.4 Bake build is blocked by sandbox DNS resolution of Debian repositories.
- [x] Scan changed files for secrets; none detected.
- [x] Complete code/security review: independent review found no significant issues and CodeQL reported zero alerts. Test run 39771022231 requires approval before end-to-end builds can be verified.

## Definition of Done
- Builds no longer download or install a separate Copilot Chat extension.
- PECL uses HTTPS channel metadata and unpinned shared extensions.
- Focused checks pass; any unavailable build verification is explicitly reported.

# Task: Fix remaining PEAR and OPcache build failures

## Steps
- [x] Inspect Test run 39771238006 and the twelve PR commits.
- [x] Upgrade PEAR with curl-downloaded local metadata-independent installation.
- [x] Enable OPcache only when it is not already loaded, including built-in PHP 8.5.
- [x] Run Dockerfile/shell lint, shell syntax and Bake parsing; verify the OPcache guard on official PHP 7.4 and 8.5 images. Full PHP 7.4 Bake build is blocked by sandbox Debian DNS resolution.
- [x] Scan for secrets; no secrets detected. Independent review found no significant issues; automated review was unavailable and CodeQL had no analyzable code. Fresh PHP 7.4/8.5 cache initialization checks pass; CI requires approval.

## Definition of Done
- Legacy images use a PEAR release with HTTP chunked response decoding.
- OPcache remains loaded on every PHP version without enabling a nonexistent PHP 8.5 shared module.
- Focused checks pass; any remaining build or CI blockers are explicitly reported.

# Task: Install the platform-matching DevPanel CLI

## Steps
- [x] Copy `base/bin/devpanel-${TARGETARCH}` in the shared image build.
- [x] Download the matching release asset from `devpanel/dp-cli` before publish builds.
- [x] Register QEMU only when the runner architecture differs from the target platform.
- [x] Document the architecture-specific CLI and the native-build QEMU skip.
- [x] Run YAML, shell, and Dockerfile lint; self-test asset selection and the amd64 fallback.

## Definition of Done
- ARM64 image builds install an arm64 `devpanel` binary from `devpanel/dp-cli`.
- Native AMD64 and ARM64 builds do not register QEMU. Cross-architecture builds still do.
- YAML, shell, and Dockerfile lint baselines match, and the changed files contain no secrets.

# Task: Use GHCR_TOKEN for the latest DevPanel CLI

## Steps
- [x] Download the latest `devpanel/dp-cli` release with `GHCR_TOKEN` when that secret is set.
- [x] Remove the release-version input.
- [x] Verify the committed fallback CLIs with `devpanel cli:version`.
- [x] Keep the committed `base/bin/devpanel-amd64` and `devpanel-arm64` binaries when `GHCR_TOKEN` is unset.

## Definition of Done
- Builds with `GHCR_TOKEN` install the latest platform-matching CLI from `devpanel/dp-cli`.
- Builds without that token use the committed fallback binary and `devpanel cli:version` succeeds.
- There is no input for pinning a CLI release.

# Task: Build the DevPanel CLI from devpanel/cli

## Steps
- [x] Confirm the original `base/bin/devpanel` binary is `github.com/devpanel/cli/cmd/devpanel-client`.
- [x] Restore that amd64 binary and stop downloading `devpanel/dp-cli` during image builds.
- [x] Verify the restored amd64 binary with `devpanel version`.

## Definition of Done
- Image builds copy `base/bin/devpanel-$TARGETARCH` and run `devpanel version`.
- The committed amd64 binary is the original `github.com/devpanel/cli` executable.

# Task: Rebuild the DevPanel CLI from GitLab

## Steps
- [x] Add a manual workflow based on `main`. The workflow token commits the binaries.
- [x] Resolve and cache the upstream default branch HEAD through authenticated Git access, and skip revisions already built for the destination branch.
- [x] Build linux/amd64 and linux/arm64 in parallel on native runners, then commit both binaries.
- [x] Configure GitLab source-fetch authentication with a `read_repository` token and GitLab's `oauth2` username.
- [ ] Confirm `cmd/devpanel-client`, Go setup, build dependencies and smoke checks against the actual GitLab source.
- [ ] Run the workflow with GitLab credentials and verify both binaries and revision caching.

## Definition of Done
- A cache miss resolves the latest default-branch commit through authenticated Git access, builds both binaries on `ubuntu-26.04` and `ubuntu-26.04-arm`, and commits `base/bin/devpanel-amd64` and `base/bin/devpanel-arm64`.
- GitLab access uses `GITLAB_TOKEN` with `read_repository` access; the built revision is cached after the binaries are committed.

# Task: Fix GitLab CLI HTTPS authentication

## Steps
- [x] Diagnose the cached-revision job's GitLab authentication failure from its Actions logs.
- [x] Use GitLab's documented `oauth2` username with the access token in every Git request.
- [x] Update workflow documentation and run focused validation and secret scanning.

## Definition of Done
- Plan, source fetch, and private-module requests use the same documented GitLab access-token authentication.
- Documentation no longer requires `GITLAB_USER`.
- Focused validation passes and changed files contain no secrets.

# Task: Fix cached DevPanel CLI revision lookup

## Steps
- [x] Resolve the upstream default-branch HEAD through authenticated Git access instead of the GitLab commits API.
- [x] Update the workflow documentation to describe the revised GitLab credential requirements.
- [x] Run focused workflow/shell validation, scan changed files for secrets, and review the final diff.

## Definition of Done
- The plan job gets the upstream default-branch HEAD using the same authenticated Git access required by the build.
- Documentation no longer requires `read_api` for the updater.
- Focused validation passes and changed files contain no secrets.

# Task: Require a native DevPanel CLI binary

## Steps
- [x] Copy `devpanel-${TARGETARCH}` and fail the image build when it is missing.
- [x] Register QEMU only for a target platform with no matching runner.
- [x] Skip an image-build platform and warn when its native binary is absent.
- [x] Build the updater matrix from `PLATFORMS`, using QEMU when that platform has no native runner.
- [x] Add a `platforms` input that overrides `PLATFORMS`.
- [x] Give each architecture's binary its own revision cache key.
- [x] Build one lowest-compatible binary per architecture, using GOARM=5 for 32-bit ARM.
- [x] Install a downloaded binary from either the flat or per-artifact layout.
- [x] Keep binaries already on a pending update branch when a later run builds a subset.

## Definition of Done
- amd64 and arm64 images install their own binary and skip QEMU on matching runners.
- A platform without `base/bin/devpanel-${TARGETARCH}` is omitted from the image build with a warning.
- `update-devpanel-cli.yml` builds its `platforms` input, `vars.PLATFORMS`, or `linux/amd64,linux/arm64`.
- A cached architecture is skipped without skipping the other architectures.
- `linux/arm/v6` and `linux/arm/v7` share `base/bin/devpanel-arm`, built with GOARM=5.
- A single downloaded artifact laid out directly in `dist/` is installed.
- A later architecture subset keeps binaries already committed on the pending update branch.

# Task: Ship PIE in the PHP 8.6 runtime images

## Steps
- [x] Pin PIE 1.5.5 (`ghcr.io/php/pie:1.5.5-bin`, digest `sha256:3fca03c16df842d02b654dc382db3756058d9c128064f57cace14f8728779ce9`) with `PIE_VERSION`/`PIE_IMAGE_DIGEST` ARGs in a `pie` stage of `8.6/base/Dockerfile`.
- [x] Copy `/pie` to `/usr/local/bin/pie` (root:root, 0755) with one `COPY --from=pie` right before the extension install `RUN`; the installs run with that copy, with no bind mount.
- [x] Update the `8.6/base/Dockerfile` comments that said PIE is not in the runtime layer.
- [x] Add `pie --version` (default user and root) and `pie show` checks for 8.6 to `tests/run-dockerfile.sh`.
- [x] Run Dockerfile/shell/YAML lint (baselines unchanged), `./test.sh build --version 8.6`, and `./test.sh run --version 8.6`.

## Definition of Done
- `devpanel/php:8.6-base`, `8.6-secure`, and `8.6-advance` contain an executable `/usr/local/bin/pie` 1.5.5 that runs as `www` and root.
- Lint matches baselines; 8.6 build and run tests exit 0. No 8.5 or older files changed.
