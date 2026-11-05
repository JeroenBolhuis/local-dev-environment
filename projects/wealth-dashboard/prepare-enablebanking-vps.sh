#!/usr/bin/env bash
# Run as root on the VPS. Only the certificate is uploaded to Enable Banking.
set -euo pipefail
umask 077
config_dir=/etc/wealth-dashboard
private_key="$config_dir/enablebanking-private.pem"
certificate="$config_dir/enablebanking-cert.pem"
if [[ ! -e "$private_key" && ! -e "$certificate" ]]; then
  openssl req -x509 -newkey rsa:4096 -sha256 -nodes \
    -keyout "$private_key" -out "$certificate" -days 3650 \
    -subj /CN=dashboard.jeroen-bolhuis.nl 2>/dev/null
fi
[[ -f "$private_key" && -f "$certificate" ]] || {
  printf 'Incomplete key pair; existing files preserved.\n' >&2
  exit 1
}
openssl x509 -in "$certificate" -noout -subject -enddate
