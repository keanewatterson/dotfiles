#!/bin/bash
#
# Build per-account launcher bundles for Claude.app and ChatGPT.app (Codex).
#
# Each bundle is a thin wrapper: it execs `open -n` against the real app with
# the settings that move both of the app's state surfaces into a profile.
#
#   Claude: ~/.claude/<slug>/
#     CLAUDE_CONFIG_DIR             -> claude-code
#         Claude Code surface: CLAUDE.md, skills, plugins, settings.json,
#         MCP servers, .claude.json, credentials.
#     --user-data-dir               -> app
#         Desktop app surface: auth tokens, chat history, connectors,
#         Cowork VM bundles.
#
#   Codex: ~/.codex-profiles/<slug>/
#     CODEX_HOME                    -> codex
#         Codex surface: config.toml, auth.json, sessions, memories, skills.
#     CODEX_ELECTRON_USER_DATA_PATH -> app
#         Desktop app surface. The app takes its user data path from this
#         variable, not from --user-data-dir (which is passed as well). With
#         it set, the app also keeps the CODEX_HOME it was launched with
#         instead of the one from the login shell, and holds a single-instance
#         lock per profile.
#
# These are independent surfaces. Setting only one leaves the other shared.
#
# Claude always gets a personal launcher. Codex does not: plain ChatGPT.app is
# the personal profile (~/.codex, ~/Library/Application Support/Codex).
#
# Overlay drop-ins add launchers, one "slug|Bundle display name" per line:
#   ~/.config/claude-launchers/<overlay>
#   ~/.config/codex-launchers/<overlay>
# Launcher bundles this script built earlier whose line is gone are removed.
#
# Icons are copied verbatim from the real app. No recoloring.

set -euo pipefail

CLAUDE_APP="${CLAUDE_APP:-/Applications/Claude.app}"
CODEX_APP="${CODEX_APP:-/Applications/ChatGPT.app}"
DEST="${APP_LAUNCHER_DIR:-${HOME}/Applications}"
DROPIN_ROOT="${XDG_CONFIG_HOME:-${HOME}/.config}"
PERSONAL_NAME="$(printf '%s' "${USER:0:1}" | tr '[:lower:]' '[:upper:]')${USER:1}"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
# APP_LAUNCHER_REGISTER=0 skips LaunchServices registration and the Dock
# restart, e.g. when building into a scratch directory.
REGISTER="${APP_LAUNCHER_REGISTER:-1}"
register() { [ "$REGISTER" = 0 ] || "$LSREGISTER" "$@"; }

# app kind -> settings
app_path()      { case "$1" in claude) echo "$CLAUDE_APP" ;; codex) echo "$CODEX_APP" ;; esac; }
profile_root()  { case "$1" in claude) echo "${HOME}/.claude" ;; codex) echo "${HOME}/.codex-profiles" ;; esac; }
config_subdir() { case "$1" in claude) echo "claude-code" ;; codex) echo "codex" ;; esac; }
bundle_prefix() { echo "local.${USER}.$1-launcher"; }

# launch_script <kind> <slug>: ${HOME} stays literal so the bundle resolves it
# at launch time.
launch_script() {
  local kind="$1" slug="$2" app
  app="$(app_path "$kind")"
  case "$kind" in
    claude)
      cat <<EOF
#!/bin/sh
exec /usr/bin/open -n \\
  --env "CLAUDE_CONFIG_DIR=\${HOME}/.claude/${slug}/claude-code" \\
  "${app}" \\
  --args "--user-data-dir=\${HOME}/.claude/${slug}/app"
EOF
      ;;
    codex)
      cat <<EOF
#!/bin/sh
exec /usr/bin/open -n \\
  --env "CODEX_HOME=\${HOME}/.codex-profiles/${slug}/codex" \\
  --env "CODEX_ELECTRON_USER_DATA_PATH=\${HOME}/.codex-profiles/${slug}/app" \\
  "${app}" \\
  --args "--user-data-dir=\${HOME}/.codex-profiles/${slug}/app"
EOF
      ;;
  esac
}

# icon_of <app>: the app's own .icns, else the largest one in Resources.
icon_of() {
  local app="$1" name icns
  name="$(defaults read "$app/Contents/Info" CFBundleIconFile 2>/dev/null || true)"
  icns="$app/Contents/Resources/${name%.icns}.icns"
  if [ -z "$name" ] || [ ! -f "$icns" ]; then
    icns="$(find "$app/Contents/Resources" -maxdepth 1 -name '*.icns' \
      -exec stat -f '%z %N' {} + | sort -rn | head -1 | cut -d' ' -f2-)"
  fi
  [ -f "$icns" ] && echo "$icns"
}

# ----------------------------------------------------------- collect ------

# "kind|slug|Bundle display name"
ENTRIES=("claude|${USER}|Claude (${PERSONAL_NAME})")

for kind in claude codex; do
  for dropin in "${DROPIN_ROOT}/${kind}-launchers"/*; do
    [ -f "$dropin" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      [[ -n "$line" && "$line" != \#* ]] && ENTRIES+=("${kind}|${line}")
    done < "$dropin"
  done
done

mkdir -p "$DEST"

# ------------------------------------------------------------- build ------

BUILT=()
for entry in "${ENTRIES[@]}"; do
  IFS='|' read -r kind slug name <<< "$entry"

  case "$slug" in
    ''|*[!a-zA-Z0-9_-]*) echo "Skipping invalid slug: '$slug'" >&2; continue ;;
  esac

  src_app="$(app_path "$kind")"
  if [ ! -d "$src_app" ]; then
    echo "Skipping $name: not found: $src_app" >&2
    continue
  fi

  APP="$DEST/$name.app"
  PROFILE="$(profile_root "$kind")/$slug"
  CONFIG_DIR="$PROFILE/$(config_subdir "$kind")"
  APP_DIR="$PROFILE/app"

  echo "Building $APP"
  echo "  config -> $CONFIG_DIR"
  echo "  app    -> $APP_DIR"

  # Pre-create so neither surface races on first launch. Harmless if present.
  (umask 077; mkdir -p "$CONFIG_DIR" "$APP_DIR")

  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

  launch_script "$kind" "$slug" > "$APP/Contents/MacOS/launch"
  chmod +x "$APP/Contents/MacOS/launch"

  # LSUIElement: the wrapper execs and exits, so it must not claim a Dock
  # tile of its own. The visible tile belongs to the real app.
  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${name}</string>
  <key>CFBundleDisplayName</key><string>${name}</string>
  <key>CFBundleIdentifier</key><string>$(bundle_prefix "$kind").${slug}</string>
  <key>CFBundleExecutable</key><string>launch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

  icns="$(icon_of "$src_app" || true)"
  if [ -n "$icns" ]; then
    cp "$icns" "$APP/Contents/Resources/AppIcon.icns"
  else
    echo "  ! no .icns in $src_app (non-fatal)" >&2
  fi

  # Ad-hoc signature. Keeps Gatekeeper and TCC prompts stable across rebuilds.
  codesign --force --sign - "$APP" 2>/dev/null \
    || echo "  ! codesign failed (non-fatal)" >&2

  touch "$APP"
  register -f "$APP"
  BUILT+=("$APP")
  echo
done

# ------------------------------------------------------------- prune ------

# Remove bundles carrying one of our bundle id prefixes that were not built
# above. Profile data under the profile roots is left alone.
for app in "$DEST"/*.app; do
  [ -d "$app" ] || continue
  id="$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
  case "$id" in
    "$(bundle_prefix claude)".*|"$(bundle_prefix codex)".*) ;;
    *) continue ;;
  esac
  keep=false
  for built in ${BUILT[@]+"${BUILT[@]}"}; do
    [ "$built" = "$app" ] && keep=true
  done
  if ! $keep; then
    echo "Removing stale launcher $app"
    register -u "$app" 2>/dev/null || true
    rm -rf "$app"
  fi
done

[ "$REGISTER" = 0 ] || killall Dock 2>/dev/null || true

# ------------------------------------------------------------ verify ------

echo "Built:"
for entry in "${ENTRIES[@]}"; do
  IFS='|' read -r kind slug name <<< "$entry"
  profile="$(profile_root "$kind")/$slug"
  [ -d "$DEST/$name.app" ] || continue
  printf '  %-28s %s in %s\n' "$name.app" \
    "$(du -sh "$profile" 2>/dev/null | cut -f1)" "${profile/#${HOME}/~}"
done

echo
echo "Claude: sign in to each launcher once with the others quit. The claude://"
echo "callback goes to whichever instance registered the scheme last."
