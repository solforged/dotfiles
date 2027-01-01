#!/usr/bin/env bash
set -euo pipefail

manifest_dir="/etc/nas/tailscale-services.d"

ready=0
for _ in $(seq 1 30); do
  if tailscale status --json 2>/dev/null | jq -e '.BackendState == "Running"' >/dev/null; then
    ready=1
    break
  fi
  sleep 1
done

if [[ "${ready}" -ne 1 ]]; then
  echo "tailscaled is not in Running state after 30s" >&2
  exit 1
fi

declare -A desired_port=()
declare -A desired_target=()

shopt -s nullglob
for file in "${manifest_dir}"/*.tsv; do
  while IFS=$'\t' read -r name port target; do
    [[ -z "${name}" || "${name}" == \#* ]] && continue
    if [[ ! "${name}" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
      echo "Invalid Tailscale Service name '${name}' in ${file}" >&2
      exit 1
    fi
    if [[ ! "${port}" =~ ^[0-9]+$ ]]; then
      echo "Invalid port '${port}' for '${name}' in ${file}" >&2
      exit 1
    fi
    case "${target}" in
      http://* | https://* | https+insecure://* | unix:*) ;;
      *)
        echo "Invalid target '${target}' for '${name}' in ${file}" >&2
        exit 1
        ;;
    esac
    svc="svc:${name}"
    desired_port["${svc}"]="${port}"
    desired_target["${svc}"]="${target}"
  done <"${file}"
done

# Clear stale svc:* entries removed from config without touching node-level serve.
while IFS= read -r existing; do
  [[ -z "${existing}" ]] && continue
  if [[ -z "${desired_target[${existing}]+x}" ]]; then
    tailscale serve clear "${existing}"
  fi
done < <(tailscale serve status --json | jq -r '.Services // {} | keys[]')

for svc in "${!desired_target[@]}"; do
  tailscale serve --bg --service="${svc}" --https="${desired_port[${svc}]}" "${desired_target[${svc}]}"
done
