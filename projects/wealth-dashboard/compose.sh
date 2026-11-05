#!/usr/bin/env bash
set -euo pipefail
project_root="${WEALTH_PROJECT_ROOT:-$HOME/Documents/Projects/wealth-dashboard}"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/wealth-dashboard"
exec docker compose --env-file "$config_dir/local.env" -f "$project_root/compose.wealth.yml" "$@"
