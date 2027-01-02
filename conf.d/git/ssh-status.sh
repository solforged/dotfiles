#!/usr/bin/env bash
# Audit hardware-backed two-tier SSH, sshd hardening, Git push guardrails, and fnox keys.

set -euo pipefail

os_name="$(uname -s)"
host_short="$(hostname -s)"

show_key() {
  local label="$1"
  local pub="$2"
  if [[ -f "$pub" ]]; then
    printf '  %-18s %s\n' "$label:" "$(ssh-keygen -lf "$pub" 2>/dev/null || printf 'present (%s)' "$pub")"
  else
    printf '  %-18s MISSING (%s)\n' "$label:" "$pub"
  fi
}

printf '==> Host: %s (%s)\n' "$host_short" "$os_name"
printf '==> Agent / Environment\n'
printf '  %-18s %s\n' "SSH_AUTH_SOCK:" "${SSH_AUTH_SOCK:-<unset>}"

if [[ "$os_name" == "Darwin" ]]; then
  launchd_sock="$(launchctl getenv SSH_AUTH_SOCK 2>/dev/null || true)"
  printf '  %-18s %s\n' "launchd sock:" "${launchd_sock:-<default>}"
fi

printf '\n==> Hardware & Break-Glass Keys\n'
if [[ "$os_name" == "Darwin" ]]; then
  show_key "Tier 1 (SE none)" "$HOME/.ssh/id_se_tier1.pub"
  show_key "Tier 2 (SE bio)" "$HOME/.ssh/id_se_nineveh.pub"
  show_key "Break-glass (SK)" "$HOME/.ssh/id_ed25519_sk.pub"

  printf '\n==> macOS Secure Enclave CTK Identities (cert dates do not block SSH login)\n'
  if command -v sc_auth >/dev/null 2>&1; then
    sc_auth list-ctk-identities -t ssh 2>/dev/null || printf '  (none)\n'
  else
    printf '  sc_auth unavailable\n'
  fi
elif [[ "$os_name" == "Linux" ]]; then
  show_key "Tier 1 (TPM none)" "$HOME/.ssh/id_tpm_tier1.pub"
  show_key "Tier 2 (TPM PIN)" "$HOME/.ssh/id_tpm_nineveh.pub"
  show_key "Break-glass (SK)" "$HOME/.ssh/id_ed25519_sk.pub"

  printf '\n==> ssh-tpm-agent\n'
  tpm_sock="${XDG_RUNTIME_DIR:-}/ssh-tpm-agent.sock"
  if [[ -n "${XDG_RUNTIME_DIR:-}" && -S "$tpm_sock" ]]; then
    printf '  %-18s live (%s)\n' "Socket:" "$tpm_sock"
    SSH_AUTH_SOCK="$tpm_sock" ssh-add -l 2>&1 | sed 's/^/  /' || true
  else
    printf '  %-18s not running (%s)\n' "Socket:" "$tpm_sock"
  fi
fi

printf '\n==> ControlMaster Multiplexing (~/.ssh/cm)\n'
if [[ -d "$HOME/.ssh/cm" ]]; then
  found_cm=0
  for sock in "$HOME/.ssh/cm"/cm-*; do
    [[ -S "$sock" ]] || continue
    printf '  active: %s\n' "$sock"
    found_cm=1
  done
  if ((found_cm == 0)); then
    printf '  (no active multiplexed sessions)\n'
  fi
else
  printf '  MISSING directory ~/.ssh/cm (run "mise bootstrap" or "mise run ssh:setup")\n'
fi

printf '\n==> Inbound SSH Hardening & Authorized Keys\n'
for cfg in /etc/ssh/sshd_config.d/90-workstation.conf /etc/ssh/sshd_config.d/90-nas.conf; do
  if [[ -f "$cfg" ]]; then
    printf '  %-18s present (%s)\n' "sshd drop-in:" "$cfg"
  fi
done

if [[ "$os_name" == "Darwin" ]]; then
  if [[ -f /etc/pf.anchors/dotfiles.ssh-tailnet ]]; then
    printf '  %-18s present (/etc/pf.anchors/dotfiles.ssh-tailnet)\n' "PF anchor:"
  else
    printf '  %-18s MISSING (/etc/pf.anchors/dotfiles.ssh-tailnet)\n' "PF anchor:"
  fi
fi

for ak in "$HOME/.ssh/authorized_keys" "/etc/ssh/authorized_keys.d/$(id -un)"; do
  if [[ -r "$ak" ]]; then
    count="$(grep -cvE '^[[:space:]]*(#|$)' "$ak" || true)"
    printf '  %-18s %s key(s) in %s\n' "authorized_keys:" "$count" "$ak"
  fi
done

printf '\n==> Git Policy & Push Guardrails\n'
printf '  %-18s %s\n' "commit.gpgsign:" "$(git config --get commit.gpgsign 2>/dev/null || printf '<unset>')"
printf '  %-18s %s\n' "user.signingkey:" "$(git config --get user.signingkey 2>/dev/null || printf '<unset>')"
printf '  %-18s %s\n' "gpg.ssh.program:" "$(git config --get gpg.ssh.program 2>/dev/null || printf '<unset>')"
if [[ -r "$HOME/.ssh/allowed_signers" ]]; then
  signer_count="$(grep -cvE '^[[:space:]]*(#|$)' "$HOME/.ssh/allowed_signers" || true)"
  printf '  %-18s %s key(s) in %s\n' "allowed_signers:" "$signer_count" "$HOME/.ssh/allowed_signers"
fi
printf '  %-18s %s\n' "push-guard hook:" "$(git config --get hook.push-guard.command 2>/dev/null || printf '<unset>')"
printf '  %-18s %s\n' "gitleaks:" "$(command -v gitleaks 2>/dev/null || printf 'MISSING')"

printf '\n==> fnox Two-Tier Age Keys\n'
for age_key in "$HOME/.config/fnox/workstations-age.txt" "$HOME/.config/fnox/age.txt" /etc/mise/fnox-age.txt; do
  if [[ -r "$age_key" ]]; then
    printf '  %-18s present (%s)\n' "age identity:" "$age_key"
  fi
done
