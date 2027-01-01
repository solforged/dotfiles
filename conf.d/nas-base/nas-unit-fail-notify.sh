#!/usr/bin/env bash
set -euo pipefail

unit="${1:-unknown}"
journalctl -u "${unit}" -n 20 --no-pager 2>&1 |
  /usr/local/lib/nas/nas-ntfy-send.sh \
    "nineveh unit failed: ${unit}" \
    "high" \
    "rotating_light"
