#!/usr/bin/env bash
set -euo pipefail

state_file="/run/nas-ecc-state"
corrected_total=0
uncorrected_total=0

for mc in /sys/devices/system/edac/mc/mc*; do
  [[ -d "${mc}" ]] || continue
  corrected="$(cat "${mc}/ce_count" 2>/dev/null || echo 0)"
  uncorrected="$(cat "${mc}/ue_count" 2>/dev/null || echo 0)"
  corrected_total=$((corrected_total + corrected))
  uncorrected_total=$((uncorrected_total + uncorrected))
done

prev_corrected=0
prev_uncorrected=0
if [[ -f "${state_file}" ]]; then
  read -r prev_corrected prev_uncorrected <"${state_file}" || true
fi

printf '%s %s\n' "${corrected_total}" "${uncorrected_total}" >"${state_file}"

if ((uncorrected_total > prev_uncorrected)); then
  printf 'Uncorrected ECC errors increased: %s -> %s (corrected total: %s)\n' \
    "${prev_uncorrected}" "${uncorrected_total}" "${corrected_total}" |
    /usr/local/lib/nas/nas-ntfy-send.sh \
      "nineveh ECC: UNCORRECTED memory error" \
      "urgent" \
      "rotating_light,memory"
elif ((corrected_total > prev_corrected)); then
  printf 'Corrected ECC errors increased: %s -> %s (uncorrected total: %s)\n' \
    "${prev_corrected}" "${corrected_total}" "${uncorrected_total}" |
    /usr/local/lib/nas/nas-ntfy-send.sh \
      "nineveh ECC: corrected memory error" \
      "high" \
      "warning,memory"
fi
