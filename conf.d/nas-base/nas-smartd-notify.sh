#!/usr/bin/env bash
set -euo pipefail

subject="${SMARTD_SUBJECT:-SMART alert on ${SMARTD_DEVICE:-unknown}}"
{
  printf 'Device: %s\n' "${SMARTD_DEVICE:-unknown}"
  printf 'Type: %s\n' "${SMARTD_FAILTYPE:-unknown}"
  printf '%s\n' "${SMARTD_MESSAGE:-no details}"
} | /usr/local/lib/nas/nas-ntfy-send.sh \
  "nineveh SMART: ${subject}" \
  "urgent" \
  "hard_drive,rotating_light"
