#!/usr/bin/env bash
# Enroll a workstation into the two-tier SSH and fnox architecture in one command:
#   1. Generates ~/.config/fnox/workstations-age.txt (`age1pq1...`) if missing.
#   2. Provisions Tier-1 & Tier-2 hardware SSH keys via conf.d/git/ssh-setup.sh.
#   3. Registers the Tier-1 key on GitHub via `gh ssh-key add` if authenticated.
#   4. Prints a single copy-pasteable `mise run host:admit` command.
#
# Flags:
#   --no-github   Skip automatic GitHub SSH key registration
#   --force       Re-export existing macOS Secure Enclave stubs

set -euo pipefail

no_github=0
force_args=()

for arg in "$@"; do
  case "$arg" in
    --no-github) no_github=1 ;;
    --force) force_args+=(--force) ;;
    -h | --help)
      sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'host-enroll: unknown argument: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host_short="$(hostname -s)"
os_name="$(uname -s)"

find_age_keygen() {
  if command -v age-keygen >/dev/null 2>&1; then
    command -v age-keygen
    return
  fi
  if [[ -x "$HOME/.local/share/mise/shims/age-keygen" ]]; then
    printf '%s\n' "$HOME/.local/share/mise/shims/age-keygen"
    return
  fi
  if command -v mise >/dev/null 2>&1; then
    mise which age-keygen 2>/dev/null || true
  fi
}

# 1. Provision Tier-1 workstation fnox age identity
age_dir="$HOME/.config/fnox"
age_key="$age_dir/workstations-age.txt"
mkdir -p "$age_dir"
chmod 0700 "$age_dir"

if [[ -f "$age_key" ]]; then
  printf '==> Found existing workstation age key: %s\n' "$age_key"
else
  age_keygen_bin="$(find_age_keygen || true)"
  if [[ -z "$age_keygen_bin" ]]; then
    printf 'host-enroll: age-keygen not found (run "mise install" first)\n' >&2
    exit 1
  fi
  printf '==> Generating post-quantum workstation age key: %s\n' "$age_key"
  "$age_keygen_bin" -o "$age_key" >/dev/null 2>&1
  chmod 0600 "$age_key"
fi

age_pub="$(awk '/^# public key:/ { print $NF; exit }' "$age_key")"
if [[ ! "$age_pub" =~ ^age1pq1[0-9a-z]+$ ]]; then
  printf 'host-enroll: expected post-quantum age1pq1... public key in %s, got "%s"\n' "$age_key" "$age_pub" >&2
  exit 1
fi
printf '==> Workstation age recipient (%s): %s\n\n' "$host_short" "$age_pub"

# 2. Provision hardware-backed Tier-1 & Tier-2 SSH keys
bash "${script_dir}/ssh-setup.sh" "${force_args[@]}"

case "$os_name" in
  Darwin)
    tier1_pub_file="$HOME/.ssh/id_se_tier1.pub"
    tier2_pub_file="$HOME/.ssh/id_se_nineveh.pub"
    ;;
  Linux)
    tier1_pub_file="$HOME/.ssh/id_tpm_tier1.pub"
    tier2_pub_file="$HOME/.ssh/id_tpm_nineveh.pub"
    ;;
  *)
    printf 'host-enroll: unsupported OS: %s\n' "$os_name" >&2
    exit 1
    ;;
esac

tier1_pub="$(<"$tier1_pub_file")"
tier2_pub="$(<"$tier2_pub_file")"
tier1_blob="$(awk '{print $2}' "$tier1_pub_file")"

# 3. Register Tier-1 SSH key on GitHub for both authentication and commit signing
if ((no_github == 0)); then
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    gh_keys="$(gh ssh-key list 2>/dev/null || true)"
    for key_type in authentication signing; do
      if awk -F'\t' -v blob="$tier1_blob" -v ktype="$key_type" '
        $5 == ktype && index($2, blob) > 0 { found = 1 }
        END { exit(found ? 0 : 1) }
      ' <<<"$gh_keys"; then
        printf '\n==> GitHub: Tier-1 %s key already registered.\n' "$key_type"
      else
        printf '\n==> GitHub: uploading Tier-1 %s key (%s-tier1)...\n' "$key_type" "$host_short"
        gh ssh-key add "$tier1_pub_file" --title "${host_short}-tier1" --type "$key_type"
      fi
    done
  else
    printf '\n==> GitHub: gh not authenticated yet; after "gh auth login", run:\n'
    printf '  gh ssh-key add %s --title "%s-tier1" --type authentication\n' "$tier1_pub_file" "$host_short"
    printf '  gh ssh-key add %s --title "%s-tier1" --type signing\n' "$tier1_pub_file" "$host_short"
  fi
fi

# 4. Print a single copy-pasteable admission command for any enrolled workstation
printf '\n==> Run this on an enrolled workstation (or right here when seeding [providers.workstations]):\n\n'
printf "mise run host:admit -- \\\\\n"
printf "  --host '%s' \\\\\n" "$host_short"
printf "  --age '%s' \\\\\n" "$age_pub"
printf "  --tier1 '%s' \\\\\n" "$tier1_pub"
printf "  --tier2 '%s'\n" "$tier2_pub"
