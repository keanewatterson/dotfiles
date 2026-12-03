#!/bin/bash
#
# Render dotfiles into sandbox directories and check overlay behavior.
#
#   test-overlays.sh [output-dir]
#
# Renders the baseline (the live source directory with the live config) and
# this checkout once per overlay combination, without running scripts and
# without touching $HOME. Config answers are reused from the live config; only
# the overlay selection varies. Then:
#
#   - writes diff -r of each combination against the baseline to <combo>.diff
#   - asserts unselected overlay files are not managed
#   - asserts overlay aliases are present or absent in an interactive zsh
#   - asserts overlay casks appear only in the selected package scripts
#
# Exits non-zero if any assertion fails. Review the .diff files by hand.

set -euo pipefail

checkout="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
live="${CHEZMOI_LIVE_DIR:-${HOME}/.local/share/chezmoi}"
live_config="${XDG_CONFIG_HOME:-${HOME}/.config}/chezmoi/chezmoi.toml"
out="${1:-$(mktemp -d)}"
mkdir -p "$out"

failures=0
pass() { printf '  pass  %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*"; failures=$((failures + 1)); }

# render <name> <source> <config>
render() {
  rm -rf "${out:?}/$1"
  mkdir -p "${out}/$1"
  chezmoi apply --force --no-tty --exclude=scripts \
    --source "$2" --config "$3" --destination "${out}/$1" \
    --cache "${out}/.cache-$1" --persistent-state "${out}/.state-$1.boltdb"
}

# config <combo>: "" for no overlays, otherwise "a/b"
# --promptMultichoice cannot express an empty selection, so "none" is rendered
# with one overlay and then emptied.
config() {
  local name="${1:-none}"
  local file="${out}/config-${name//\//,}.toml"
  chezmoi execute-template --init --no-tty --source "$checkout" --config "$live_config" \
    --promptMultichoice "Overlays=${1:-olilo}" \
    < "${checkout}/home/.chezmoi.toml.tmpl" > "$file"
  [ -n "$1" ] || sed -i '' 's/^\( *overlays = \).*/\1[]/' "$file"
  echo "$file"
}

echo "Output: $out"

echo "Render baseline: $live"
render baseline "$live" "$live_config"

combos=("" "olilo" "curewise" "olilo/curewise")

for combo in "${combos[@]}"; do
  name="${combo:-none}"
  name="${name//\//,}"
  echo
  echo "Overlays: ${name}"

  cfg="$(config "$combo")"
  render "$name" "$checkout" "$cfg"
  diff -r "${out}/baseline" "${out}/${name}" > "${out}/${name}.diff" || true
  echo "  diff  ${out}/${name}.diff ($(grep -c '^[<>]' "${out}/${name}.diff" || true) changed lines)"

  managed="$(chezmoi managed --source "$checkout" --config "$cfg")"
  zdotdir="${out}/${name}/.config/zsh"
  zsh -n "${zdotdir}/.zshrc" && pass ".zshrc syntax" || fail ".zshrc syntax"

  packages="$(chezmoi execute-template --source "$checkout" --config "$cfg" \
    < "${checkout}/home/.chezmoiscripts/darwin/run_onchange_before_10-install-packages-darwin.zsh.tmpl")"

  for overlay in olilo curewise; do
    case "$overlay" in
      olilo) alias_name=depg ;;
      curewise) alias_name=gcdev ;;
    esac

    if [[ "/${combo}/" == */${overlay}/* ]]; then
      grep -qi "$overlay" <<< "$managed" && pass "${overlay} files managed" || fail "${overlay} files managed"
      ZDOTDIR="$zdotdir" zsh -i -c "alias ${alias_name}" > /dev/null 2>&1 \
        && pass "${overlay} alias ${alias_name} defined" || fail "${overlay} alias ${alias_name} defined"
    else
      grep -qi "$overlay" <<< "$managed" && fail "${overlay} files not managed" || pass "${overlay} files not managed"
      ZDOTDIR="$zdotdir" zsh -i -c "alias ${alias_name}" > /dev/null 2>&1 \
        && fail "${overlay} alias ${alias_name} absent" || pass "${overlay} alias ${alias_name} absent"
    fi
  done

  if [[ "/${combo}/" == */curewise/* ]]; then
    grep -q 'cask "gcloud-cli"' <<< "$packages" && pass "gcloud-cli cask" || fail "gcloud-cli cask"
  else
    grep -q 'cask "gcloud-cli"' <<< "$packages" && fail "no gcloud-cli cask" || pass "no gcloud-cli cask"
  fi

  # app profiles: profile functions everywhere, CureWise Codex profile only with curewise
  for fn in cllp clp clsc cxlp cxp; do
    ZDOTDIR="$zdotdir" zsh -i -c "whence -w ${fn}" 2>/dev/null | grep -q ': function$' \
      && pass "function ${fn} defined" || fail "function ${fn} defined"
  done

  launchers="$(chezmoi execute-template --source "$checkout" --config "$cfg" \
    < "${checkout}/home/.chezmoiscripts/darwin/run_onchange_after_60-build-app-launchers.zsh.tmpl")"
  codex_files=(
    .config/codex-launchers/curewise
    .codex-profiles/curewise/codex/config.toml
    .codex-profiles/curewise/codex/AGENTS.md
  )
  if [[ "/${combo}/" == */curewise/* ]]; then
    for f in "${codex_files[@]}"; do
      grep -qx "$f" <<< "$managed" && pass "managed ${f}" || fail "managed ${f}"
    done
    if [ -d "${HOME}/Projects/CureWise" ]; then
      grep -qx 'Projects/CureWise/.mise.toml' <<< "$managed" \
        && pass "managed Projects/CureWise/.mise.toml" || fail "managed Projects/CureWise/.mise.toml"
    fi
    grep -q '^# codex drop-in hash:' <<< "$launchers" \
      && pass "launcher script tracks codex drop-in" || fail "launcher script tracks codex drop-in"
  else
    for d in .config/codex-launchers .codex-profiles; do
      grep -q "^${d}" <<< "$managed" && fail "${d} not managed" || pass "${d} not managed"
    done
    grep -q '^# codex drop-in hash:' <<< "$launchers" \
      && fail "launcher script ignores codex drop-in" || pass "launcher script ignores codex drop-in"
  fi
  if [[ -z "$combo" ]]; then
    grep -q '^\.config/claude-launchers' <<< "$managed" \
      && fail ".config/claude-launchers not managed" || pass ".config/claude-launchers not managed"
  fi

  # the personal Claude profile is the default: nothing exports CLAUDE_CONFIG_DIR
  grep -q 'CLAUDE_CONFIG_DIR=' "${zdotdir}/.zshrc" \
    && fail ".zshrc leaves CLAUDE_CONFIG_DIR unset" || pass ".zshrc leaves CLAUDE_CONFIG_DIR unset"

  # build launchers into the sandbox from the rendered drop-ins
  if [ -d /Applications/Claude.app ] && [ -d /Applications/ChatGPT.app ]; then
    apps="${out}/${name}-apps"
    rm -rf "$apps"
    HOME="${out}/${name}" XDG_CONFIG_HOME="${out}/${name}/.config" \
      APP_LAUNCHER_DIR="$apps" APP_LAUNCHER_REGISTER=0 \
      /bin/bash "${checkout}/resources/utility/build-app-launchers.sh" > "${out}/${name}-apps.log" 2>&1 \
      && pass "build-app-launchers.sh runs" || fail "build-app-launchers.sh runs (${out}/${name}-apps.log)"
    personal="$(find "$apps" -maxdepth 1 -name 'Claude (*' ! -name 'Claude (CureWise).app' 2>/dev/null)"
    [ -z "$personal" ] && pass "no personal Claude launcher" || fail "no personal Claude launcher: ${personal}"
    if [[ "/${combo}/" == */curewise/* ]]; then
      grep -q '/\.claude-profiles/curewise/claude-code' "${apps}/Claude (CureWise).app/Contents/MacOS/launch" 2>/dev/null \
        && pass "Claude (CureWise) uses ~/.claude-profiles" || fail "Claude (CureWise) uses ~/.claude-profiles"
      [ -d "${apps}/Codex (CureWise).app" ] && pass "Codex (CureWise) built" || fail "Codex (CureWise) built"
    else
      [ -z "$(ls -A "$apps" 2>/dev/null)" ] && pass "no launchers built" || fail "no launchers built"
    fi
  fi
done

echo
echo "Leak check: tracked plaintext mentioning overlay content"
leaks="$(git -C "$checkout" grep -IliE 'curewise|depg|gcdev' -- ':!*.age' ':!README.md' ':!resources/utility/test-overlays.sh' || true)"
[ -z "$leaks" ] && pass "no plaintext overlay content" || fail "plaintext overlay content: ${leaks//$'\n'/ }"

echo
if (( failures )); then
  echo "${failures} failure(s)"
  exit 1
fi
echo "All checks passed"
