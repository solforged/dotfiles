#!/usr/bin/env bash
set -euo pipefail

state_file="/run/nas-compose-health-state"

command -v docker >/dev/null 2>&1 || exit 0
docker info >/dev/null 2>&1 || exit 0

# Inspect all containers belonging to nas-* Compose projects.
# Ignore clean one-shot exits (ExitCode == 0 and RestartPolicy == no).
problems="$(
  docker ps -a --filter 'label=com.docker.compose.project' --format '{{.Names}}' |
    while IFS= read -r name; do
      [[ -z "${name}" ]] && continue
      project="$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' "${name}" 2>/dev/null || true)"
      case "${project}" in
        nas-*) ;;
        *) continue ;;
      esac
      status="$(docker inspect --format '{{.State.Status}}' "${name}" 2>/dev/null || echo unknown)"
      health="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "${name}" 2>/dev/null || echo none)"
      exit_code="$(docker inspect --format '{{.State.ExitCode}}' "${name}" 2>/dev/null || echo 0)"
      restart_policy="$(docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' "${name}" 2>/dev/null || echo "")"

      if [[ "${status}" == "exited" && "${exit_code}" == "0" && "${restart_policy}" == "no" ]]; then
        continue
      fi

      if [[ "${status}" != "running" ]]; then
        printf '%s: status=%s exit=%s\n' "${name}" "${status}" "${exit_code}"
      elif [[ "${health}" == "unhealthy" ]]; then
        printf '%s: status=%s health=%s\n' "${name}" "${status}" "${health}"
      fi
    done | sort
)"

prev=""
if [[ -f "${state_file}" ]]; then
  prev="$(cat "${state_file}")"
fi

if [[ "${problems}" == "${prev}" ]]; then
  exit 0
fi

printf '%s' "${problems}" >"${state_file}"

if [[ -n "${problems}" ]]; then
  printf 'Unhealthy or stopped Compose containers on nineveh:\n\n%s\n' "${problems}" |
    /usr/local/lib/nas/nas-ntfy-send.sh \
      "nineveh container health alert" \
      "high" \
      "whale,rotating_light"
elif [[ -n "${prev}" ]]; then
  printf 'All monitored nas-* Docker Compose containers are healthy again.\n' |
    /usr/local/lib/nas/nas-ntfy-send.sh \
      "nineveh containers recovered" \
      "default" \
      "whale,white_check_mark"
fi
