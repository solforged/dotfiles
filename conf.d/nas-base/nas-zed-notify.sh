#!/usr/bin/env bash
set -euo pipefail

subject="${1:-nineveh ZFS event}"
exec /usr/local/lib/nas/nas-ntfy-send.sh \
  "nineveh ZFS: ${subject}" \
  "urgent" \
  "floppy_disk,warning"
