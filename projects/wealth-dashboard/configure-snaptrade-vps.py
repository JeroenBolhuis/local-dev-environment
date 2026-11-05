"""Register this private read-only OAuth app and keep its credentials on the VPS."""
import json
import os
from pathlib import Path
import urllib.error
import urllib.request

base = Path('/etc/wealth-dashboard')
registration = base / 'snaptrade-registration.json'
env_path = base / 'production.env'
os.umask(0o077)

if registration.exists():
    result = json.loads(registration.read_text())
else:
    request = urllib.request.Request(
        'https://api.snaptrade.com/oauth/register/',
        data=json.dumps({
            'client_name': 'Jeroen Wealth Dashboard',
            'client_uri': 'https://dashboard.jeroen-bolhuis.nl',
            'redirect_uris': ['https://dashboard.jeroen-bolhuis.nl/snaptrade_items/oauth_callback'],
            'grant_types': ['authorization_code', 'refresh_token'],
            'response_types': ['code'],
            'token_endpoint_auth_method': 'client_secret_basic',
            'scope': 'read',
        }).encode(),
        headers={'Content-Type': 'application/json', 'Accept': 'application/json'},
        method='POST',
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            result = json.load(response)
    except urllib.error.HTTPError as error:
        try:
            failure = json.load(error)
            print(json.dumps(failure))
        except (ValueError, TypeError):
            pass
        raise SystemExit(f'SnapTrade registration returned HTTP {error.code}; configuration unchanged.') from None
    if not result.get('client_id'):
        raise SystemExit('Registration returned no client ID; configuration unchanged.')
    registration.write_text(json.dumps(result, indent=2) + '\n')
    registration.chmod(0o600)

updates = {'SNAPTRADE_TRANSPORT': 'mcp',
           'SNAPTRADE_OAUTH_CLIENT_ID': result['client_id'],
           'SNAPTRADE_OAUTH_CLIENT_SECRET': result.get('client_secret', '')}
if any(not isinstance(value, str) or any(c in value for c in '\r\n\x00') for value in updates.values()):
    raise SystemExit('Invalid credential format; configuration unchanged.')
lines = [line for line in env_path.read_text().splitlines() if line.split('=', 1)[0] not in updates]
lines.extend(f'{key}={value}' for key, value in updates.items())
temporary = env_path.with_suffix('.tmp')
temporary.write_text('\n'.join(lines) + '\n')
temporary.chmod(0o600)
temporary.replace(env_path)
print('SnapTrade OAuth configured; confidential client:', bool(result.get('client_secret')))
