#!/bin/bash
# Start OpenSSH's server so people can connect to the app with SSH (for example VS Code's
# Remote-SSH, scp or rsync). Run as root by apache-start.sh, only when SSH_ENABLE=yes.
#
# - Only the app user may sign in, and only with a public key: no passwords, no root.
# - The keys it trusts come from SSH_AUTHORIZED_KEYS (one public key per line). They're added
#   to the app user's ~/.ssh/authorized_keys at every start, because the home directory doesn't
#   survive a container restart; keys already in that file are kept.
# - Host keys are made on first start in SSH_HOST_KEY_DIR, never at build time, so no two apps
#   share them. Point SSH_HOST_KEY_DIR at storage that survives restarts to keep them; otherwise
#   new ones are made each time and SSH clients warn that the host has changed.
# - SSH sessions get the container's environment variables (APP_ROOT, database settings…),
#   which sshd doesn't pass on by itself, so Drush, Composer and the devpanel CLI work as they
#   do in the code editor's terminal.
# - Local port forwarding (which VS Code's Remote-SSH needs) and agent forwarding are allowed;
#   remote forwarding, tunnels and X11 are not.
#
# A problem here is reported and SSH stays off; it never stops the web server from starting.
# Any failed step stops the script, and sshd starts only if its settings in effect are the
# ones written here, so a problem can never leave a less restricted server running.

set -eE
trap 'echo "ssh: setup failed (line $LINENO); SSH not started." >&2' ERR

ssh_user="${SUDO_USER:-$USER}"
ssh_home="$(getent passwd "$ssh_user" | cut -d: -f6)"
ssh_port="${SSH_PORT:-22}"
key_dir="${SSH_HOST_KEY_DIR:-/etc/ssh/host-keys}"
conf=/etc/ssh/sshd_config.d/devpanel.conf

if [ -z "$ssh_home" ]; then
  echo "ssh: user $ssh_user not found; SSH not started." >&2
  exit 1
fi
if ! [[ "$ssh_port" =~ ^[0-9]+$ ]]; then
  echo "ssh: SSH_PORT must be a number; SSH not started." >&2
  exit 1
fi

# Host keys. The build removes the ones OpenSSH makes when it's installed; these are made on
# first start and kept, so the app's identity stays the same while SSH_HOST_KEY_DIR does.
mkdir -p "$key_dir"
chmod 700 "$key_dir"
for type in ed25519 ecdsa rsa; do
  if [ ! -s "$key_dir/ssh_host_${type}_key" ]; then
    rm -f "$key_dir/ssh_host_${type}_key" "$key_dir/ssh_host_${type}_key.pub"
    ssh-keygen -q -t "$type" -N "" -C "" -f "$key_dir/ssh_host_${type}_key"
  fi
done

# Trusted keys. Lines already in the file are kept; new ones are added once.
mkdir -p "$ssh_home/.ssh"
touch "$ssh_home/.ssh/authorized_keys"
# A file whose last line has no line break would join the next key onto it.
if [ -s "$ssh_home/.ssh/authorized_keys" ] && [ -n "$(tail -c 1 "$ssh_home/.ssh/authorized_keys")" ]; then
  echo >> "$ssh_home/.ssh/authorized_keys"
fi
if [ -n "${SSH_AUTHORIZED_KEYS:-}" ]; then
  while IFS= read -r key; do
    key="${key%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    grep -qxF -- "$key" "$ssh_home/.ssh/authorized_keys" || printf '%s\n' "$key" >> "$ssh_home/.ssh/authorized_keys"
  done <<< "$SSH_AUTHORIZED_KEYS"
fi
chown -R "$ssh_user:" "$ssh_home/.ssh"
chmod 700 "$ssh_home/.ssh"
chmod 600 "$ssh_home/.ssh/authorized_keys"

# Settings. Debian's sshd_config includes sshd_config.d/*.conf before its own settings, and
# sshd keeps the first value it reads, so these win.
mkdir -p "$(dirname "$conf")" /run/sshd
chmod 755 /run/sshd
{
  echo "# Written by /scripts/ssh-start.sh at container start."
  echo "Port $ssh_port"
  for type in ed25519 ecdsa rsa; do
    echo "HostKey $key_dir/ssh_host_${type}_key"
  done
  echo "AllowUsers $ssh_user"
  echo "PermitRootLogin no"
  echo "PubkeyAuthentication yes"
  echo "AuthenticationMethods publickey"
  echo "PasswordAuthentication no"
  echo "ChallengeResponseAuthentication no"
  echo "PermitEmptyPasswords no"
  echo "AllowTcpForwarding local"
  echo "AllowStreamLocalForwarding local"
  echo "AllowAgentForwarding yes"
  echo "GatewayPorts no"
  echo "PermitTunnel no"
  echo "X11Forwarding no"
  echo "PermitUserEnvironment no"
  # The container's environment, for every session. sshd uses only its first SetEnv line, so
  # they all go on one. Variables that describe the login itself are left to sshd, and so are
  # SSH_* (these settings, including the trusted keys). Values sshd_config can't hold (with a
  # double quote, a backslash or a line break) are left out.
  setenv=""
  while IFS= read -r -d '' entry; do
    name="${entry%%=*}"
    value="${entry#*=}"
    case "$name" in
      HOME|USER|LOGNAME|SHELL|PATH|PWD|OLDPWD|SHLVL|_|TERM|MAIL|HOSTNAME|LS_COLORS|SUDO_*|SSH_*) continue ;;
    esac
    [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    case "$value" in *'"'*|*\\*|*$'\n'*|*$'\r'*) echo "ssh: $name not passed to SSH sessions: its value can't be written in sshd_config." >&2; continue ;; esac
    setenv+=" \"$name=$value\""
  done < <(env -0)
  [ -z "$setenv" ] || echo "SetEnv$setenv"
} > "$conf"
chmod 600 "$conf"

if ! /usr/sbin/sshd -t 2> /tmp/sshd-config-test.log; then
  echo "ssh: settings rejected; SSH not started:" >&2
  cat /tmp/sshd-config-test.log >&2
  exit 1
fi

# Start only if these settings are the ones in effect: an earlier setting elsewhere (sshd keeps
# the first value it reads) or a drop-in that wasn't read would otherwise loosen them.
effective="$(/usr/sbin/sshd -T 2>/dev/null)"
for want in "port $ssh_port" "allowusers $ssh_user" "permitrootlogin no" "authenticationmethods publickey" \
            "passwordauthentication no" "allowtcpforwarding local" \
            "permittunnel no" "gatewayports no"; do
  if ! grep -qxF -- "$want" <<< "$effective"; then
    echo "ssh: setting \"$want\" isn't in effect; SSH not started." >&2
    exit 1
  fi
done
/usr/sbin/sshd
