#!/usr/bin/env bash
# Minimal pinentry-backed SSH_ASKPASS helper for Omarchy / Hyprland.
# Used by ssh-tpm-agent (running under systemd --user without a TTY) to prompt
# for PIN-protected Tier-2 TPM keys such as ~/.ssh/id_tpm_nineveh.tpm.

set -euo pipefail

prompt="${*:-Enter SSH passphrase:}"

pick_pinentry() {
  if [[ (-n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}") && -x /usr/bin/pinentry-gtk ]]; then
    printf '%s\n' /usr/bin/pinentry-gtk
  elif command -v pinentry >/dev/null 2>&1; then
    command -v pinentry
  else
    printf 'ssh-askpass: no pinentry binary found\n' >&2
    exit 1
  fi
}

# Assuan percent-encoding for SETDESC
assuan_escape() {
  local s="$1"
  s="${s//%/%25}"
  s="${s//$'\r'/%0D}"
  s="${s//$'\n'/%0A}"
  printf '%s' "$s"
}

# Assuan percent-decoding for D <payload>
assuan_unescape() {
  local s="$1"
  local out=""
  while [[ "$s" =~ ^([^%]*)%([0-9A-Fa-f]{2})(.*)$ ]]; do
    out+="${BASH_REMATCH[1]}$(printf '%b' "\\x${BASH_REMATCH[2]}")"
    s="${BASH_REMATCH[3]}"
  done
  printf '%s%s' "$out" "$s"
}

pinentry_bin="$(pick_pinentry)"
desc="$(assuan_escape "$prompt")"

if [[ "${SSH_ASKPASS_PROMPT:-}" == "confirm" ]]; then
  output="$(
    printf 'SETTITLE SSH Confirmation\nSETDESC %s\nCONFIRM\nBYE\n' "$desc" |
      "$pinentry_bin" 2>/dev/null
  )" || exit 1
  if grep -Eq '^ERR ' <<<"$output"; then
    exit 1
  fi
  exit 0
fi

output="$(
  printf 'SETTITLE SSH Passphrase\nSETDESC %s\nSETPROMPT PIN:\nGETPIN\nBYE\n' "$desc" |
    "$pinentry_bin" 2>/dev/null
)" || exit 1

pin=""
saw_data=0
while IFS= read -r line; do
  case "$line" in
    D\ *)
      pin="${line#D }"
      saw_data=1
      ;;
    ERR\ *)
      exit 1
      ;;
  esac
done <<<"$output"

if ((saw_data == 0)); then
  # Empty passphrase accepted (OK after GETPIN with no D line) vs cancelled (ERR above)
  grep -Eq '^OK' <<<"$output" || exit 1
  printf '\n'
  exit 0
fi

assuan_unescape "$pin"
printf '\n'
