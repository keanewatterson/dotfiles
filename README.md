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
| `~/.config/claude-launchers/<name>`    | `build-claude-launchers.sh`   |
| `~/.local/share/raycast/scripts/launch-<name>.sh` | Raycast            |

```sh
# overlay data
resources/utility/edit-overlay.sh <name>

# drop-in files
chezmoi add --encrypt ~/.config/zsh/conf.d/<name>.zsh
chezmoi edit ~/.config/zsh/conf.d/<name>.zsh
```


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


