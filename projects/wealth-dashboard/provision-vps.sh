#!/usr/bin/env bash
# Run on the authorized VPS as root. Application code stays in its own repo.
set -euo pipefail
umask 077
if ! command -v docker >/dev/null; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose-v2
  systemctl enable --now docker
fi
# The VPS also runs existing applications. Give memory spikes disk-backed room.
if [[ -z "$(swapon --noheadings --show=NAME)" && ! -e /swapfile-wealth ]]; then
  fallocate -l 2G /swapfile-wealth
  chmod 600 /swapfile-wealth
  mkswap /swapfile-wealth >/dev/null
  swapon /swapfile-wealth
  printf '/swapfile-wealth none swap sw 0 0\n' >> /etc/fstab
fi
install -d -m 700 /etc/wealth-dashboard /var/backups/wealth-dashboard
python3 - <<'PY'
import json,secrets
from pathlib import Path
base=Path('/etc/wealth-dashboard')
env=base/'production.env'
if not env.exists():
 values={
  'SECRET_KEY_BASE':secrets.token_hex(64),
  'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY':secrets.token_hex(16),
  'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY':secrets.token_hex(16),
  'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT':secrets.token_hex(16),
  'POSTGRES_PASSWORD':secrets.token_hex(32),
  'APP_DOMAIN':'dashboard.jeroen-bolhuis.nl', 'PORT':'3333', 'ACCESS_PORT':'3334',
  'RAILS_ASSUME_SSL':'true', 'RAILS_FORCE_SSL':'false',
  'ONBOARDING_STATE':'open',
  'BITVAVO_CONFIG_FILE':'/etc/wealth-dashboard/bitvavo.json',
  'CLOUDFLARE_ACCESS_ISSUER':'https://orange-hill-93da.cloudflareaccess.com',
  'CLOUDFLARE_ACCESS_AUD':'2d8c44589a59650742089ac595d429c3d39fac7f1b4e2edbaa912b6f36ffc7cc',
 }
 env.write_text(''.join(f'{k}={v}\n' for k,v in values.items()));env.chmod(0o600)
credentials=base/'bitvavo.json'
if not credentials.exists():
 credentials.write_text(json.dumps({k:'' for k in ['bitvavo_api_key','bitvavo_api_secret','sure_api_key','cash_account_id','crypto_account_id']},indent=2)+'\n')
 credentials.chmod(0o600)
import os
os.chown(credentials,1000,1000)
PY
cat > /usr/local/bin/wealth-compose <<'SH'
#!/usr/bin/env bash
set -euo pipefail
exec docker compose --env-file /etc/wealth-dashboard/production.env -f /opt/wealth-dashboard/compose.wealth.yml "$@"
SH
chmod 755 /usr/local/bin/wealth-compose
wealth-compose config --quiet
wealth-compose --profile public up -d --build web worker access
