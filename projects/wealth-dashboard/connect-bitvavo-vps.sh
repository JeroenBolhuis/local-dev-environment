#!/usr/bin/env bash
# Run in your own terminal after creating the Sure owner account.
# Secrets are read without echo and sent over SSH; never written into this repo.
set -euo pipefail
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes root@116.203.140.93 'set -e; wealth-compose cp /etc/wealth-dashboard/bitvavo.json web:/rails/storage/bitvavo-connect.json; wealth-compose cp /opt/wealth-dashboard/integrations/bitvavo/setup.rb web:/rails/storage/bitvavo-setup.rb; wealth-compose exec -T --user root web chown rails:rails /rails/storage/bitvavo-connect.json; wealth-compose exec -T web bundle exec rails runner /rails/storage/bitvavo-setup.rb /rails/storage/bitvavo-connect.json; wealth-compose exec -T web cat /rails/storage/bitvavo-connect.json > /etc/wealth-dashboard/bitvavo.json; chmod 600 /etc/wealth-dashboard/bitvavo.json; chown 1000:1000 /etc/wealth-dashboard/bitvavo.json' >/dev/null
python3 - <<'PY'
import getpass,json,subprocess
key=getpass.getpass('Bitvavo read-only API key: ').strip()
secret=getpass.getpass('Bitvavo API secret: ').strip()
if not key or not secret:
 raise SystemExit('Both values are required; connection not started.')
remote="""import json,os,sys
p='/etc/wealth-dashboard/bitvavo.json'
with open(p) as f: data=json.load(f)
data.update(json.load(sys.stdin))
with open(p,'w') as f: json.dump(data,f,indent=2)
os.chmod(p,0o600);os.chown(p,1000,1000)
"""
import shlex
subprocess.run(['ssh','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','root@116.203.140.93', 'python3 -c '+shlex.quote(remote)], input=json.dumps({'bitvavo_api_key':key,'bitvavo_api_secret':secret}),text=True,check=True)
PY
ssh -o BatchMode=yes -o StrictHostKeyChecking=yes root@116.203.140.93 'wealth-compose exec -T web rm -f /rails/storage/bitvavo-connect.json /rails/storage/bitvavo-setup.rb; wealth-compose --profile bitvavo up -d --build bitvavo'
printf 'Bitvavo connector started. It will report connection errors without replacing unknown balances with zero.\n'
