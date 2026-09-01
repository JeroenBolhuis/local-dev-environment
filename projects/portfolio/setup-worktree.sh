#!/usr/bin/env bash

set -Eeuo pipefail

project_root="$(git rev-parse --show-toplevel)"
main_worktree="${T3CODE_PROJECT_ROOT:-$project_root}"
project_root="$(readlink -f "$project_root")"
main_worktree="$(readlink -f "$main_worktree")"
cd "$project_root"

slugify() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed -E 's|[^a-z0-9]+|-|g; s/^-+//; s/-+$//; s/-+/-/g' \
        | cut -c1-44
}

if [[ "$project_root" == "$main_worktree" ]]; then
    slug="main"
else
    branch="$(git branch --show-current)"
    if [[ -z "$branch" ]]; then
        branch="detached-$(git rev-parse --short=8 HEAD)"
    fi
    slug="$(slugify "$branch")"
    [[ -n "$slug" ]] || slug="worktree"
fi

sites_dir="${XDG_DATA_HOME:-$HOME/.local/share}/portfolio/sites"
site_link="$sites_dir/$slug"
if [[ -L "$site_link" && "$(readlink -f "$site_link" || true)" != "$project_root" ]]; then
    slug="${slug}-$(printf '%s' "$project_root" | sha256sum | cut -c1-7)"
    site_link="$sites_dir/$slug"
fi

machine="$(slugify "$(hostname -s)")"
[[ -n "$machine" ]] || { printf 'Could not derive a hostname slug.\n' >&2; exit 1; }
app_url="http://${slug}.portfolio.${machine}.jeroen-bolhuis.nl"
database_path="$project_root/database/database.sqlite"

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
    if [[ "$project_root" != "$main_worktree" && -f "$main_worktree/.env" ]]; then
        cp "$main_worktree/.env" .env
    else
        cp .env.example .env
    fi
    env_was_created=true
fi

set_env APP_ENV local
set_env APP_DEBUG true
set_env APP_URL "$app_url"
set_env DB_CONNECTION sqlite
set_env DB_DATABASE "$database_path"
set_env SESSION_DRIVER file
set_env SESSION_DOMAIN null
set_env CACHE_STORE file
set_env CACHE_PREFIX "portfolio_${slug}_cache_"
set_env QUEUE_CONNECTION sync
set_env MAIL_MAILER log
[[ "$env_was_created" == false ]] || set_env APP_KEY ""

mkdir -p "$sites_dir" database
touch "$database_path"
ln -sfn "$project_root" "$site_link"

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

php artisan migrate --force --no-interaction
php artisan storage:link --force --no-interaction
php artisan optimize:clear

if command -v setfacl >/dev/null 2>&1; then
    ancestor="$project_root"
    while [[ "$ancestor" != / && "$ancestor" != "$HOME" ]]; do
        setfacl -m u:www-data:x "$ancestor"
        ancestor="$(dirname "$ancestor")"
    done
    setfacl -R -m u:www-data:rX public
    setfacl -R -d -m u:www-data:rX public
fi

printf '\nReady: %s\nSQLite: %s\n' "$app_url" "$database_path"
