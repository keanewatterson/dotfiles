#!/bin/bash
#
# One-time move from the old Claude profile layout to the Codex-style one.
#
#   migrate-claude-profiles.sh [--apply]
#
# Old: every profile, personal included, under ~/.claude/<slug>/{claude-code,app}
#      and launched through "Claude (<Name>).app" launchers.
# New: personal is the default: Claude Code in ~/.claude and ~/.claude.json,
#      plain Claude.app in ~/Library/Application Support/Claude. Other profiles
#      live in ~/.claude-profiles/<slug>/{claude-code,app}.
#
# Personal is the profile named ${USER}. Without --apply, prints the plan only.
#
# Run it from a plain terminal with every Claude process quit (desktop apps,
# CLI sessions, VS Code), then `chezmoi apply` to rebuild the launchers.
# Applying first would make the launcher builder pre-create empty profile
# directories in ~/.claude-profiles, which this script then refuses to
# overwrite.
#
# Renames only; nothing is deleted except empty directories and .DS_Store.
# The old default app data is kept as "Claude.pre-profiles-<date>".

set -euo pipefail

APPLY=false
case "${1:-}" in
  --apply) APPLY=true ;;
  '') ;;
  *) echo "Usage: $0 [--apply]" >&2; exit 2 ;;
esac

OLD="${HOME}/.claude"
NEW="${HOME}/.claude-profiles"
PERSONAL="${USER}"
PERSONAL_NAME="$(printf '%s' "${USER:0:1}" | tr '[:lower:]' '[:upper:]')${USER:1}"
APP_SUPPORT="${HOME}/Library/Application Support"
DEFAULT_APP="${APP_SUPPORT}/Claude"
STAGE="${HOME}/.claude.migrating"

die() { echo "error: $*" >&2; exit 1; }
run() {
  printf '  %s\n' "$*"
  if $APPLY; then "$@"; fi
}

# ------------------------------------------------------------ checks ------

[ -d "${OLD}/${PERSONAL}/claude-code" ] \
  || die "no personal profile at ${OLD}/${PERSONAL}/claude-code (already migrated?)"
[ -e "${HOME}/.claude.json" ] && die "${HOME}/.claude.json exists; move it aside first"
[ -e "$STAGE" ] && die "${STAGE} exists from an earlier run; inspect it first"

if pgrep -x Claude >/dev/null || pgrep -x claude >/dev/null; then
  $APPLY && die "Claude is running (desktop app, CLI or VS Code extension); quit it first"
  echo "note: Claude is running; it must be quit before --apply"
  echo
fi

# empty_tree <dir>: true if <dir> holds nothing but directories and .DS_Store
empty_tree() { [ -z "$(find "$1" ! -type d ! -name .DS_Store -print -quit)" ]; }

SLUGS=()
for dir in "$OLD"/*/; do
  slug="$(basename "$dir")"
  [ "$slug" = "$PERSONAL" ] && continue
  [ -d "${dir}claude-code" ] || [ -d "${dir}app" ] || continue
  if [ -e "${NEW}/${slug}" ] && ! empty_tree "${NEW}/${slug}"; then
    die "${NEW}/${slug} exists and is not empty"
  fi
  SLUGS+=("$slug")
done

# path rewrites, most specific first: "old|new"
REWRITES=(
  "${OLD}/${PERSONAL}/claude-code|${OLD}"
  "${OLD}/${PERSONAL}/app|${DEFAULT_APP}"
)
for slug in ${SLUGS[@]+"${SLUGS[@]}"}; do
  REWRITES+=("${OLD}/${slug}/|${NEW}/${slug}/")
done

$APPLY || echo "Plan (dry run; pass --apply to execute):"
echo

# ------------------------------------------------------------- moves ------

echo "Profiles to ${NEW}:"
run mkdir -p "$NEW"
for slug in ${SLUGS[@]+"${SLUGS[@]}"}; do
  [ -e "${NEW}/${slug}" ] && run rm -rf "${NEW}/${slug}"
  run mv "${OLD}/${slug}" "${NEW}/${slug}"
done

echo "Personal Claude Code to ${OLD}:"
run mv "$OLD" "$STAGE"
run mv "${STAGE}/${PERSONAL}/claude-code" "$OLD"
if $APPLY; then
  [ -f "${OLD}/.claude.json" ] && run mv "${OLD}/.claude.json" "${HOME}/.claude.json"
else
  run mv "${OLD}/.claude.json" "${HOME}/.claude.json"
fi

echo "Personal desktop app data to ${DEFAULT_APP}:"
if [ -e "$DEFAULT_APP" ]; then
  run mv "$DEFAULT_APP" "${DEFAULT_APP}.pre-profiles-$(date +%Y%m%d)"
fi
if [ -d "${OLD}/${PERSONAL}/app" ] || [ -d "${STAGE}/${PERSONAL}/app" ]; then
  run mv "${STAGE}/${PERSONAL}/app" "$DEFAULT_APP"
fi

echo "Leftovers in ${STAGE}:"
if $APPLY; then
  if empty_tree "$STAGE"; then
    run rm -rf "$STAGE"
  else
    echo "  kept, not empty:"
    find "$STAGE" ! -type d ! -name .DS_Store | sed 's/^/    /'
  fi
else
  echo "  removed if it holds only empty directories and .DS_Store"
fi

# ---------------------------------------------------------- rewrites ------

# Config files that hold absolute profile paths: plugin registries, settings,
# global state, and the desktop app's JSON. Transcripts and history keep the
# old paths; they are records, not config.
rewrite_targets() {
  local configs=("$OLD") apps=("$DEFAULT_APP") slug dir
  for slug in ${SLUGS[@]+"${SLUGS[@]}"}; do
    configs+=("${NEW}/${slug}/claude-code")
    apps+=("${NEW}/${slug}/app")
  done
  [ -f "${HOME}/.claude.json" ] && echo "${HOME}/.claude.json"
  for dir in "${configs[@]}"; do
    [ -d "$dir" ] || continue
    find "$dir" -maxdepth 1 -name '*.json' -type f
    [ -d "${dir}/plugins" ] && find "${dir}/plugins" -maxdepth 1 -name '*.json' -type f
  done
  for dir in "${apps[@]}"; do
    [ -d "$dir" ] || continue
    grep -rIlF --include='*.json' "${OLD}/" "$dir" 2>/dev/null || true
  done
}

echo "Path rewrites:"
for r in "${REWRITES[@]}"; do
  printf '  %s\n    -> %s\n' "${r%%|*}" "${r#*|}"
done
if $APPLY; then
  while IFS= read -r file; do
    grep -qF "${OLD}/" "$file" || continue
    for r in "${REWRITES[@]}"; do
      FROM="${r%%|*}" TO="${r#*|}" perl -pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$file"
    done
    echo "  rewrote ${file/#${HOME}/~}"
  done < <(rewrite_targets | sort -u)
else
  echo "  in: */.claude.json, */settings*.json, plugins/*.json, desktop app *.json"
fi

# -------------------------------------------------------------- next ------

cat <<EOF

Next:
  1. chezmoi apply      rebuilds launchers: "Claude (${PERSONAL_NAME})" goes, profiles move
  2. claude /login      personal; the keychain entry is keyed by config path
  3. clp <slug> /login  each other profile, for the same reason
  4. Open plain Claude.app for personal; restart VS Code from a fresh login
     so it drops the old CLAUDE_CONFIG_DIR.
EOF
