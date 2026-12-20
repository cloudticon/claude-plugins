#!/bin/bash
# Installs the Cloudticon ct skills into the session's skills directory.
#
# Paste this into the "Setup script" field of a cloud environment at
# claude.ai/code. It runs when the environment's container is built, so every
# session started in that environment has the skills.
set -u

REPO_URL="https://github.com/cloudticon/claude-plugins.git"
REPO_REF="master"
SRC="$(mktemp -d)"
DST="${HOME:-/root}/.claude/skills"

if git clone --depth 1 --branch "$REPO_REF" "$REPO_URL" "$SRC/repo"; then
  mkdir -p "$DST"
  for dir in "$SRC"/repo/plugins/*/skills/*/; do
    [ -f "$dir/SKILL.md" ] || continue
    plugin="$(basename "$(dirname "$(dirname "$dir")")")"
    name="$plugin-$(basename "$dir")"
    rm -rf "${DST:?}/$name"
    cp -r "$dir" "$DST/$name"
    echo "installed skill: $name"
  done
else
  echo "WARNING: could not clone $REPO_URL@$REPO_REF - no skills installed" >&2
fi

rm -rf "$SRC"
exit 0
