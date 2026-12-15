#!/bin/bash
# Turn on bash's job control.

# Escape a value for safe use as a sed replacement string when using | as the delimiter.
# Escapes backslash, ampersand, and pipe — the characters special in sed replacement with this delimiter.
_escape_sed() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

cp /templates/apache2.conf /etc/apache2/apache2.conf
cp /templates/000-default.conf /etc/apache2/sites-enabled/000-default.conf
cp /templates/php.ini "${PHP_EXT_DIR}/zz-www.ini"

# Substitute in php.ini values.
if [ -n "${PHP_CLEAR_ENV:-}" ]; then
  _v=$(_escape_sed "${PHP_CLEAR_ENV}"); sed -i "s|{{PHP_CLEAR_ENV}}|${_v}|" "${PHP_EXT_DIR}/zz-www.ini"
fi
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

set -m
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

  # Editor defaults, written to code-server's Machine settings. People's own settings
  # override them. A setting whose variable is empty is removed, so VS Code's default applies.
  # - CODES_SECONDARY_SIDE_BAR: whether the side panel on the right (Chat) starts open.
  # - CODES_TERMINAL_DIR: the folder new terminals start in, when it isn't the editor's folder.
  _codes_machine_settings="$CODES_USER_DATA_DIR/Machine/settings.json"
  # PHP edits the JSON so that existing settings are kept. The $ signs are PHP's.
  # shellcheck disable=SC2016
  sudo -u "${SUDO_USER:-$USER}" -E -- php -r '
    $file = $argv[1];
    $settings = [];
    if (is_file($file)) {
      $settings = json_decode(file_get_contents($file), true);
      if (!is_array($settings)) {
        fwrite(STDERR, "code-server: $file is not plain JSON; editor defaults not applied.\n");
        exit(0);
      }
    }
    $managed = [
      "workbench.secondarySideBar.defaultVisibility" => getenv("CODES_SECONDARY_SIDE_BAR"),
      "terminal.integrated.cwd" => getenv("CODES_TERMINAL_DIR"),
    ];
    foreach ($managed as $key => $value) {
      if ($value === false || $value === "") {
        unset($settings[$key]);
      } else {
        $settings[$key] = $value;
      }
    }
    @mkdir(dirname($file), 0755, true);
    file_put_contents($file, json_encode((object) $settings, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
  ' "$_codes_machine_settings"

  # Set up Cline to use the app's AI key, when the platform gives it one (DP_AI_VIRTUAL_KEY,
  # a LiteLLM key). Cline's LiteLLM provider reads LITELLM_API_KEY when no key is saved, so the
  # key isn't written to a file. Cline's own settings (~/.cline/data/globalState.json) are only
  # filled in where nothing is set yet, so a provider or approvals people chose are kept.
  # Edits need approval: Cline's own default lets it change files, which are the live site's,
  # without asking. Set CODES_CLINE_SETUP=no to leave Cline alone.
  if [ -n "${DP_AI_VIRTUAL_KEY:-}" ] && [[ "${CODES_CLINE_SETUP:-yes}" != "no" ]]; then
    export LITELLM_API_KEY="${LITELLM_API_KEY:-$DP_AI_VIRTUAL_KEY}"
    # PHP edits the JSON so that existing settings are kept. The $ signs are PHP's.
    # shellcheck disable=SC2016
    sudo -u "${SUDO_USER:-$USER}" -E -- php -r '
      $file = getenv("HOME") . "/.cline/data/globalState.json";
      $state = [];
      if (is_file($file)) {
        $state = json_decode(file_get_contents($file), true);
        if (!is_array($state)) {
          fwrite(STDERR, "code-server: $file is not plain JSON; Cline not set up.\n");
          exit(0);
        }
      }
      if (empty($state["actModeApiProvider"]) && empty($state["planModeApiProvider"])) {
        $model = getenv("CODES_AI_MODEL") ?: "openai/gpt-4o-mini";
        $state += [
          "actModeApiProvider" => "litellm",
          "planModeApiProvider" => "litellm",
          "liteLlmBaseUrl" => getenv("CODES_AI_BASE_URL") ?: "https://ai.drupalforge.org",
          "actModeLiteLlmModelId" => $model,
          "planModeLiteLlmModelId" => $model,
          "welcomeViewCompleted" => true,
        ];
      }
      $state += [
        "autoApprovalSettings" => [
          "version" => 2,
          "enabled" => true,
          "favorites" => [],
          "maxRequests" => 20,
          "actions" => [
            "readFiles" => true,
            "readFilesExternally" => false,
            "editFiles" => false,
            "editFilesExternally" => false,
            "executeSafeCommands" => false,
            "executeAllCommands" => false,
            "useBrowser" => false,
            "useMcp" => false,
          ],
          "enableNotifications" => false,
        ],
      ];
      @mkdir(dirname($file), 0700, true);
      file_put_contents($file, json_encode($state, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
    '
  fi

  # Start the primary process and put it in the background.
  apache2-foreground &
  # Start the helper process.
  sudo -u "${SUDO_USER:-$USER}" -E -- code-server "${_codes_args[@]}" "$CODES_WORKING_DIR"
  # Now bring it to the foreground.
  fg %1
else
  # Start the primary process.
  apache2-foreground
fi
