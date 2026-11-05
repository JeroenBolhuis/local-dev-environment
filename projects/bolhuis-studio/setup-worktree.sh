#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

project_root="$(readlink -f "$(git rev-parse --show-toplevel)")"
main_worktree="$(readlink -f "${T3CODE_PROJECT_ROOT:-$project_root}")"
cd "$project_root"

slugify() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' \
        | sed -E 's|[^a-z0-9]+|-|g; s/^-+//; s/-+$//; s/-+/-/g' \
        | cut -c1-24 | sed 's/-$//'
}

if [[ "$project_root" == "$main_worktree" ]]; then
    slug=main
else
    branch="$(git branch --show-current)"
    [[ -n "$branch" ]] || branch="detached-$(git rev-parse --short=8 HEAD)"
    slug="$(slugify "$branch")"
    [[ -n "$slug" ]] || slug=worktree
fi

sites_dir="${XDG_DATA_HOME:-$HOME/.local/share}/bolhuis-studio/sites"
mkdir -p "$sites_dir"
chmod 0755 "$(dirname "$sites_dir")" "$sites_dir"
site_link="$sites_dir/$slug"
if [[ -L "$site_link" && "$(readlink -f "$site_link" || true)" != "$project_root" ]]; then
    slug="${slug}-$(printf '%s' "$project_root" | sha256sum | cut -c1-7)"
    site_link="$sites_dir/$slug"
fi
if [[ -e "$site_link" && ! -L "$site_link" ]]; then
    printf 'Refusing to replace an existing directory: %s\n' "$site_link" >&2
    exit 1
fi
if [[ -L "$site_link" && "$(readlink -f "$site_link" || true)" != "$project_root" ]]; then
    printf 'Site slug collision: %s\n' "$site_link" >&2
    exit 1
fi

machine="$(hostname -s | tr '[:upper:]' '[:lower:]' | sed -E 's|[^a-z0-9]+|-|g; s/^-+//; s/-+$//; s/-+/-/g')"
[[ -n "$machine" ]] || { printf 'Could not derive a machine hostname.\n' >&2; exit 1; }
app_url="http://${slug}.bolhuis-studio.${machine}.${LOCAL_DEV_PUBLIC_DOMAIN:-jeroen-bolhuis.nl}"
database="bolhuis_studio_$(printf '%s' "$slug" | tr '-' '_')"
testing_database="${database}_testing"
mysql_config="${XDG_CONFIG_HOME:-$HOME/.config}/bolhuis-studio/mysql.cnf"
[[ -r "$mysql_config" ]] || { printf 'Missing %s; run provision-mysql.py first.\n' "$mysql_config" >&2; exit 1; }

printf 'Setting up %s\n' "$app_url"
if [[ ! -f .env ]]; then
    if [[ "$project_root" != "$main_worktree" && -f "$main_worktree/.env" ]]; then
        cp "$main_worktree/.env" .env
        sed -i 's/^APP_KEY=.*/APP_KEY=/' .env
    else
        cp .env.example .env
    fi
fi
chmod 0600 .env

# Keep credential values out of shell arguments, logs, and version control.
php -r '
    $client = parse_ini_file($argv[1], true, INI_SCANNER_RAW)["client"];
    $values = [
        "APP_ENV" => "local", "APP_DEBUG" => "true", "APP_URL" => $argv[2],
        "DB_CONNECTION" => "mysql", "DB_HOST" => $client["host"], "DB_PORT" => $client["port"],
        "DB_DATABASE" => $argv[3], "DB_USERNAME" => $client["user"], "DB_PASSWORD" => $client["password"],
        "DB_URL" => "", "SESSION_DRIVER" => "file", "SESSION_DOMAIN" => "null",
        "CACHE_STORE" => "file", "CACHE_PREFIX" => $argv[3]."_cache_",
        "QUEUE_CONNECTION" => "sync", "MAIL_MAILER" => "log",
    ];
    $source = file_get_contents(".env");
    foreach ($values as $key => $value) {
        $line = $key."=".json_encode((string) $value, JSON_UNESCAPED_SLASHES);
        $pattern = "/^".$key."=.*$/m";
        $source = preg_match($pattern, $source)
            ? preg_replace_callback($pattern, fn () => $line, $source)
            : $source."\n".$line."\n";
    }
    file_put_contents(".env", $source);
' "$mysql_config" "$app_url" "$database"

mysql --defaults-extra-file="$mysql_config" \
    -e "CREATE DATABASE IF NOT EXISTS \`${database}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
        CREATE DATABASE IF NOT EXISTS \`${testing_database}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
table_count="$(mysql --defaults-extra-file="$mysql_config" --batch --skip-column-names \
    -e "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = '${database}'")"
if [[ "$slug" != main && "$table_count" == 0 ]]; then
    main_table_count="$(mysql --defaults-extra-file="$mysql_config" --batch --skip-column-names \
        -e "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = 'bolhuis_studio_main'")"
    if [[ "$main_table_count" != 0 ]]; then
        printf 'Cloning the main local database into %s\n' "$database"
        mysqldump --defaults-extra-file="$mysql_config" --single-transaction --quick \
            --skip-lock-tables --no-tablespaces bolhuis_studio_main \
            | mysql --defaults-extra-file="$mysql_config" "$database"
    fi
fi

composer install --no-interaction --prefer-dist &
composer_pid=$!
npm ci --no-audit --no-fund &
npm_pid=$!
status=0
wait "$composer_pid" || status=$?
wait "$npm_pid" || status=$?
[[ "$status" == 0 ]] || exit "$status"
php artisan config:clear --no-interaction
if [[ -z "$(sed -n 's/^APP_KEY=//p' .env | tail -1)" ]]; then
    php artisan key:generate --force --no-interaction
fi

php -r '
    require "vendor/autoload.php";
    $client = parse_ini_file($argv[1], true, INI_SCANNER_RAW)["client"];
    $environment = Dotenv\Dotenv::parse(file_get_contents(".env"));
    $values = ["APP_ENV" => "testing", "APP_KEY" => $environment["APP_KEY"] ?? "",
        "DB_CONNECTION" => "mysql", "DB_HOST" => $client["host"], "DB_PORT" => $client["port"],
        "DB_DATABASE" => $argv[2], "DB_USERNAME" => $client["user"], "DB_PASSWORD" => $client["password"]];
    $source = is_file(".env.testing") ? file_get_contents(".env.testing") : "";
    foreach ($values as $name => $value) {
        $line = $name."=".json_encode((string) $value, JSON_UNESCAPED_SLASHES);
        $pattern = "/^".$name."=.*$/m";
        $source = preg_match($pattern, $source)
            ? preg_replace_callback($pattern, fn () => $line, $source)
            : $source."\n".$line."\n";
    }
    file_put_contents(".env.testing", $source);
' "$mysql_config" "$testing_database"
chmod 0600 .env.testing

npm run build
php artisan migrate --force --no-interaction
mkdir -p storage/app/public
php artisan storage:link --no-interaction
php artisan optimize:clear --no-interaction

ln -sfn "$project_root" "$site_link"
if command -v setfacl >/dev/null 2>&1; then
    ancestor="$project_root"
    while [[ "$ancestor" != / && "$ancestor" != "$HOME" ]]; do
        if [[ -O "$ancestor" ]]; then
            setfacl -m u:www-data:x "$ancestor"
        fi
        ancestor="$(dirname "$ancestor")"
    done
    setfacl -R -m u:www-data:rX public storage/app/public
    setfacl -R -d -m u:www-data:rX public storage/app/public
fi

printf '\nReady: %s\nDatabase: %s\nTesting database: %s\n' "$app_url" "$database" "$testing_database"
