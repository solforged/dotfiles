#!/usr/bin/env bash
set -euo pipefail

backup_dir="/tank/backups/postgres"
container="nas-immich-postgres"
retention_days=30

running="$(docker inspect --format '{{.State.Running}}' "${container}" 2>/dev/null || true)"
if [[ "${running}" != "true" ]]; then
  echo "Container ${container} is not running; aborting backup." >&2
  exit 1
fi

install -d -m 0750 -o root -g root "${backup_dir}"

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
tmp_file="${backup_dir}/.immich-${timestamp}.sql.zst.tmp"
final_file="${backup_dir}/immich-${timestamp}.sql.zst"

trap 'rm -f "${tmp_file}"' EXIT

docker exec "${container}" pg_dumpall --clean --if-exists --username=immich |
  zstd -T0 --quiet -o "${tmp_file}"

chmod 0640 "${tmp_file}"
mv "${tmp_file}" "${final_file}"
trap - EXIT

find "${backup_dir}" -maxdepth 1 -type f -name 'immich-*.sql.zst' -mtime "+${retention_days}" -delete
