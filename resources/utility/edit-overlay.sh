#!/bin/bash
#
# Edit an overlay's encrypted data file.
#
#   edit-overlay.sh <name>
#
# Decrypts home/.overlays/<name>.toml.age into a private temp dir, opens it in
# $EDITOR, and re-encrypts it with chezmoi's configured age recipient. A new
# name creates a new overlay. Set CHEZMOI_SOURCE_DIR to target a checkout other
# than the configured source directory, e.g. a worktree.
#
# Overlay drop-in files (conf.d/<name>.zsh, ...) are ordinary encrypted targets;
# edit those with `chezmoi edit`.

set -euo pipefail

name="${1:?usage: edit-overlay.sh <name>}"
source_dir="${CHEZMOI_SOURCE_DIR:-$(chezmoi source-path)}"
encrypted="${source_dir}/.overlays/${name}.toml.age"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
plain="${tmp}/${name}.toml"

if [ -f "$encrypted" ]; then
  chezmoi decrypt < "$encrypted" > "$plain"
else
  printf '# %s overlay data: values consumed by base templates\n' "$name" > "$plain"
fi

"${EDITOR:-vi}" "$plain"

mkdir -p "$(dirname "$encrypted")"
chezmoi encrypt < "$plain" > "${tmp}/${name}.toml.age"
mv "${tmp}/${name}.toml.age" "$encrypted"
echo "Encrypted: $encrypted"
