#!/bin/bash
# Cloud environment setup for ct: paste this into the "Setup script" field of
# an environment at claude.ai/code. It runs when the environment's container
# is built, and the result is reused by the sessions started in it.
#
# 1. Installs the ct CLI into /usr/local/bin (CT_VERSION, default: latest).
# 2. Installs the ct plugin (skills + SessionStart hook) from the
#    cloudticon/claude-plugins marketplace. If the claude CLI cannot install
#    it, copies the skills into ~/.claude/skills and the ct primer into
#    ~/.claude/CLAUDE.md instead.
#
# Needs github.com and release-assets.githubusercontent.com in the
# environment's network access. Never fails the build: problems are printed.
set -u

CT_VERSION="${CT_VERSION:-latest}"
CT_BIN_DIR="${CT_BIN_DIR:-/usr/local/bin}"
REPO="cloudticon/claude-plugins"
REF="${CT_PLUGINS_REF:-master}"
CLAUDE_HOME="${CLAUDE_CONFIG_DIR:-${HOME:-/root}/.claude}"

src="$(mktemp -d)"
trap 'rm -rf "$src"' EXIT

if ! git clone -q --depth 1 --branch "$REF" "https://github.com/$REPO.git" "$src/repo"; then
  echo "WARNING: could not clone $REPO@$REF; nothing installed" >&2
  exit 0
fi
plugin="$src/repo/plugins/ct"

# 1. ct CLI
if bash "$plugin/hooks/install-ct.sh" --version "$CT_VERSION" --dir "$CT_BIN_DIR"; then
  "$CT_BIN_DIR/ct" --version
else
  echo "WARNING: ct was not installed; the plugin's SessionStart hook will try again in each session" >&2
fi

# 2. plugin, or skills + primer as a fallback
if command -v claude >/dev/null 2>&1 \
  && claude plugin marketplace add "$REPO#$REF" \
  && claude plugin install ct@cloudticon; then
  echo "installed plugin ct@cloudticon"
else
  echo "claude plugin install unavailable; installing skills and primer directly"
  mkdir -p "$CLAUDE_HOME/skills"
  for dir in "$plugin"/skills/*/; do
    name="ct-$(basename "$dir")"
    rm -rf "${CLAUDE_HOME:?}/skills/$name"
    cp -r "$dir" "$CLAUDE_HOME/skills/$name"
    echo "installed skill: $name"
  done
  memory="$CLAUDE_HOME/CLAUDE.md"
  touch "$memory"
  # Replace an earlier copy of the primer, keep everything else.
  sed -i '/^<!-- ct-primer:start -->$/,/^<!-- ct-primer:end -->$/d' "$memory"
  { echo "<!-- ct-primer:start -->"; sed 's/`ct:\([a-z]*\)`/`ct-\1`/g' "$plugin/hooks/context.md"; echo "<!-- ct-primer:end -->"; } >> "$memory"
  echo "added the ct primer to $memory"
fi
exit 0
