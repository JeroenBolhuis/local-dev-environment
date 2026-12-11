#!/usr/bin/env bash
set -euo pipefail

checkout=${1:?Pass the dedicated deployment checkout}
env_file=${2:?Pass the production environment file}
revision=${SSH_ORIGINAL_COMMAND:-}
if [[ ! $revision =~ ^[0-9a-f]{40}$ ]]; then
  echo "Expected a Git commit SHA." >&2
  exit 2
fi

cd -- "$checkout"
exec 9>/run/lock/wealth-dashboard-github.lock
flock -w 120 9

if [[ -n $(git status --porcelain) ]]; then
  echo "The deployment checkout has local changes." >&2
  exit 1
fi

git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
main_revision=$(git rev-parse refs/remotes/origin/main)
if [[ $revision != "$main_revision" ]]; then
  echo "Production main has moved to $main_revision. Skipping $revision." >&2
  exit 1
fi

git merge --ff-only "$revision"
test "$(git rev-parse HEAD)" = "$revision"
bin/deploy "$env_file"
echo "Deployed $revision."
