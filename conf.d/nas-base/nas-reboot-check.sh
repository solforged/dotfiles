#!/usr/bin/env bash
set -euo pipefail

marker="/run/nas-reboot-alerted"

if [[ ! -f /var/run/reboot-required ]]; then
  rm -f "${marker}"
  exit 0
fi

if [[ -f "${marker}" ]]; then
  exit 0
fi

pkgs="(package list unavailable)"
if [[ -r /var/run/reboot-required.pkgs ]]; then
  pkgs="$(cat /var/run/reboot-required.pkgs)"
fi

{
  printf 'Ubuntu security updates require a reboot on nineveh.\n\nPackages:\n%s\n' "${pkgs}"
} | /usr/local/lib/nas/nas-ntfy-send.sh \
  "nineveh reboot required" \
  "default" \
  "arrows_counterclockwise,package"

touch "${marker}"
