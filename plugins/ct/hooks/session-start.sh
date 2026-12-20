#!/usr/bin/env bash
# SessionStart hook of the ct plugin.
#
# 1. Makes the ct CLI available: uses ct from PATH when it is there (and is the
#    version the project's ct.lock asks for), otherwise downloads the release
#    into the plugin's data directory and puts it on PATH for later Bash
#    commands through $CLAUDE_ENV_FILE.
# 2. Prints a short primer on ct (plain stdout becomes session context): the
#    full one in a ct project, one line elsewhere.
#
# Never fails the session: problems are reported in the context instead.
#
# Environment:
#   CT_VERSION       install this ct version (e.g. v0.1.0-beta.2) instead of
#                    the one pinned in ct.lock or the latest release
#   CT_SKIP_INSTALL  set to 1 to never download ct
set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project="${CLAUDE_PROJECT_DIR:-$PWD}"
data="${CLAUDE_PLUGIN_DATA:-${HOME:-/root}/.ct/claude-plugin}"
bindir="$data/bin"
notes=()

# --- Find ct files in the project (bounded, skips heavy directories) -------
find_ct_files() {
  find "$project" -maxdepth 4 \
    \( -name .git -o -name node_modules -o -name vendor -o -name rendered -o -name dist -o -name build \) -prune -o \
    \( -name main.ct -o -name dev.ct -o -name ct.lock \) -type f -print 2>/dev/null | sort | head -20
}
ct_files="$(find_ct_files)"
release_files="$(grep -rlsE --include='*.yaml' --include='*.yml' --exclude-dir=.git --exclude-dir=node_modules \
  --exclude-dir=vendor --exclude-dir=rendered -m1 '^apiVersion: *ct\.cloudticon\.com/' "$project" 2>/dev/null | sort | head -10)"

# --- Which ct version does the project want? --------------------------------
wanted="${CT_VERSION:-}"
if [ -z "$wanted" ]; then
  for lock in $(printf '%s\n' "$ct_files" | grep '/ct.lock$'); do
    v="$(sed -n 's/^[[:space:]]*"ct":[[:space:]]*"\([^"]*\)".*/\1/p' "$lock" | head -1)"
    case "$v" in v*) wanted="$v"; break ;; esac
  done
fi

current_version() { "$1" --version 2>/dev/null | awk '{print $NF}'; }

# --- Make ct available --------------------------------------------------------
ct_path=""
if [ -x "$bindir/ct" ] && { [ -z "$wanted" ] || [ "$(current_version "$bindir/ct")" = "$wanted" ]; }; then
  ct_path="$bindir/ct"
elif command -v ct >/dev/null 2>&1 && { [ -z "$wanted" ] || [ "$(current_version "$(command -v ct)")" = "$wanted" ]; }; then
  ct_path="$(command -v ct)"
elif [ "${CT_SKIP_INSTALL:-0}" = "1" ]; then
  notes+=("ct is not installed (CT_SKIP_INSTALL=1). Install it from https://github.com/cloudticon/ct/releases.")
else
  if out="$(bash "$here/install-ct.sh" --version "${wanted:-latest}" --dir "$bindir" 2>&1)"; then
    ct_path="$bindir/ct"
  elif [ -n "$wanted" ] && out2="$(bash "$here/install-ct.sh" --version latest --dir "$bindir" 2>&1)"; then
    ct_path="$bindir/ct"
    notes+=("ct $wanted (pinned in ct.lock) could not be downloaded; installed the latest release instead. Renders that check ct.lock will fail with ct-version-mismatch.")
  else
    notes+=("ct could not be installed automatically: $(printf '%s' "${out2:-$out}" | tail -1). Install it from https://github.com/cloudticon/ct/releases or ask the user to allow github.com.")
  fi
fi

if [ -n "$ct_path" ] && [ "$ct_path" = "$bindir/ct" ]; then
  if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    printf 'export PATH="%s:$PATH"\n' "$bindir" >> "$CLAUDE_ENV_FILE"
  elif ! command -v ct >/dev/null 2>&1 || [ "$(command -v ct)" != "$bindir/ct" ]; then
    notes+=("ct is installed at $bindir/ct but not on PATH; call it by that path.")
  fi
fi

version=""
[ -n "$ct_path" ] && version="$(current_version "$ct_path")"
if [ -n "$version" ] && ! "$ct_path" render --help >/dev/null 2>&1; then
  notes+=("This ct ($version) predates ct lock, ct vendor and ct render; the gitops skill describes a newer ct.")
fi

# --- Context for the agent ----------------------------------------------------
if [ -n "$ct_files" ] || [ -n "$release_files" ]; then
  cat "$here/context.md"
  echo
  echo "ct in this session: ${version:-not available}${ct_path:+ at $ct_path}."
  if [ -n "$ct_files" ]; then
    echo "ct files in this project (relative to $project):"
    printf '%s\n' "$ct_files" | sed "s#^$project/#  #"
  fi
  if [ -n "$release_files" ]; then
    echo "ct Release files (GitOps, rendered with ct render):"
    printf '%s\n' "$release_files" | sed "s#^$project/#  #"
  fi
elif [ -n "$version" ]; then
  echo "The ct CLI (Cloudticon: Kubernetes packages in TypeScript, main.ct) is available ($version). When the user works with ct, main.ct, values files or ct Release files, use the ct:* skills; check changes with \`ct check\` and always pass --context to commands that touch a cluster."
else
  echo "The ct plugin (Cloudticon: Kubernetes packages in TypeScript, main.ct) is enabled, but the ct CLI is not available in this session. When the user works with ct, use the ct:* skills."
fi
for n in "${notes[@]+"${notes[@]}"}"; do
  echo "Note: $n"
done
exit 0
