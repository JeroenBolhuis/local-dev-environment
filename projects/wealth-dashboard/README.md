# Wealth dashboard on this machine

Sure source lives in `~/Documents/Projects/wealth-dashboard` on branch
`wealth-dashboard`, based on `v0.7.5-alpha.7` for native Trade Republic support.
The application repo contains a portable Compose deployment and Bitvavo adapter;
this directory owns machine-specific paths and setup.

Run `bash projects/wealth-dashboard/setup.sh` from the local-dev-environment
repository to generate private local configuration and start Sure on
`http://localhost:3333`. Docker Desktop or another Docker engine must be running.
The command is safe to repeat and does not reset existing databases or keys.

Secrets live in `~/.config/wealth-dashboard/local.env` and `bitvavo.json`, outside
both Git repositories. These are private files; never commit or share them.
The Bitvavo service stays off until credentials are entered and its profile is
started. See the app's `docs/hosting/wealth-dashboard.md` for account setup.

Use `bash projects/wealth-dashboard/compose.sh ps` (or another Compose command)
to manage the local instance. No global Docker context or existing website is
changed. The local registration page is initially open on loopback only; close
registration in Settings after creating the owner account.

## Hetzner VPS

SSH works as `root@116.203.140.93` (and as the unprivileged `jeroen` user).
The dashboard is at `/opt/wealth-dashboard`; private configuration is in
`/etc/wealth-dashboard/production.env` and `/etc/wealth-dashboard/bitvavo.json`.
`wealth-compose` wraps Compose with the private environment. `wealth-backup`
runs at 04:15 UTC with 14-day local retention under `/var/backups/wealth-dashboard`.
`check-backup-vps.sh` verifies a restore in an isolated disposable database.

`configure-snaptrade-vps.py` registers the private read-only OAuth application
and stores the registration response in `/etc/wealth-dashboard/snaptrade-registration.json`.
It reuses that file on subsequent runs. Dynamically registered clients only have
MCP access, so the helper also sets `SNAPTRADE_TRANSPORT=mcp`. Rebuild and recreate
web and worker so both load the adapter and credentials. No billing plan is
enabled by registration. Recheck pricing before future changes.

The ING application certificate is `/etc/wealth-dashboard/enablebanking-cert.pem`;
its private key stays in `enablebanking-private.pem` in the same private directory.
Upload only the public certificate to Enable Banking. Use the private key only
for Sure's encrypted Enable Banking configuration after obtaining the application ID.

`provision-vps.sh`, `nginx.conf`, and `configure-dns.py` capture this server's
deployment. The Docker runtime was installed from Ubuntu packages. A 2 GB swap
file gives existing apps and dashboard workers room during memory spikes.
The application containers have memory limits and loopback-only ports.

GitHub Actions deploys `main` over SSH using a dedicated key restricted to the
`wealth-dashboard-github-deploy` server launcher. It calls
[`bin/deploy-github-main`](../../bin/deploy-github-main) with the separate
`/opt/wealth-dashboard-ci` checkout and the Wealth Dashboard deploy command.
The checkout uses its own read-only GitHub deploy key. The workflow pins the
VPS host key and the server verifies the requested commit is the current tip
of `main` before deploying it with the existing production environment file.

The public hostname is `dashboard.jeroen-bolhuis.nl`. It uses the existing
invoicer Cloudflare Access application audience; if you create a separate
Access app later, update `CLOUDFLARE_ACCESS_AUD` accordingly and recreate `access`.
The certificate is managed by Certbot using the existing private Cloudflare DNS
credential, with 60 seconds of DNS propagation wait. The existing credential
cannot manage Access policies (HTTP 403); manage those through Cloudflare's UI.

Nginx asks the local Access verifier to validate the signed token on every
dashboard request. Direct origin requests are therefore denied even if the
public DNS proxy is bypassed. Existing website configurations are untouched.

No real owner account or provider credentials are fabricated by provisioning.
After the user creates the owner, run the app's Bitvavo setup helper and move its
private JSON output to the host configuration. Connect ING, DEGIRO and Trade
Republic through Sure's Bank sync settings. Do not enroll in paid plans.

After owner signup, run `bash projects/wealth-dashboard/connect-bitvavo-vps.sh`
in a normal terminal. It creates the two dashboard accounts, closes registration,
and asks for the Bitvavo key and secret without echoing them. This does not place
trades or change the Bitvavo account. It stores the keys in the private VPS file
and starts hourly synchronization. It is safe to rerun to replace a revoked key.
Activate the Bitvavo key from its confirmation email before expecting a successful
sync. After activation, `wealth-compose restart bitvavo` retries immediately;
otherwise failed connections retry after five minutes.

As of 2026-09-12, Bitvavo has completed its first live sync. ING's restricted
Enable Banking application and dashboard authorization are active, with one
checking account imported and a consent expiry of 2026-12-11. Daily account sync
is enabled at 06:00 UTC; Bitvavo refreshes hourly. DEGIRO is connected through
SnapTrade's read-only MCP service. Its first Sure sync completed with eight
positions, cash balances and historical transactions; the linked account is
named `DEGIRO`. OAuth token renewal is handled by Sure.
