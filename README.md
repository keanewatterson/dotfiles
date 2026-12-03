# dotfiles

Dotfiles and package installation for macOS and linux managed with [chezmoi](https://chezmoi.io).

## Quick Start
Install chezmoi using default installer and initialize via public repository.

```sh
sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "${HOME}/.local/bin" init --apply https://github.com/keanewatterson/dotfiles.git
```

## Overlays

Base configuration applies everywhere. Overlays add project or organization
configuration on top of it, are age-encrypted, and are selected with the
`Overlays` prompt during `chezmoi init`. Any combination may be selected; none
is the default.

Reselect overlays with `chezmoi init --prompt`, or edit `instance.overlays` in
`~/.config/chezmoi/chezmoi.toml`.

An overlay `<name>` consists of:

- `home/.overlays/<name>.toml.age`: required. Its presence makes the overlay
  selectable. Holds values merged into base templates: `brew` and `cask`
  packages, `omp_gcp_projects` prompt labels. May be otherwise empty.
- Encrypted drop-in files whose file name contains `<name>`. Files of
  unselected overlays are ignored by `.chezmoiignore`.

| Drop-in target                         | Loaded by                     |
|----------------------------------------|-------------------------------|
| `~/.config/zsh/conf.d/<name>.zsh`      | `.zshrc`                      |
| `~/.config/claude-launchers/<name>`    | `build-app-launchers.sh`      |
| `~/.config/codex-launchers/<name>`     | `build-app-launchers.sh`      |
| `~/.codex-profiles/<name>/codex/`      | Codex (`CODEX_HOME`)          |
| `~/Projects/<Name>/.mise.toml`         | mise: `CLAUDE_CONFIG_DIR`, `CODEX_HOME` by folder |
| `~/.local/share/raycast/scripts/launch-<name>.sh` | Raycast            |

```sh
# overlay data
resources/utility/edit-overlay.sh <name>

# drop-in files
chezmoi add --encrypt ~/.config/zsh/conf.d/<name>.zsh
chezmoi edit ~/.config/zsh/conf.d/<name>.zsh
```


## App profiles

Claude.app and ChatGPT.app (Codex) run one instance per account profile, each
with its own config and desktop app state. `resources/utility/build-app-launchers.sh`
builds a thin launcher bundle in `~/Applications` per profile and removes
launchers whose drop-in line is gone; on macOS `chezmoi apply` reruns it when the
builder, the overlay selection or a selected drop-in changes. Drop-in lines are
`slug|Bundle display name`.

| App    | Personal                                        | Profile `<slug>`                              |
|--------|-------------------------------------------------|-----------------------------------------------|
| Claude | plain Claude.app, `~/.claude`, `~/.claude.json` | `~/.claude-profiles/<slug>/{claude-code,app}` |
| Codex  | plain ChatGPT.app, `~/.codex`                   | `~/.codex-profiles/<slug>/{codex,app}`        |

The plain apps and CLIs are the personal profile; only other profiles get
launchers. Claude launchers set `CLAUDE_CONFIG_DIR` and `--user-data-dir`.
Codex launchers set `CODEX_HOME` and `CODEX_ELECTRON_USER_DATA_PATH`; the app
reads its user data path from the latter, not from `--user-data-dir`. Never
export `CLAUDE_CONFIG_DIR` or `CODEX_HOME` globally: the plain apps load the
login shell environment and would pick them up.

From a shell, `cllp [slug]` and `cxlp [slug]` open the desktop apps, and
`clp <slug> [args]` and `cxp <slug> [args]` run the CLIs with a profile;
`clsc [slug]` points the current shell at one. An overlay's encrypted
`.mise.toml` in its project folder sets `CLAUDE_CONFIG_DIR` and `CODEX_HOME` so
the CLIs switch profile by folder; `cllp` and `cxlp` without a slug follow them.

`resources/utility/migrate-claude-profiles.sh` moved the old layout, where every
Claude profile including personal lived in `~/.claude/<slug>/`, to this one.

## Portable paths

User paths resolve from `${HOME}`, `${USER}`, and XDG variables. Chezmoi helpers
use the configured working tree and source directory, including custom checkout
locations.


## Development
Evaluate template modifications based on chezmoi mode.
```sh
# initialization
chezmoi init --source . --config /tmp/test-chezmoi-init.toml

# general case
chezmoi execute-template < /tmp/test.tmpl
chezmoi edit /path/to/encrypted-template

chezmoi -v apply --dry-run
```

Develop on a branch in a worktree so the live source directory stays on `main`,
then render the live source and each overlay combination of the worktree into
sandboxes, diff them, and check overlay behavior. Scripts are not run and
`$HOME` is not touched.
```sh
git worktree add ../chezmoi-<branch> -b <branch>
../chezmoi-<branch>/resources/utility/test-overlays.sh /tmp/overlays-test
```


