#!/usr/bin/env bash
# Admit a workstation (or mobile/break-glass device) into ~/.config/mise/fnox.toml:
#   - Adds an `age1pq1...` recipient to [providers.workstations].recipients
#   - Deduplicates and upserts a Tier-1 SSH key into WORKSTATION_SSH_AUTHORIZED_KEYS
#   - Re-encrypts [providers.workstations] secrets only (`fnox reencrypt -p workstations --force`)
#   - Optionally upserts a Tier-2 SSH key into NAS_SSH_AUTHORIZED_KEYS when this host
#     holds a [providers.fleet] identity (otherwise prints the follow-up command)
#
# Usage:
#   mise run host:admit -- --host <name> [--age <age1pq1...>] [--tier1 "<pub>"] [--tier2 "<pub>"] [--no-reencrypt]

set -euo pipefail

host=""
age_recipient=""
tier1_key=""
tier2_key=""
no_reencrypt=0

while (($# > 0)); do
  case "$1" in
    --host)
      host="${2:-}"
      shift 2
      ;;
    --age)
      age_recipient="${2:-}"
      shift 2
      ;;
    --tier1)
      tier1_key="${2:-}"
      shift 2
      ;;
    --tier2)
      tier2_key="${2:-}"
      shift 2
      ;;
    --no-reencrypt)
      no_reencrypt=1
      shift
      ;;
    -h | --help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'host-admit: unknown argument: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$host" ]]; then
  printf 'host-admit: --host <name> is required\n' >&2
  exit 2
fi

if [[ ! "$host" =~ ^[a-zA-Z0-9._-]+$ ]]; then
  printf 'host-admit: invalid --host "%s" (expected [a-zA-Z0-9._-]+)\n' "$host" >&2
  exit 2
fi

if [[ -z "$age_recipient" && -z "$tier1_key" && -z "$tier2_key" ]]; then
  printf 'host-admit: supply at least one of --age, --tier1, or --tier2\n' >&2
  exit 2
fi

if [[ -n "$age_recipient" && ! "$age_recipient" =~ ^age1pq1[0-9a-z]+$ ]]; then
  printf 'host-admit: --age must be a native post-quantum age1pq1... recipient\n' >&2
  exit 2
fi

validate_ssh_pub() {
  local label="$1"
  local key_line="$2"
  local tmp=""
  tmp="$(mktemp)"
  printf '%s\n' "$key_line" >"$tmp"
  if ! ssh-keygen -lf "$tmp" >/dev/null 2>&1; then
    rm -f -- "$tmp"
    printf 'host-admit: invalid SSH public key for %s\n' "$label" >&2
    exit 1
  fi
  rm -f -- "$tmp"
}

[[ -n "$tier1_key" ]] && validate_ssh_pub "--tier1" "$tier1_key"
[[ -n "$tier2_key" ]] && validate_ssh_pub "--tier2" "$tier2_key"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mise_dir="${MISE_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mise}"
fnox_toml="${mise_dir}/fnox.toml"

if [[ ! -w "$fnox_toml" ]]; then
  printf 'host-admit: cannot write %s\n' "$fnox_toml" >&2
  exit 1
fi

find_fnox() {
  if command -v fnox >/dev/null 2>&1; then
    command -v fnox
    return
  fi
  if [[ -x "$HOME/.local/share/mise/shims/fnox" ]]; then
    printf '%s\n' "$HOME/.local/share/mise/shims/fnox"
    return
  fi
  if command -v mise >/dev/null 2>&1; then
    mise which fnox 2>/dev/null || true
  fi
}

fnox_bin="$(find_fnox || true)"
if [[ -z "$fnox_bin" ]]; then
  printf 'host-admit: fnox not found\n' >&2
  exit 1
fi

secret_defined_in_fnox() {
  local name="$1"
  grep -Eq "^[[:space:]]*${name}[[:space:]]*=" "$fnox_toml"
}

merge_key_into_file() {
  local existing="$1"
  local new_key="$2"
  local out_file="$3"
  local new_blob=""
  new_blob="$(awk '{print $2}' <<<"$new_key")"

  : >"$out_file"
  local replaced=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    local trimmed="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
    local cur_blob=""
    cur_blob="$(awk '{print $2}' <<<"$line")"
    if [[ "$cur_blob" == "$new_blob" ]]; then
      printf '%s\n' "$new_key" >>"$out_file"
      replaced=1
    else
      printf '%s\n' "$line" >>"$out_file"
    fi
  done <<<"$existing"

  if ((replaced == 0)); then
    printf '%s\n' "$new_key" >>"$out_file"
  fi
}

# Pre-flight: verify this host can decrypt [providers.workstations] BEFORE
# mutating fnox.toml so running host:admit on a brand-new host fails cleanly.
existing_tier1=""
ws_secret_exists=0
if secret_defined_in_fnox "WORKSTATION_SSH_AUTHORIZED_KEYS"; then
  ws_secret_exists=1
  if [[ -n "$tier1_key" || (-n "$age_recipient" && "$no_reencrypt" -eq 0) ]]; then
    if ! existing_tier1="$("$fnox_bin" -c "$fnox_toml" get WORKSTATION_SSH_AUTHORIZED_KEYS 2>/dev/null)"; then
      printf 'host-admit: ERROR: WORKSTATION_SSH_AUTHORIZED_KEYS exists in %s, but this host cannot decrypt [providers.workstations].\n' "$fnox_toml" >&2
      printf '  Run this command on an already-admitted workstation (e.g. hyperion), or pass\n' >&2
      printf '  FNOX_AGE_KEY="<workstations recovery secret key>" in the environment here.\n' >&2
      if [[ -n "$tier2_key" ]] && "$fnox_bin" -c "$fnox_toml" get NAS_SSH_AUTHORIZED_KEYS >/dev/null 2>&1; then
        printf '  (This host CAN update NAS_SSH_AUTHORIZED_KEYS now via: mise run host:admit -- --host %q --tier2 %q)\n' "$host" "$tier2_key" >&2
      fi
      exit 1
    fi
  fi
fi

recipient_added=0

# 1. Insert age recipient into [providers.workstations].recipients if not present
if [[ -n "$age_recipient" ]]; then
  if awk -v rec="$age_recipient" '
    /^\[providers\.workstations\][[:space:]]*$/ { in_ws = 1; next }
    /^\[/ { in_ws = 0 }
    in_ws && index($0, "\"" rec "\"") > 0 { found = 1 }
    END { exit(found ? 0 : 1) }
  ' "$fnox_toml"; then
    printf '==> [providers.workstations] already contains recipient for %s\n' "$host"
  else
    tmp_fnox="$(mktemp "${mise_dir}/.fnox.toml.XXXXXX")"
    awk -v host="$host" -v rec="$age_recipient" '
      /^\[providers\.workstations\][[:space:]]*$/ { in_ws = 1 }
      in_ws && /^\[/ && !/^\[providers\.workstations\][[:space:]]*$/ { in_ws = 0 }
      in_ws && /^recipients[[:space:]]*=/ { in_rec = 1 }
      in_ws && in_rec && /^[[:space:]]*\][[:space:]]*$/ {
        printf "  # %s\n", host
        printf "  \"%s\",\n", rec
        in_rec = 0
        inserted = 1
      }
      { print }
      END { if (!inserted) exit 1 }
    ' "$fnox_toml" >"$tmp_fnox"
    mv "$tmp_fnox" "$fnox_toml"
    recipient_added=1
    printf '==> Added %s recipient to [providers.workstations] in %s\n' "$host" "$fnox_toml"
  fi
fi

# 2. Upsert Tier-1 key into WORKSTATION_SSH_AUTHORIZED_KEYS
tier1_written=0
if [[ -n "$tier1_key" ]]; then
  tmp_t1="$(mktemp)"
  chmod 0600 "$tmp_t1"
  trap 'rm -f -- "${tmp_t1:-}" "${tmp_t2:-}"' EXIT
  merge_key_into_file "$existing_tier1" "$tier1_key" "$tmp_t1"
  "$fnox_bin" -c "$fnox_toml" set WORKSTATION_SSH_AUTHORIZED_KEYS --provider workstations --from-file "$tmp_t1" >/dev/null
  tier1_written=1
  printf '==> Updated WORKSTATION_SSH_AUTHORIZED_KEYS ([providers.workstations]) with %s\n' "$host"
fi

# 3. Re-encrypt all [providers.workstations] secrets whenever a new recipient was added
if ((recipient_added == 1 && no_reencrypt == 0 && ws_secret_exists == 1)); then
  printf '==> Re-encrypting [providers.workstations] secrets for new recipient...\n'
  "$fnox_bin" -c "$fnox_toml" reencrypt -p workstations --force
fi

# 4. Optionally upsert Tier-2 key into NAS_SSH_AUTHORIZED_KEYS ([providers.fleet])
if [[ -n "$tier2_key" ]]; then
  existing_tier2=""
  can_write_fleet=1
  if secret_defined_in_fnox "NAS_SSH_AUTHORIZED_KEYS"; then
    if ! existing_tier2="$("$fnox_bin" -c "$fnox_toml" get NAS_SSH_AUTHORIZED_KEYS 2>/dev/null)"; then
      can_write_fleet=0
    fi
  fi

  if ((can_write_fleet == 1)); then
    tmp_t2="$(mktemp)"
    chmod 0600 "$tmp_t2"
    merge_key_into_file "$existing_tier2" "$tier2_key" "$tmp_t2"
    "$fnox_bin" -c "$fnox_toml" set NAS_SSH_AUTHORIZED_KEYS --provider fleet --from-file "$tmp_t2" >/dev/null
    printf '==> Updated NAS_SSH_AUTHORIZED_KEYS ([providers.fleet]) with %s\n' "$host"
  else
    printf '\n==> Note: this host does not hold a [providers.fleet] identity.\n'
    printf '    Run on a fleet-authorized host (e.g. amarna) to add the Tier-2 key for nineveh:\n'
    printf "    mise run host:admit -- --host '%s' --tier2 '%s'\n" "$host" "$tier2_key"
  fi
fi

# 5. Converge local ~/.ssh/authorized_keys immediately if this host is enrolled
if ((tier1_written == 1)) && [[ -r "$HOME/.config/fnox/workstations-age.txt" ]]; then
  bash "${script_dir}/ssh-sync-keys.sh"
fi

printf '\n==> Next: review "git -C %s diff fnox.toml", commit, push, and run "mise run sync" on workstations.\n' "$mise_dir"
