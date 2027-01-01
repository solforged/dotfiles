#!/usr/bin/env bash
set -euo pipefail

# Nightly online SQLite + persistent state backup for Vaultwarden on nineveh.
# Encrypts a zstd-compressed archive using post-quantum age (`age1pq1...`) to the
# fleet public recipients declared in fnox.toml, retains local backups on
# /tank/backups/vaultwarden, and mirrors recent encrypted archives to Syncthing.

data_dir="/tank/apps/state/vaultwarden"
backup_dir="/tank/backups/vaultwarden"
sync_dir="/tank/data/Sync/Backups/vaultwarden"
local_keep=30
sync_keep=7

find_age() {
  local candidate
  if command -v mise >/dev/null 2>&1; then
    for cfg_dir in "${MISE_CONFIG_DIR:-}" /var/lib/mise/bootstrap-pull/checkout /home/sol/.config/mise; do
      [[ -n "${cfg_dir}" && -d "${cfg_dir}" ]] || continue
      candidate="$(MISE_CONFIG_DIR="${cfg_dir}" mise which age 2>/dev/null || true)"
      if [[ -n "${candidate}" && -x "${candidate}" ]]; then
        printf '%s\n' "${candidate}"
        return 0
      fi
    done
  fi

  for candidate in \
    /root/.local/share/mise/installs/age/latest/age/age \
    /home/sol/.local/share/mise/installs/age/latest/age/age \
    /root/.local/share/mise/installs/age/*/age/age \
    /home/sol/.local/share/mise/installs/age/*/age/age; do
    if [[ -x "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done

  if command -v age >/dev/null 2>&1; then
    command -v age
    return 0
  fi

  return 1
}

find_fnox_toml() {
  local newest="" candidate
  for candidate in \
    "${MISE_CONFIG_DIR:+${MISE_CONFIG_DIR}/fnox.toml}" \
    /var/lib/mise/bootstrap-pull/checkout/fnox.toml \
    /home/sol/.config/mise/fnox.toml; do
    [[ -n "${candidate}" && -r "${candidate}" ]] || continue
    if [[ -z "${newest}" || "${candidate}" -nt "${newest}" ]]; then
      newest="${candidate}"
    fi
  done

  if [[ -z "${newest}" ]]; then
    return 1
  fi
  printf '%s\n' "${newest}"
}

extract_fleet_recipients() {
  local fnox_file="$1"
  awk '
    /^\[providers\.fleet\][[:space:]]*$/ { in_fleet = 1; next }
    /^\[/ { in_fleet = 0 }
    in_fleet {
      line = $0
      sub(/#.*/, "", line)
      while (match(line, /"age1pq1[0-9a-z]+"/)) {
        print substr(line, RSTART + 1, RLENGTH - 2)
        line = substr(line, RSTART + RLENGTH)
      }
    }
  ' "${fnox_file}"
}

prune_excess_archives() {
  local dir="$1"
  local keep="$2"
  local -a archives=()
  local i

  while IFS= read -r file; do
    [[ -n "${file}" ]] && archives+=("${file}")
  done < <(find "${dir}" -maxdepth 1 -type f -name 'vaultwarden-*.tar.zst.age' | sort -r)

  if ((${#archives[@]} <= keep)); then
    return 0
  fi

  for ((i = keep; i < ${#archives[@]}; i++)); do
    rm -f -- "${archives[i]}"
  done
}

if [[ ! -f "${data_dir}/db.sqlite3" ]]; then
  echo "Vaultwarden database not found at ${data_dir}/db.sqlite3; aborting backup." >&2
  exit 1
fi

age_bin="$(find_age || true)"
if [[ -z "${age_bin}" ]]; then
  echo "Post-quantum age binary not found; aborting Vaultwarden backup." >&2
  exit 1
fi

fnox_file="$(find_fnox_toml || true)"
if [[ -z "${fnox_file}" ]]; then
  echo "Unable to locate fnox.toml for fleet age recipients; aborting backup." >&2
  exit 1
fi

stage_dir="$(mktemp -d /run/nas-vault-backup.XXXXXX)"
recipients_file="${stage_dir}/recipients.txt"
payload_dir="${stage_dir}/payload"
tmp_local=""
tmp_sync=""

cleanup() {
  local rc=$?
  rm -rf -- "${stage_dir}"
  if [[ -n "${tmp_local}" ]]; then
    rm -f -- "${tmp_local}"
  fi
  if [[ -n "${tmp_sync}" ]]; then
    rm -f -- "${tmp_sync}"
  fi
  return "${rc}"
}
trap cleanup EXIT

chmod 0700 "${stage_dir}"
install -d -m 0700 "${payload_dir}"

extract_fleet_recipients "${fnox_file}" >"${recipients_file}"
if [[ ! -s "${recipients_file}" ]]; then
  echo "No age1pq1 recipients found in ${fnox_file}; aborting backup." >&2
  exit 1
fi

# Create a WAL-safe online snapshot directly inside the private staging directory.
sqlite3 "${data_dir}/db.sqlite3" ".timeout 5000" ".backup '${payload_dir}/db.sqlite3'"

integrity="$(sqlite3 "${payload_dir}/db.sqlite3" "PRAGMA integrity_check;")"
if [[ "${integrity}" != "ok" ]]; then
  echo "SQLite integrity_check failed on Vaultwarden snapshot: ${integrity}" >&2
  exit 1
fi

# Copy persistent Vaultwarden state (skip icon_cache, tmp, and live WAL/SHM files).
for item in attachments sends config.json; do
  if [[ -e "${data_dir}/${item}" ]]; then
    cp -a -- "${data_dir}/${item}" "${payload_dir}/"
  fi
done

shopt -s nullglob
for key_file in "${data_dir}"/rsa_key*; do
  cp -a -- "${key_file}" "${payload_dir}/"
done
shopt -u nullglob

install -d -m 0750 -o root -g root "${backup_dir}"

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
archive_name="vaultwarden-${timestamp}.tar.zst.age"
tmp_local="${backup_dir}/.${archive_name}.tmp"
final_local="${backup_dir}/${archive_name}"

tar -C "${payload_dir}" -cf - . |
  zstd -T0 --quiet |
  "${age_bin}" --encrypt --recipients-file "${recipients_file}" --output "${tmp_local}"

chmod 0640 "${tmp_local}"
mv -- "${tmp_local}" "${final_local}"
tmp_local=""

prune_excess_archives "${backup_dir}" "${local_keep}"

# Mirror encrypted ciphertext into Syncthing for automatic off-box replication.
if [[ -d /tank/data/Sync ]]; then
  install -d -m 0755 -o sol -g sol /tank/data/Sync/Backups
  install -d -m 0750 -o sol -g sol "${sync_dir}"

  tmp_sync="${sync_dir}/.${archive_name}.tmp"
  final_sync="${sync_dir}/${archive_name}"

  install -m 0640 -o sol -g sol "${final_local}" "${tmp_sync}"
  mv -- "${tmp_sync}" "${final_sync}"
  tmp_sync=""

  prune_excess_archives "${sync_dir}" "${sync_keep}"
fi
