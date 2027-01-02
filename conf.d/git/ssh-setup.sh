#!/usr/bin/env bash
# Provision hardware-backed two-tier SSH keys for this workstation.
#
# macOS (Apple Silicon / Secure Enclave via sc_auth + /usr/lib/ssh-keychain.dylib):
#   - Tier 1 (-t none): ~/.ssh/id_se_tier1 (+ .pub)   workstations, GitHub, agents
#   - Tier 2 (-t bio):  ~/.ssh/id_se_nineveh (+ .pub) nineveh NAS (Touch ID)
#
# Omarchy Linux (TPM 2.0 via ssh-tpm-keygen + ssh-tpm-agent):
#   - Tier 1 (no PIN):  ~/.ssh/id_tpm_tier1.tpm (+ .pub)   workstations, GitHub, agents
#   - Tier 2 (PIN):     ~/.ssh/id_tpm_nineveh.tpm (+ .pub) nineveh NAS (TPM PIN)
#
# Pass --force to re-export existing macOS stubs (never destroys existing hardware keys).

set -euo pipefail

force=0
for arg in "$@"; do
  case "$arg" in
    --force) force=1 ;;
    -h | --help)
      sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'ssh-setup: unknown argument: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

mkdir -p "$HOME/.ssh" "$HOME/.ssh/cm"
chmod 0700 "$HOME/.ssh" "$HOME/.ssh/cm"

host_short="$(hostname -s)"
user_name="$(id -un)"
os_name="$(uname -s)"

ctk_hash_for_label() {
  local label="$1"
  sc_auth list-ctk-identities -t ssh 2>/dev/null | awk -v lbl="$label" '
    NR > 1 && $1 == "p-256-ne" && $4 == lbl { print $2; exit }
  '
}

install_macos_stub() {
  local tmp_dir="$1"
  local expected_fp="$2"
  local dest_priv="$3"
  local comment="$4"

  if [[ -f "$dest_priv" && -f "${dest_priv}.pub" && "$force" -eq 0 ]]; then
    printf '==> Already installed: %s\n' "$dest_priv"
    return 0
  fi

  local pub fp priv key_type key_blob
  for pub in "$tmp_dir"/*.pub; do
    [[ -f "$pub" ]] || continue
    fp="$(ssh-keygen -lf "$pub" | awk '{print $2}')"
    if [[ "$fp" == "$expected_fp" ]]; then
      priv="${pub%.pub}"
      read -r key_type key_blob _ <"$pub"
      install -m 0600 "$priv" "$dest_priv"
      printf '%s %s %s\n' "$key_type" "$key_blob" "$comment" >"${dest_priv}.pub"
      chmod 0644 "${dest_priv}.pub"
      printf '==> Installed stub: %s (%s)\n' "$dest_priv" "$fp"
      return 0
    fi
  done

  printf 'ssh-setup: could not locate exported stub for fingerprint %s\n' "$expected_fp" >&2
  return 1
}

setup_macos() {
  if ! command -v sc_auth >/dev/null 2>&1 || [[ ! -r /usr/lib/ssh-keychain.dylib ]]; then
    printf 'ssh-setup: macOS sc_auth or /usr/lib/ssh-keychain.dylib not available\n' >&2
    exit 1
  fi

  local tier1_fp tier2_fp
  tier1_fp="$(ctk_hash_for_label "ssh-tier1" || true)"
  if [[ -z "$tier1_fp" ]]; then
    printf '==> Creating Tier-1 Secure Enclave key (ssh-tier1, -t none)...\n'
    sc_auth create-ctk-identity -l "ssh-tier1" -k p-256-ne -t none -N "ssh-tier1"
    tier1_fp="$(ctk_hash_for_label "ssh-tier1" || true)"
  else
    printf '==> Found existing Secure Enclave key ssh-tier1 (%s)\n' "$tier1_fp"
  fi

  tier2_fp="$(ctk_hash_for_label "ssh-nineveh" || true)"
  if [[ -z "$tier2_fp" ]]; then
    printf '==> Creating Tier-2 Secure Enclave key (ssh-nineveh, -t bio — Touch ID required)...\n'
    sc_auth create-ctk-identity -l "ssh-nineveh" -k p-256-ne -t bio -N "ssh-nineveh"
    tier2_fp="$(ctk_hash_for_label "ssh-nineveh" || true)"
  else
    printf '==> Found existing Secure Enclave key ssh-nineveh (%s)\n' "$tier2_fp"
  fi

  if [[ -z "$tier1_fp" || -z "$tier2_fp" ]]; then
    printf 'ssh-setup: failed to read created CTK identity fingerprints\n' >&2
    exit 1
  fi

  local tmp_dir=""
  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ssh-se-export.XXXXXX")"
  chmod 0700 "$tmp_dir"
  trap 'rm -rf -- "${tmp_dir:-}"' EXIT

  printf '==> Exporting OpenSSH stubs via /usr/lib/ssh-keychain.dylib...\n'
  (
    cd "$tmp_dir"
    ssh-keygen -K -w /usr/lib/ssh-keychain.dylib -N "" >/dev/null
  )

  install_macos_stub "$tmp_dir" "$tier1_fp" "$HOME/.ssh/id_se_tier1" "${user_name}@${host_short}-tier1"
  install_macos_stub "$tmp_dir" "$tier2_fp" "$HOME/.ssh/id_se_nineveh" "${user_name}@${host_short}-nineveh"

  local launchd_sock=""
  launchd_sock="$(launchctl getenv SSH_AUTH_SOCK 2>/dev/null || true)"
  if [[ "$launchd_sock" == *".bitwarden-ssh-agent.sock"* ]]; then
    printf '==> Clearing retired Bitwarden SSH_AUTH_SOCK from launchd...\n'
    launchctl unsetenv SSH_AUTH_SOCK || true
  fi

  printf '\n=== Public keys for %s ===\n' "$host_short"
  printf 'Tier 1 (add to GitHub + fnox FLEET_TIER1_SSH_KEYS):\n  %s\n\n' "$(cat "$HOME/.ssh/id_se_tier1.pub")"
  printf 'Tier 2 (add to fnox NAS_SSH_AUTHORIZED_KEYS):\n  %s\n\n' "$(cat "$HOME/.ssh/id_se_nineveh.pub")"
  printf 'Next steps:\n'
  printf '  gh ssh-key add ~/.ssh/id_se_tier1.pub --title "%s-tier1" --type authentication\n' "$host_short"
  printf '  # Then update FLEET_TIER1_SSH_KEYS (provider: workstations) and NAS_SSH_AUTHORIZED_KEYS (provider: fleet)\n'
}

setup_linux() {
  if ! command -v ssh-tpm-keygen >/dev/null 2>&1; then
    printf 'ssh-setup: ssh-tpm-keygen not found (on Omarchy, run: omarchy security ssh agent)\n' >&2
    exit 1
  fi

  local tier1_base="$HOME/.ssh/id_tpm_tier1"
  local tier2_base="$HOME/.ssh/id_tpm_nineveh"

  if [[ -f "${tier1_base}.tpm" && -f "${tier1_base}.pub" ]]; then
    printf '==> Found existing Tier-1 TPM key: %s.tpm\n' "$tier1_base"
  else
    printf '==> Creating Tier-1 TPM 2.0 key (no passphrase): %s.tpm\n' "$tier1_base"
    ssh-tpm-keygen -f "$tier1_base" -C "${user_name}@${host_short}-tier1" -N ""
  fi

  if [[ -f "${tier2_base}.tpm" && -f "${tier2_base}.pub" ]]; then
    printf '==> Found existing Tier-2 TPM key: %s.tpm\n' "$tier2_base"
  else
    printf '==> Creating Tier-2 TPM 2.0 key (enter a short TPM PIN/passphrase): %s.tpm\n' "$tier2_base"
    ssh-tpm-keygen -f "$tier2_base" -C "${user_name}@${host_short}-nineveh"
  fi

  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload 2>/dev/null || true
    if systemctl --user is-active --quiet ssh-tpm-agent.socket 2>/dev/null || systemctl --user is-active --quiet ssh-tpm-agent.service 2>/dev/null; then
      printf '==> Reloading ssh-tpm-agent to pick up new .tpm keys...\n'
      systemctl --user restart ssh-tpm-agent.service 2>/dev/null || true
    fi
  fi

  printf '\n=== Public keys for %s ===\n' "$host_short"
  printf 'Tier 1 (add to GitHub + fnox FLEET_TIER1_SSH_KEYS):\n  %s\n\n' "$(cat "${tier1_base}.pub")"
  printf 'Tier 2 (add to fnox NAS_SSH_AUTHORIZED_KEYS):\n  %s\n\n' "$(cat "${tier2_base}.pub")"
  printf 'Next steps:\n'
  printf '  gh ssh-key add ~/.ssh/id_tpm_tier1.pub --title "%s-tier1" --type authentication\n' "$host_short"
  printf '  # Then update FLEET_TIER1_SSH_KEYS (provider: workstations) and NAS_SSH_AUTHORIZED_KEYS (provider: fleet)\n'
}

case "$os_name" in
  Darwin) setup_macos ;;
  Linux) setup_linux ;;
  *)
    printf 'ssh-setup: unsupported OS: %s\n' "$os_name" >&2
    exit 1
    ;;
esac
