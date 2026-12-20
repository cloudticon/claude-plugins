#!/usr/bin/env bash
# install-ct.sh [--version vX.Y.Z|latest] [--dir DIR]
#
# Downloads the ct release binary for this OS and architecture from
# github.com/cloudticon/ct into DIR (default: ~/.local/bin) and prints the
# installed path on stdout. Messages go to stderr. Exits non-zero on failure.
# Used by the plugin's SessionStart hook and by setup/cloud-setup.sh.
set -euo pipefail

REPO="cloudticon/ct"
VERSION="latest"
DIR="${HOME:-/root}/.local/bin"

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --dir) DIR="$2"; shift 2 ;;
    *) echo "install-ct: unknown argument $1" >&2; exit 2 ;;
  esac
done

case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) echo "install-ct: unsupported OS $(uname -s); install ct by hand" >&2; exit 1 ;;
esac
case "$(uname -m)" in
  x86_64|amd64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) echo "install-ct: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

if [ "$VERSION" = "latest" ]; then
  # The /releases/latest page redirects to the newest release's tag; no API
  # token and no API rate limit needed.
  url="$(curl -fsS -o /dev/null -w '%{redirect_url}' "https://github.com/$REPO/releases/latest")" || {
    echo "install-ct: cannot reach github.com to find the latest ct release" >&2; exit 1; }
  VERSION="${url##*/}"
  case "$VERSION" in
    v*) ;;
    *) echo "install-ct: could not determine the latest ct release (got '$url')" >&2; exit 1 ;;
  esac
fi

mkdir -p "$DIR"
target="$DIR/ct"
tmp="$(mktemp "$DIR/.ct-download.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

asset="https://github.com/$REPO/releases/download/$VERSION/ct-$os-$arch"
echo "install-ct: downloading ct $VERSION ($os/$arch)" >&2
if ! curl -fsSL --retry 2 -o "$tmp" "$asset"; then
  echo "install-ct: download failed: $asset" >&2
  exit 1
fi
chmod +x "$tmp"
if ! "$tmp" --version >/dev/null 2>&1; then
  echo "install-ct: the downloaded file does not run" >&2
  exit 1
fi
mv -f "$tmp" "$target"
trap - EXIT
echo "$target"
