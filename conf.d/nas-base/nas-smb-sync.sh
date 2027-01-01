#!/usr/bin/env bash
set -euo pipefail

env_file="/etc/nas/smb-passwords.env"
if [[ ! -r "${env_file}" ]]; then
  echo "Samba password file ${env_file} not found; skipping." >&2
  exit 0
fi

# shellcheck disable=SC1090
source "${env_file}"

sync_user() {
  local user="$1"
  local password="$2"

  if [[ -z "${password}" ]]; then
    echo "Empty Samba password for ${user}; skipping." >&2
    return 0
  fi

  if ! id -u "${user}" >/dev/null 2>&1; then
    echo "Unix user ${user} does not exist yet; skipping Samba sync." >&2
    return 0
  fi

  printf '%s\n%s\n' "${password}" "${password}" | smbpasswd -s -a "${user}" >/dev/null
  smbpasswd -e "${user}" >/dev/null
}

sync_user "sol" "${NAS_SMB_USER_PASSWORD:-}"
sync_user "ha_backup" "${NAS_SMB_HA_BACKUP_PASSWORD:-}"
