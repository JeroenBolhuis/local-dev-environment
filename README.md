# Local development environment

Personal, reusable development-machine automation for T3 Code worktrees,
Apache virtual hosts, PHP-FPM, and Laravel projects.

Application repositories stay focused on application code. Machine-specific
worktree provisioning lives here and is selected by each project's local T3
Code action. The scripts target the author’s local Linux setup and should be
reviewed and adapted before use on another machine.

Start with [T3 Code actions](#t3-code-actions) and [Apache and PHP-FPM](#apache-and-php-fpm),
then consult the relevant [project profile](#project-profiles). See
[SECURITY.md](SECURITY.md) for the secrets boundary.

## Layout

```text
bin/
  install-laravel-host       Install a shared PHP-FPM pool and project vhost
  prune-stale-site-links     Remove broken worktree site symlinks
projects/
  bolhuis-studio/setup-worktree.sh
  bolhuis-studio/provision-mysql.py
  portfolio/setup-worktree.sh
  recrateam/setup-worktree.sh
  recrateam/cleanup-stale-worktrees
  recrateam/systemd/
```

## T3 Code actions

T3 Code stores active project actions in its machine-local state. Configure
each project with one action that runs automatically when a worktree is
created.

PortfolioSite:

```bash
bash "$HOME/Documents/Projects/local-dev-environment/projects/portfolio/setup-worktree.sh"
```

Recrateam:

```bash
bash "$HOME/Documents/Projects/local-dev-environment/projects/recrateam/setup-worktree.sh"
```

T3 provides `T3CODE_PROJECT_ROOT` and starts the command in the new worktree.
The setup scripts derive the branch slug, machine hostname, application URL,
and checkout path at runtime.

Bolhuis Studio:

```bash
bash "$HOME/Documents/Projects/local-dev-environment/projects/bolhuis-studio/setup-worktree.sh"
```

## Apache and PHP-FPM

Install a Laravel project's local host routing once per machine:

```bash
bash bin/install-laravel-host portfolio portfolio
```

The first argument is the local data key used under
`~/.local/share/<project>/sites`. The optional second argument is the DNS label.
The default public suffix is `jeroen-bolhuis.nl`; override it with
`LOCAL_DEV_PUBLIC_DOMAIN` when needed.

The installer creates one project Apache vhost and reuses the
`t3-local-projects` PHP-FPM pool. Recrateam currently retains its specialized
PHP-FPM and Apache configuration because it also has MySQL, Redis, and queue
worker lifecycle requirements.

## Project profiles

### PortfolioSite

Each worktree gets:

- a branch-derived `*.portfolio.<machine>.jeroen-bolhuis.nl` URL;
- an isolated SQLite database;
- a copied local environment with safe mail, cache, session, and queue drivers;
- Composer and npm dependencies;
- migrations, storage link, and Apache-readable public files.

The application repository's Vite config derives HMR from `APP_URL`. That is
application-level development behavior and intentionally remains in the app.

### Bolhuis Studio

One-time setup on a development machine:

```bash
python3 projects/bolhuis-studio/provision-mysql.py
bash bin/install-laravel-host bolhuis-studio bolhuis-studio
```

The MySQL provisioning command uses local sudo and stores generated credentials only in `~/.config/bolhuis-studio/mysql.cnf` with mode 0600. Its account is restricted to `bolhuis_studio_` database names. An existing account without a matching private config is preserved rather than reset.

Run the profile from the main application directory to set it up immediately, then configure the T3 action above for future worktrees. Git needs at least one commit before T3 can create an actual worktree; main-checkout provisioning works before that. Each checkout gets:

- a `http://<branch>.bolhuis-studio.<machine>.jeroen-bolhuis.nl` URL;
- an isolated `bolhuis_studio_<slug>` MySQL database;
- a separate `<database>_testing` database and private `.env.testing`;
- a clone of the main local database when provisioning an empty branch database;
- installed dependencies, built assets, migrations, a storage link, and Apache-readable public files;
- file-based sessions/cache, synchronous jobs, and logged mail.

The script supports the main checkout, shortens branch slugs to keep MySQL test-worker names below 64 characters, and adds a path hash on slug collisions. It preserves existing app keys and existing database contents. No queue worker or Vite process is needed for normal Apache access.

For Tailscale access, create a DNS-only Cloudflare wildcard pointing at the development PC's Tailscale IPv4 address. Run the DNS helper on the authorized VPS where `/etc/letsencrypt/cloudflare-dns.ini` already exists; credentials stay on that VPS:

```bash
ssh root@116.203.140.93 'python3 - bolhuis-studio jeroen-pc 100.124.191.82' < bin/configure-tailscale-dns
```

The helper only creates that exact wildcard, accepts Tailscale IPv4 addresses, and refuses conflicting existing records. It does not enable a Cloudflare proxy or expose MySQL. MySQL remains bound to loopback. Other PCs use Tailscale to reach Apache on port 80.

### Recrateam

Each worktree gets:

- a branch-derived `*.recrahub.<machine>.jeroen-bolhuis.nl` URL;
- an isolated MySQL database cloned from `recrahub_main` when available;
- isolated Redis prefixes;
- Composer and npm dependencies plus built assets;
- migrations, storage permissions, and a per-worktree queue worker.

MySQL credentials must exist only in `~/.config/recrateam/mysql.cnf` with a
`[client]` section. Never commit that file.

## Adding another Laravel project

1. Add `projects/<name>/setup-worktree.sh` without secrets.
2. Run `bin/install-laravel-host <data-key> <dns-label>` on each machine.
3. Add the DNS wildcard for `*.<dns-label>.<machine>.<public-domain>`.
4. Add a local T3 action pointing to the central script and enable automatic
   execution for new worktrees.
5. Keep reusable application behavior, such as flexible Vite HMR configuration,
   in the application repository. Keep machine paths and service provisioning
   here.

## Secrets and publication

This repository is designed to be public. It contains paths, project names,
and public development hostnames, but no credentials or private application
data. Secret-shaped files are ignored; `SECURITY.md` defines the boundary.
