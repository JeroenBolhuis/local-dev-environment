#!/usr/bin/env bash
# Machine-local Docker/secret configuration; never copy this into Sure.
set -euo pipefail
umask 077
project_root="${1:-${T3CODE_PROJECT_ROOT:-$HOME/Documents/Projects/wealth-dashboard}}"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/wealth-dashboard"
mkdir -p "$config_dir"
chmod 700 "$config_dir"
python3 - "$config_dir" <<'PY'
import json, secrets, sys
from pathlib import Path
p = Path(sys.argv[1])
env = p / 'local.env'
if not env.exists():
    values = {
        'SECRET_KEY_BASE': secrets.token_hex(64),
        'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY': secrets.token_hex(16),
        'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY': secrets.token_hex(16),
        'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT': secrets.token_hex(16),
        'POSTGRES_PASSWORD': secrets.token_hex(32),
        'PORT': '3333', 'APP_DOMAIN': 'localhost:3333',
        'ONBOARDING_STATE': 'open',
        'BITVAVO_CONFIG_FILE': str(p / 'bitvavo.json'),
    }
    env.write_text(''.join(f'{k}={v}\n' for k,v in values.items()))
    env.chmod(0o600)
credentials = p / 'bitvavo.json'
if not credentials.exists():
    credentials.write_text(json.dumps({k: '' for k in ['bitvavo_api_key','bitvavo_api_secret','sure_api_key','cash_account_id','crypto_account_id']}, indent=2)+'\n')
    credentials.chmod(0o600)
print('Private configuration ready. Existing keys and data preserved.')
PY
docker compose --env-file "$config_dir/local.env" -f "$project_root/compose.wealth.yml" config --quiet
docker compose --env-file "$config_dir/local.env" -f "$project_root/compose.wealth.yml" up -d --build web worker
