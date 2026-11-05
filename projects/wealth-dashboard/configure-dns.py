"""Create only the dashboard DNS record, using the existing private certbot token."""
import configparser
import json
import urllib.error
import urllib.request

config = configparser.ConfigParser()
with open('/etc/letsencrypt/cloudflare-dns.ini') as handle:
    config.read_string('[cloudflare]\n' + handle.read())
credentials = config['cloudflare']
headers = {'Content-Type': 'application/json'}
if 'dns_cloudflare_api_token' in credentials:
    headers['Authorization'] = 'Bearer ' + credentials['dns_cloudflare_api_token']
else:
    headers.update({'X-Auth-Email': credentials['dns_cloudflare_email'], 'X-Auth-Key': credentials['dns_cloudflare_api_key']})

def request(path, body=None):
    req = urllib.request.Request('https://api.cloudflare.com/client/v4/' + path,
        headers=headers, data=json.dumps(body).encode() if body else None,
        method='POST' if body else 'GET')
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            result = json.load(response)
    except urllib.error.HTTPError as error:
        raise SystemExit(f'Cloudflare DNS request failed with HTTP {error.code}') from None
    if not result.get('success'):
        raise SystemExit('Cloudflare rejected the DNS operation')
    return result['result']

zones = request('zones?name=jeroen-bolhuis.nl')
if len(zones) != 1:
    raise SystemExit('Expected exactly one matching DNS zone')
base = 'zones/' + zones[0]['id'] + '/dns_records'
existing = request(base + '?name=dashboard.jeroen-bolhuis.nl')
record = {'type': 'A', 'name': 'dashboard.jeroen-bolhuis.nl', 'content': '116.203.140.93', 'proxied': True, 'ttl': 1}
if existing:
    if len(existing) != 1 or any(existing[0].get(key) != record[key] for key in ['type', 'name', 'content', 'proxied']):
        raise SystemExit('Conflicting existing DNS record; no changes made')
    print('Dashboard DNS already configured.')
else:
    request(base, record)
    print('Proxied dashboard DNS record created.')
