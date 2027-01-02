#!/usr/bin/env bash
# Sync ~/.ssh/authorized_keys (0600) from fnox WORKSTATION_SSH_AUTHORIZED_KEYS
# (`[providers.workstations]` in ~/.config/mise/fnox.toml).
#
# Designed to be Day-0 safe during initial `mise bootstrap`:
#   - Skips gracefully (exit 0) if ~/.config/fnox/workstations-age.txt does not
#     exist yet or this host has not been admitted to [providers.workstations].
#   - Validates every key line with `ssh-keygen -lf` before touching disk and
#     never writes an empty or malformed authorized_keys file.
#
# Pass --strict to exit non-zero when keys cannot yet be decrypted.

set -euo pipefail

strict=0
for arg in "$@"; do
  case "$arg" in
    --strict) strict=1 ;;
    -h | --help)
      sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'ssh-sync-keys: unknown argument: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

mise_dir="${MISE_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/mise}"
fnox_toml="${mise_dir}/fnox.toml"
age_key="${HOME}/.config/fnox/workstations-age.txt"

skip_or_fail() {
  local msg="$1"
  if ((strict == 1)); then
    printf 'ssh-sync-keys: ERROR: %s\n' "$msg" >&2
    exit 1
  fi
  printf 'ssh-sync-keys: %s\n' "$msg"
  exit 0
}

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

if [[ ! -r "$fnox_toml" ]]; then
  skip_or_fail "missing ${fnox_toml}; skipping authorized_keys sync."
fi

if [[ ! -r "$age_key" ]]; then
  skip_or_fail "${age_key} not found yet — run 'mise run host:enroll' to enroll this workstation."
fi

fnox_bin="$(find_fnox || true)"
if [[ -z "$fnox_bin" ]]; then
  skip_or_fail "fnox not installed yet; skipping authorized_keys sync."
fi

raw_keys=""
if ! raw_keys="$("$fnox_bin" -c "$fnox_toml" get WORKSTATION_SSH_AUTHORIZED_KEYS 2>/dev/null)"; then
  skip_or_fail "WORKSTATION_SSH_AUTHORIZED_KEYS unavailable for this host — run 'mise run host:enroll' and admit via 'mise run host:admit'."
fi

mkdir -p "$HOME/.ssh"
chmod 0700 "$HOME/.ssh"

tmp_file="$(mktemp "$HOME/.ssh/.authorized_keys.XXXXXX")"
chmod 0600 "$tmp_file"
trap 'rm -f -- "${tmp_file:-}"' EXIT

valid_count=0
while IFS= read -r line || [[ -n "$line" ]]; do
  trimmed="${line#"${line%%[![:space:]]*}"}"
  [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
  printf '%s\n' "$line" >>"$tmp_file"
  valid_count=$((valid_count + 1))
done <<<"$raw_keys"

if ((valid_count == 0)); then
  printf 'ssh-sync-keys: ERROR: WORKSTATION_SSH_AUTHORIZED_KEYS resolved to zero keys; refusing to overwrite ~/.ssh/authorized_keys.\n' >&2
  exit 1
fi

if ! ssh-keygen -lf "$tmp_file" >/dev/null 2>&1; then
  printf 'ssh-sync-keys: ERROR: WORKSTATION_SSH_AUTHORIZED_KEYS failed ssh-keygen validation; refusing to overwrite ~/.ssh/authorized_keys.\n' >&2
  exit 1
fi

sync_allowed_signers() {
  local source_keys="$1"
  local git_email=""
  git_email="$(git config --get user.email 2>/dev/null || true)"
  if [[ -z "$git_email" ]]; then
    return 0
  fi

  local tmp_signers=""
  tmp_signers="$(mktemp "$HOME/.ssh/.allowed_signers.XXXXXX")"
  chmod 0644 "$tmp_signers"

  while IFS= read -r line || [[ -n "$line" ]]; do
    local ktype kblob _rest
    read -r ktype kblob _rest <<<"$line"
    [[ -n "${ktype:-}" && -n "${kblob:-}" ]] || continue
    printf '%s %s %s\n' "$git_email" "$ktype" "$kblob" >>"$tmp_signers"
  done <"$source_keys"

  local signers_target="$HOME/.ssh/allowed_signers"
  if [[ -f "$signers_target" ]] && cmp -s "$tmp_signers" "$signers_target"; then
    rm -f -- "$tmp_signers"
    return 0
  fi

  mv "$tmp_signers" "$signers_target"
  chmod 0644 "$signers_target"
  printf 'ssh-sync-keys: updated %s (%d key(s) for %s)\n' "$signers_target" "$valid_count" "$git_email"
}

target="$HOME/.ssh/authorized_keys"
if [[ -f "$target" ]] && cmp -s "$tmp_file" "$target"; then
  chmod 0600 "$target"
  printf 'ssh-sync-keys: %s already up to date (%d key(s))\n' "$target" "$valid_count"
  sync_allowed_signers "$target"
  exit 0
fi

if [[ -f "$target" ]]; then
  backup="${target}.bak-$(date +%Y%m%dT%H%M%S)"
  cp -p "$target" "$backup"
  chmod 0600 "$backup"
fi

mv "$tmp_file" "$target"
chmod 0600 "$target"
trap - EXIT
printf 'ssh-sync-keys: updated %s (%d key(s))\n' "$target" "$valid_count"
sync_allowed_signers "$target"
