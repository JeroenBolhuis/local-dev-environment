#!/usr/bin/env bash
# Restore the latest private dump into a disposable database, then remove only it.
set -euo pipefail
umask 077
backup_file="$(find /var/backups/wealth-dashboard -maxdepth 1 -name 'wealth-*.tar.gz' -type f | sort | tail -n 1)"
[[ -n "$backup_file" ]] || { printf 'No backup found.\n' >&2; exit 1; }
work_dir="$(mktemp -d /var/backups/wealth-dashboard/.restore.XXXXXX)"
restore_db="wealth_restore_$(date +%s)_$RANDOM"
created=0
cleanup() {
  if [[ "$created" == 1 ]]; then wealth-compose exec -T db dropdb -U sure "$restore_db"; fi
  rm -rf "$work_dir"
}
trap cleanup EXIT
tar -xzf "$backup_file" -C "$work_dir" ./database.dump
wealth-compose exec -T db createdb -U sure "$restore_db"
created=1
wealth-compose exec -T db pg_restore --exit-on-error --no-owner -U sure -d "$restore_db" < "$work_dir/database.dump"
wealth-compose exec -T db psql -U sure -d "$restore_db" -v ON_ERROR_STOP=1 -Atc "SELECT count(*) FROM schema_migrations;"
printf 'Backup restored and schema read successfully in a disposable database.\n'
