#!/usr/bin/env bash
set -euo pipefail

NTFY_URL="http://127.0.0.1:2586/nineveh-alerts"
if [[ -r /etc/nas/alerts.env ]]; then
  # shellcheck disable=SC1091
  source /etc/nas/alerts.env
fi

title="${1:-nineveh alert}"
priority="${2:-high}"
tags="${3:-warning}"
body="$(cat)"

curl -fsS --max-time 10 \
  -H "Title: ${title}" \
  -H "Priority: ${priority}" \
  -H "Tags: ${tags}" \
  --data-binary "${body}" \
  "${NTFY_URL}" >/dev/null || true
