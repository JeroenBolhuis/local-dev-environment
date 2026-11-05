#!/usr/bin/env bash
# Private backups on the VPS; no external storage subscription.
set -euo pipefail
umask 077
backup_dir=/var/backups/wealth-dashboard
install -d -m 700 "$backup_dir"
work_dir="$(mktemp -d "$backup_dir/.staging.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
wealth-compose exec -T db pg_dump -U sure -d sure_production --format=custom > "$work_dir/database.dump"
cp -a /etc/wealth-dashboard "$work_dir/config"
wealth-compose exec -T web tar -C /rails/storage -czf - . > "$work_dir/storage.tar.gz"
tar -C "$work_dir" -czf "$backup_dir/wealth-$(date -u +%Y%m%dT%H%M%SZ).tar.gz" .
find "$backup_dir" -maxdepth 1 -type f -name 'wealth-*.tar.gz' -mtime +14 -delete
printf 'Wealth dashboard backup completed.\n'
