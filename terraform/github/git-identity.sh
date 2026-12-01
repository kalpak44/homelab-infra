#!/usr/bin/env bash
# Pins our commit identity in the local clone of each managed repo and installs a
# pre-commit hook that refuses a pau@ address. Usage: git-identity.sh [repo ...]
# With no arguments it covers every dir under terraform/github/ plus homelab-infra.
set -euo pipefail

name="Pavel Usanli"
email="pavel.usanli@gmail.com"
here="$(cd "$(dirname "$0")" && pwd)"
infra="$(cd "$here/../.." && pwd)"
# Clones sit beside homelab-infra, named after the repo.
repos_dir="${REPOS_DIR:-$(dirname "$infra")}"
marker="# Managed by homelab-infra: terraform/github/git-identity.sh"

if [ $# -eq 0 ]; then
  set -- $(cd "$here" && ls -d */ | tr -d /) homelab-infra
fi

for repo in "$@"; do
  dir="$repos_dir/$repo"
  if ! git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    echo "skip $repo: no clone at $dir"
    continue
  fi

  git -C "$dir" config user.name "$name"
  git -C "$dir" config user.email "$email"

  # --git-path honours core.hooksPath, so the hook lands where git will run it.
  hook="$(cd "$dir" && git rev-parse --path-format=absolute --git-path hooks/pre-commit)"
  if [ -e "$hook" ] && ! grep -qF "$marker" "$hook"; then
    echo "skip $repo: $hook exists and is not ours; add the identity check to it by hand" >&2
    continue
  fi
  mkdir -p "$(dirname "$hook")"
  cat >"$hook" <<EOF
#!/bin/sh
$marker
# Refuses a pau@ address, the work machine's global identity, so it never reaches this
# repository's history.
for ident in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
  actual=\$(git var "\$ident" | sed -n 's/.*<\(.*\)>.*/\1/p')
  if [ "\${actual%%@*}" = pau ]; then
    echo "pre-commit: \$ident is <\$actual>; pau@ addresses are not allowed here." >&2
    echo "Run: git config user.name \"$name\" && git config user.email \"$email\"" >&2
    exit 1
  fi
done
EOF
  chmod +x "$hook"
  echo "ok $repo"
done
