#!/usr/bin/env bash

set -Eeuo pipefail

project_root="$(git rev-parse --show-toplevel)"
main_worktree="${T3CODE_PROJECT_ROOT:?T3CODE_PROJECT_ROOT is not set}"
cd "$project_root"

resolved_project_root="$(readlink -f "$project_root")"
resolved_main_worktree="$(readlink -f "$main_worktree")"
if [[ "$resolved_project_root" == "$resolved_main_worktree" ]]; then
    printf 'Refusing to run worktree setup in the main project directory: %s\n' "$project_root" >&2
    exit 0
fi

branch="$(git branch --show-current)"
if [[ -z "$branch" ]]; then
    branch="detached-$(git rev-parse --short=8 HEAD)"
fi

slug="$(printf '%s' "$branch" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's|[^a-z0-9]+|-|g; s/^-+//; s/-+$//; s/-+/-/g' \
    | cut -c1-44)"
[[ -n "$slug" ]] || slug="worktree"

sites_dir="${XDG_DATA_HOME:-$HOME/.local/share}/recrateam/sites"
site_link="$sites_dir/$slug"
if [[ -L "$site_link" && "$(readlink -f "$site_link" || true)" != "$project_root" ]]; then
    slug="${slug}-$(printf '%s' "$project_root" | sha256sum | cut -c1-7)"
    site_link="$sites_dir/$slug"
fi

machine="$(printf '%s' "$(hostname -s)" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's|[^a-z0-9]+|-|g; s/^-+//; s/-+$//; s/-+/-/g')"
app_url="http://${slug}.recrahub.${machine}.jeroen-bolhuis.nl"
database="recrahub_$(printf '%s' "$slug" | tr '-' '_')"
mysql_config="${XDG_CONFIG_HOME:-$HOME/.config}/recrateam/mysql.cnf"
[[ -r "$mysql_config" ]] || { printf 'Missing %s\n' "$mysql_config" >&2; exit 1; }

mysql_user="$(php -r '$config = parse_ini_file($argv[1], true, INI_SCANNER_RAW); echo $config["client"]["user"] ?? "";' "$mysql_config")"
mysql_password="$(php -r '$config = parse_ini_file($argv[1], true, INI_SCANNER_RAW); echo $config["client"]["password"] ?? "";' "$mysql_config")"
[[ -n "$mysql_user" ]] || { printf 'Missing MySQL user in %s\n' "$mysql_config" >&2; exit 1; }
[[ -n "$mysql_password" ]] || { printf 'Missing MySQL password in %s\n' "$mysql_config" >&2; exit 1; }

set_env() {
    local key="$1" value="$2" escaped
    escaped="$(printf '%s' "$value" | sed 's/[&|\\]/\\&/g')"
    if grep -q "^${key}=" .env; then
        sed -i "s|^${key}=.*|${key}=${escaped}|" .env
    else
        printf '\n%s=%s\n' "$key" "$value" >> .env
    fi
}

printf 'Setting up %s\n' "$app_url"
env_was_created=false
if [[ ! -f .env ]]; then
    if [[ -f "$main_worktree/.env" ]]; then
        cp "$main_worktree/.env" .env
    else
        cp .env.example .env
    fi
    env_was_created=true
fi

set_env APP_ENV local
set_env APP_TIMEZONE UTC
set_env APP_DEBUG true
set_env APP_URL "$app_url"
set_env DB_CONNECTION mysql
set_env DB_HOST 127.0.0.1
set_env DB_PORT 3306
set_env DB_DATABASE "$database"
set_env DB_USERNAME "$mysql_user"
set_env DB_PASSWORD "$mysql_password"
set_env SESSION_DOMAIN null
set_env CACHE_STORE redis
set_env CACHE_PREFIX "${database}_cache_"
set_env REDIS_PREFIX "${database}_redis_"
set_env QUEUE_CONNECTION database
set_env MAIL_MAILER log
[[ "$env_was_created" == false ]] || set_env APP_KEY ""

mkdir -p "$sites_dir"
ln -sfn "$project_root" "$site_link"

mysql --defaults-extra-file="$mysql_config" \
    -e "CREATE DATABASE IF NOT EXISTS \`${database}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
table_count="$(mysql --defaults-extra-file="$mysql_config" --batch --skip-column-names \
    -e "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = '${database}'")"

composer install --no-interaction --prefer-dist &
composer_pid=$!
npm ci --no-audit --no-fund &
npm_pid=$!
status=0
wait "$composer_pid" || status=$?
wait "$npm_pid" || status=$?
[[ "$status" == 0 ]] || exit "$status"

if [[ -z "$(sed -n 's/^APP_KEY=//p' .env | tail -1)" ]]; then
    php artisan key:generate --force --no-interaction
fi
npm run build

cloned=false
if [[ "$table_count" == 0 ]]; then
    main_database="recrahub_main"
    main_table_count="$(mysql --defaults-extra-file="$mysql_config" --batch --skip-column-names \
        -e "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = '${main_database}'")"
    if [[ "$main_table_count" != 0 ]]; then
        printf 'Cloning %s into %s\n' "$main_database" "$database"
        mysqldump --defaults-extra-file="$mysql_config" \
            --single-transaction --quick --skip-lock-tables --no-tablespaces \
            "$main_database" \
            | mysql --defaults-extra-file="$mysql_config" "$database"
        cloned=true
    fi
fi
if [[ "$table_count" == 0 && "$cloned" == false ]]; then
    php artisan migrate --seed --force --no-interaction
else
    php artisan migrate --force --no-interaction
fi

php artisan storage:link --force --no-interaction
php artisan optimize:clear --except=cache

ancestor="$project_root"
while [[ "$ancestor" != / && "$ancestor" != "$HOME" ]]; do
    setfacl -m u:www-data:x "$ancestor"
    ancestor="$(dirname "$ancestor")"
done
setfacl -R -m u:www-data:rX public storage/app/public
setfacl -R -d -m u:www-data:rX public storage/app/public

systemctl --user enable --now "recrateam-queue@${slug}.service"
printf '\nReady: %s\nDatabase: %s\n' "$app_url" "$database"
