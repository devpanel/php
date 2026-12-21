#!/bin/bash
# Turn on bash's job control.

# Escape a value for safe use as a sed replacement string when using | as the delimiter.
# Escapes backslash, ampersand, and pipe — the characters special in sed replacement with this delimiter.
_escape_sed() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

cp /templates/apache2.conf /etc/apache2/apache2.conf
cp /templates/000-default.conf /etc/apache2/sites-enabled/000-default.conf
cp /templates/php.ini "${PHP_EXT_DIR}/zz-www.ini"

# Substitute in php.ini values.
if [ -n "${PHP_MEMORY_LIMIT:-}" ]; then
  _v=$(_escape_sed "${PHP_MEMORY_LIMIT}"); sed -i "s|{{PHP_MEMORY_LIMIT}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
if [ -n "${PHP_UPLOAD_MAX_FILESIZE:-}" ]; then
  _v=$(_escape_sed "${PHP_UPLOAD_MAX_FILESIZE}"); sed -i "s|{{PHP_UPLOAD_MAX_FILESIZE}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
if [ -n "${PHP_POST_MAX_SIZE:-}" ]; then
  _v=$(_escape_sed "${PHP_POST_MAX_SIZE}"); sed -i "s|{{PHP_POST_MAX_SIZE}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
if [ -n "${PHP_MAX_EXECUTION_TIME:-}" ]; then
  _v=$(_escape_sed "${PHP_MAX_EXECUTION_TIME}"); sed -i "s|{{PHP_MAX_EXECUTION_TIME}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
if [ -n "${PHP_MAX_INPUT_TIME:-}" ]; then
  _v=$(_escape_sed "${PHP_MAX_INPUT_TIME}"); sed -i "s|{{PHP_MAX_INPUT_TIME}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
if [ -n "${PHP_MAX_INPUT_VARS:-}" ]; then
  _v=$(_escape_sed "${PHP_MAX_INPUT_VARS}"); sed -i "s|{{PHP_MAX_INPUT_VARS}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi

# Xdebug mode. Always substituted, so an empty value can't leave the placeholder in place.
_v=$(_escape_sed "${PHP_XDEBUG_MODE:-off}"); sed -i "s|{{PHP_XDEBUG_MODE}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"

# Add custom php.ini if it exists.
[ -f "$PHP_CUSTOM_INI" ] && cp "$PHP_CUSTOM_INI" "${PHP_EXT_DIR}/zzz-www-custom.ini"

# Custom Environment variables in /etc/apache2/sites-enabled/000-default.conf.
if [ -n "${APP_ROOT:-}" ]; then
  _v=$(_escape_sed "${APP_ROOT}"); sed -i "s|{{APP_ROOT}}|${_v}|" /etc/apache2/sites-enabled/000-default.conf
fi
if [ -n "${WEB_ROOT:-}" ]; then
  _v=$(_escape_sed "${WEB_ROOT}"); sed -i "s|{{WEB_ROOT}}|${_v}|" /etc/apache2/sites-enabled/000-default.conf
fi
if [ -n "${SERVER_NAME:-}" ]; then
  _v=$(_escape_sed "${SERVER_NAME}"); sed -i "s|{{SERVER_NAME}}|${_v}|" /etc/apache2/sites-enabled/000-default.conf
fi
# Replace // by /.
sed -i "s/\/\//\//g" /etc/apache2/sites-enabled/000-default.conf

# Ensure the code-server user-data and extensions directories exist and are owned by the target user.
mkdir -p "$CODES_USER_DATA_DIR/extensions"
chown "${SUDO_USER:-$USER}:" "$CODES_USER_DATA_DIR" "$CODES_USER_DATA_DIR/extensions"

# Install any custom packages.
[ -f "$APP_ROOT/.devpanel/custom_package_installer.sh" ] && /bin/bash "$APP_ROOT/.devpanel/custom_package_installer.sh"  >> /tmp/custom_package_installer.log

# Job control gives Apache a process group of its own. Apache signals its whole group when it
# reloads or stops, so it must not share one with this script or code-server.
set -m

# Apache and code-server run in the background and this script waits for them, so a TERM or INT
# signal (Supervisor's stop in the advance image, or the container stopping) can be passed on to
# them. Without this, stopping the script would leave them running.
# Apache may have been stopped and started again by hand (apachectl), so the one running isn't
# always this script's child: it's also stopped through its PID file, and waited for, so that it
# releases its port before a new one starts.
_pids=()
_stop() {
  trap - TERM INT
  local _pid_file _apache_running _targets
  # shellcheck source=/dev/null
  _pid_file=$(. /etc/apache2/envvars >/dev/null 2>&1; echo "${APACHE_PID_FILE:-/var/run/apache2/apache2.pid}")
  _apache_running=$(cat "$_pid_file" 2>/dev/null)
  _targets=("${_pids[@]}")
  [ -n "$_apache_running" ] && _targets+=("$_apache_running")
  kill -TERM "${_targets[@]}" 2>/dev/null
  wait "${_pids[@]}" 2>/dev/null
  # Wait up to 10 seconds for an Apache that isn't this script's child.
  for _ in $(seq 1 50); do
    if [ -z "$_apache_running" ] || ! kill -0 "$_apache_running" 2>/dev/null; then
      break
    fi
    sleep 0.2
  done
  exit 143
}
trap _stop TERM INT

if [[ "$CODES_ENABLE" == "yes" ]]; then
  # Install any user-specified VSCode extensions.
  if [ -n "${DP_VSCODE_EXTENSIONS:-}" ]; then
    IFS=',' read -ra _dp_extensions <<< "$DP_VSCODE_EXTENSIONS"
    for value in "${_dp_extensions[@]}"; do
      value="${value#"${value%%[![:space:]]*}"}"
      value="${value%"${value##*[![:space:]]}"}"
      [ -z "$value" ] && continue
      _ext_id="${value%%@*}"
      if [ -z "$(find "$CODES_USER_DATA_DIR/extensions/" -maxdepth 1 -iname "${_ext_id}-*" -type d 2>/dev/null)" ]; then
        sudo -u "${SUDO_USER:-$USER}" -E -- code-server --install-extension "$value" --user-data-dir="$CODES_USER_DATA_DIR"
      fi
    done
  fi

  # Build code-server's options. The image is configured with CODES_* environment variables;
  # this turns them into command-line options for code-server. code-server reads only some of
  # these settings from environment variables of its own (CODE_SERVER_APP_NAME only from 4.150),
  # and older versions ignore ones they don't know, so options are passed the same way on every
  # code-server version the images ship. Options a version doesn't support are left out.
  _codes_args=(--port "$CODES_PORT" --host 0.0.0.0 --user-data-dir="$CODES_USER_DATA_DIR")
  [[ "$CODES_AUTH" == "yes" ]] || _codes_args+=(--auth none)

  # The editor's name, shown in the browser tab, on the login page and in window titles.
  [ -n "${CODES_APP_NAME:-}" ] && _codes_args+=(--app-name "$CODES_APP_NAME")

  # Restricted Mode (VS Code's Workspace Trust) protects nothing here: anyone who can open
  # the editor already has a terminal as the app user. Set CODES_RESTRICTED_MODE=yes to keep it.
  [[ "${CODES_RESTRICTED_MODE:-no}" == "yes" ]] || _codes_args+=(--disable-workspace-trust)

  # Don't replace VS Code's Getting Started page with an advertisement for Coder.
  _codes_args+=(--disable-getting-started-override)

  # Login page instructions. Older code-server versions (before 4.102.0) can't change
  # this text and stop on an unknown option, so only pass it to versions that support it.
  _codes_version="$(code-server --version 2>/dev/null | awk 'NR == 1 { print $1 }')"
  _codes_at_least() { [ "$(printf '%s\n%s\n' "$1" "$_codes_version" | sort -V | head -n 1)" = "$1" ]; }
  if [ -n "${CODES_LOGIN_TEXT:-}" ] && [ -n "$_codes_version" ] && _codes_at_least 4.102.0; then
    _codes_i18n=/etc/code-server-i18n.json
    # PHP writes the JSON so that any quotes in the text are escaped. The $ signs are PHP's.
    # shellcheck disable=SC2016
    CODES_LOGIN_TEXT="$CODES_LOGIN_TEXT" php -r '
      $text = getenv("CODES_LOGIN_TEXT");
      echo json_encode([
        "LOGIN_PASSWORD" => $text,
        "LOGIN_USING_ENV_PASSWORD" => $text,
        "LOGIN_USING_HASHED_PASSWORD" => $text,
      ], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE), "\n";
    ' > "$_codes_i18n"
    chmod 644 "$_codes_i18n"
    _codes_args+=(--i18n "$_codes_i18n")
  fi

  # Editor defaults, added to people's own settings (code-server's User settings) only where
  # they haven't set them, so a choice made in the editor is kept. (Machine settings would
  # override people's settings, not give them defaults.) An empty variable adds nothing.
  # - CODES_SECONDARY_SIDE_BAR: whether the side panel on the right (Chat) starts open.
  # - CODES_TERMINAL_DIR: the folder new terminals start in, when it isn't the editor's folder.
  _codes_user_settings="$CODES_USER_DATA_DIR/User/settings.json"
  # PHP edits the JSON so that existing settings, nested ones included, are kept as they are.
  # The $ signs are PHP's.
  # shellcheck disable=SC2016
  sudo -u "${SUDO_USER:-$USER}" -E -- php -r '
    $file = $argv[1];
    $settings = new stdClass();
    if (is_file($file)) {
      $settings = json_decode(file_get_contents($file));
      if (!$settings instanceof stdClass) {
        fwrite(STDERR, "code-server: $file is not a plain JSON object; editor defaults not added.\n");
        exit(0);
      }
    }
    $defaults = [
      "workbench.secondarySideBar.defaultVisibility" => getenv("CODES_SECONDARY_SIDE_BAR"),
      "terminal.integrated.cwd" => getenv("CODES_TERMINAL_DIR"),
    ];
    $changed = false;
    foreach ($defaults as $key => $value) {
      if ($value !== false && $value !== "" && !property_exists($settings, $key)) {
        $settings->{$key} = $value;
        $changed = true;
      }
    }
    if ($changed) {
      @mkdir(dirname($file), 0755, true);
      file_put_contents($file, json_encode($settings, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
    }
  ' "$_codes_user_settings"

  # Cline's own settings live in globalState.json in its data folder, found as Cline finds it:
  # CLINE_DATA_DIR, else $CLINE_DIR/data, else ~/.cline/data. Other settings in it are kept.
  # Set CODES_CLINE_SETUP=no to leave Cline alone.
  # - When the platform gives the app an AI key (DP_AI_VIRTUAL_KEY, a LiteLLM key), set Cline up
  #   to use it. Cline's LiteLLM provider reads LITELLM_API_KEY when no key is saved, so the key
  #   isn't written to a file. The provider, server, model and reasoning effort are filled in only
  #   when no provider is set yet, so a provider people chose is kept. Approvals are left to
  #   Cline's own default, which lets it read and edit files without asking.
  # - Hide the "Welcome to Cline" message. Cline shows it when it has no record of a version it
  #   ran before (clineVersion; checked with Cline 4.1.30). Nobody can tell whether the person
  #   opening the editor has seen it before, so when that record is missing, it's filled in with
  #   the newest Cline installed. Cline keeps it up to date from then on, so "Cline has been
  #   updated" and the "what's new" banner in its panel still appear as usual.
  # - Trust the editor's folder in Cline, unless CODES_RESTRICTED_MODE=yes. Cline asks "Do you
  #   trust the files in this folder?" in place of its chat until a folder is on its own list
  #   (settings/trusted-workspaces.json in its data folder; checked with Cline 4.1.30), separate
  #   from VS Code's Workspace Trust. As with Restricted Mode, the question protects nothing here.
  if [[ "${CODES_CLINE_SETUP:-yes}" != "no" ]]; then
    if [ -n "${DP_AI_VIRTUAL_KEY:-}" ]; then
      export LITELLM_API_KEY="${LITELLM_API_KEY:-$DP_AI_VIRTUAL_KEY}"
    fi
    # PHP edits the JSON so that existing settings are kept. The $ signs are PHP's.
    # shellcheck disable=SC2016
    sudo -u "${SUDO_USER:-$USER}" -E -- php -r '
      $version = "";
      foreach (glob($argv[1] . "/saoudrizwan.claude-dev-*/package.json") ?: [] as $package) {
        $found = json_decode((string) file_get_contents($package));
        if (isset($found->version) && is_string($found->version) && version_compare($found->version, $version ?: "0", ">")) {
          $version = $found->version;
        }
      }
      $key = (string) getenv("DP_AI_VIRTUAL_KEY");
      if ($version === "" && $key === "") {
        exit(0);
      }
      $dir = trim((string) getenv("CLINE_DATA_DIR"));
      if ($dir === "") {
        $dir = trim((string) getenv("CLINE_DIR"));
        $dir = ($dir === "" ? getenv("HOME") . "/.cline" : $dir) . "/data";
      }
      // Cline compares folders exactly (after tidying "..", "." and trailing slashes) without
      // following links, so the folder is listed as given and, if it differs, with links followed.
      $folder = (string) getenv("CODES_WORKING_DIR");
      if ($version !== "" && $folder !== "" && getenv("CODES_RESTRICTED_MODE") !== "yes") {
        $trustFile = "$dir/settings/trusted-workspaces.json";
        $trust = new stdClass();
        if (is_file($trustFile)) {
          $trust = json_decode(file_get_contents($trustFile));
        }
        $list = $trust instanceof stdClass ? ($trust->trustedWorkspaces ?? []) : null;
        if (!is_array($list) || count(array_filter($list, "is_string")) !== count($list)) {
          fwrite(STDERR, "code-server: $trustFile is not in the form Cline uses; editor folder not trusted.\n");
        } else {
          $add = array_unique(array_filter([rtrim($folder, "/") ?: "/", realpath($folder)]));
          $missing = array_diff($add, $list);
          if ($missing) {
            $trust->trustedWorkspaces = array_values(array_merge($list, $missing));
            @mkdir(dirname($trustFile), 0700, true);
            file_put_contents($trustFile, json_encode($trust, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
          }
        }
      }
      $file = "$dir/globalState.json";
      $state = new stdClass();
      if (is_file($file)) {
        $state = json_decode(file_get_contents($file));
        if (!$state instanceof stdClass) {
          fwrite(STDERR, "code-server: $file is not a plain JSON object; Cline not set up.\n");
          exit(0);
        }
      }
      $changed = false;
      if ($key !== "" && empty($state->actModeApiProvider) && empty($state->planModeApiProvider)) {
        $model = getenv("CODES_AI_MODEL") ?: "openai/gpt-5.6-luna";
        $new = [
          "actModeApiProvider" => "litellm",
          "planModeApiProvider" => "litellm",
          "liteLlmBaseUrl" => getenv("CODES_AI_BASE_URL") ?: "https://ai.drupalforge.org",
          "actModeLiteLlmModelId" => $model,
          "planModeLiteLlmModelId" => $model,
          "welcomeViewCompleted" => true,
        ];
        // Unset means "none"; empty leaves the default of the model.
        $effort = getenv("CODES_AI_REASONING_EFFORT");
        $effort = $effort === false ? "none" : $effort;
        if ($effort !== "") {
          $new += ["actModeReasoningEffort" => $effort, "planModeReasoningEffort" => $effort];
        }
        foreach ($new as $name => $value) {
          if (!property_exists($state, $name)) {
            $state->{$name} = $value;
            $changed = true;
          }
        }
      }
      if ($version !== "" && empty($state->clineVersion)) {
        $state->clineVersion = $version;
        $changed = true;
      }
      if ($changed) {
        @mkdir(dirname($file), 0700, true);
        file_put_contents($file, json_encode($state, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
      }
    ' "$CODES_USER_DATA_DIR/extensions"
  fi

  # Start the primary process.
  apache2-foreground &
  _apache_pid=$!
  _pids+=("$_apache_pid")
  # Start the helper process. The script runs until it exits, as before, so Apache can be
  # stopped and started again while the code editor is open.
  sudo -u "${SUDO_USER:-$USER}" -E -- code-server "${_codes_args[@]}" "$CODES_WORKING_DIR" &
  _pids+=("$!")
  wait "$!"
  # Then wait for Apache.
  wait "$_apache_pid"
else
  # Start the primary process.
  apache2-foreground &
  _pids+=("$!")
  wait "$!"
fi
