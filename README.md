# terminal-homie

Ansible playbook that turns a fresh Ubuntu/Debian machine into my CLI workstation:
the Alacritty terminal, terminal multiplexing, modal editing, git TUIs, fuzzy finding,
shell history, and the dotfiles that tie them together.

Everything is idempotent. Running it on an already-provisioned machine converges to the
declared state instead of reinstalling.

## Quick start

On a fresh machine:

```bash
sudo apt-get update && sudo apt-get install -y git curl
git clone https://github.com/andriawan/terminal-homie.git
cd terminal-homie
./bootstrap.sh
```

HTTPS is used for the first clone because a fresh machine has no GitHub SSH key yet. Switch
the remote to SSH afterwards if you plan to push from that machine:

```bash
git remote set-url origin git@github.com:andriawan/terminal-homie.git
```

`bootstrap.sh` installs Nix (Determinate Systems), pulls Ansible from the Nix profile, and
runs `site.yml`. Nothing else needs to be pre-installed.

## Layout

```
site.yml                  # the play: role order matters, see below
ansible.cfg               # local connection, roles path, inventory
bootstrap.sh              # fresh-machine entrypoint (nix -> ansible -> site.yml)
inventory/hosts.yml       # localhost with ansible_connection: local
group_vars/all.yml        # pinned versions, package list, arch mappings, paths

roles/
  base/       apt packages, fd/bat renames
  nix/        Determinate Nix + ansible itself
  cli_tools/  GitHub-release TUIs, chezmoi, atuin, Nerd Font
  node/       nvm + Node LTS
  shell/      oh-my-zsh + zsh as login shell
  dotfiles/   chezmoi init --apply against the dotfiles repo
  tmux/       tmux plugin manager
```

## Why each role exists

**base** — Installs the Debian/Ubuntu packages that are either stable enough to trust from
apt (`git`, `tmux`, `zsh`, `keychain`, `fzf`, `ripgrep`, `direnv`, `wl-clipboard`, `alacritty`)
or required as build/CLI infrastructure. Ubuntu ships `fd` as `fdfind` and `bat` as `batcat`,
so both get symlinked to their upstream names — my shell configs and muscle memory expect
`fd` and `bat`.

**nix** — Installs Determinate Nix, then `nix profile add nixpkgs#ansible`. Ansible is
deliberately *not* an apt dependency: this keeps the playbook's own toolchain independent of
the distro's Python packaging, and on a fresh box Nix plus one command is the entire
bootstrap surface. The role short-circuits if `nix` is already present.

**cli_tools** — The tools whose apt versions are too old or simply absent. Each is a pinned
GitHub release, extracted under `/opt/<tool>` and symlinked into `/usr/local/bin`:

| Tool | Installed from | Why not apt |
| --- | --- | --- |
| `nvim` | neovim release tarball | apt lacks the release channel/Lua features the config uses |
| `yazi` | yazi release zip | not packaged in older Ubuntu; ships `ya` too |
| `lazygit` | lazygit release tarball | apt version lags well behind |
| `lazyssh` | `Adembc/lazyssh` release | not in apt at all |
| `atuin` | `atuin-installer.sh` | installs to `~/.atuin/bin`, matching the `.zshrc` hook |
| `chezmoi` | chezmoi release tarball | needed *before* dotfiles can be applied |
| Nerd Font | `ryanoasis/nerd-fonts` zip | apt's `fonts-jetbrains-mono` has no patched glyphs |

**Nerd Font** — Alacritty itself is a plain apt package, but its chezmoi-managed config
requests `JetBrainsMono Nerd Font`, and the apt font package ships no Nerd Font glyphs. The
role installs the patched build to `~/.local/share/fonts/JetBrainsMono`, records the version
in the same `.version` file, and runs `fc-cache -f`. Without this, a fresh machine gets
Alacritty with icon glyphs rendered as boxes. The archive is flat (96 `.ttf` files), so it
extracts directly into the font directory.

Version state is tracked in `/opt/<tool>/.version`, so re-running only downloads when the
pinned version in `group_vars/all.yml` changes. Downloads land in
`/tmp/terminal-homie-downloads` (a fixed path rather than a tempfile, so `--check` runs render
correctly).

Three notes on atuin, all of which cost time to discover:

- It uses `atuin-installer.sh`, **not** `setup.atuin.sh`. The latter runs an interactive
  `atuin setup` and hangs Ansible.
- `ATUIN_NO_MODIFY_PATH=1` stops it editing shell rc files (chezmoi owns those), but it also
  skips writing `~/.atuin/bin/env` — so that file is written explicitly by the role.
- It is not version-pinned, because the installer always takes the current release.


Note: `lazyssh` is `github.com/Adembc/lazyssh`, **not** `NathanEpstein/lazyssh` — the latter
has no releases and the name is misleading if you go looking for it.

**node** — Node comes from `nvm` because `.zshrc` sources `nvm.sh` and the workflow expects
`nvm use`. The role clones nvm at a pinned tag and installs Node LTS only if no nvm-managed
node is present, so switching Node versions later is not clobbered.

**shell** — Clones oh-my-zsh instead of running its installer. The upstream installer
rewrites `~/.zshrc`, which would fight chezmoi for ownership of that file. Sets `zsh` as the
login shell via `user`.

**dotfiles** — `chezmoi init --apply` against `andriawan/dotfiles`. The repo is public, so
bootstrap uses the HTTPS URL on a fresh machine with no SSH key; once `~/.ssh` exists the
remote is switched back to `git@github.com:...`. This role runs *after* shell because
oh-my-zsh must exist before a `.zshrc` that sources it is useful.

**tmux** — Clones TPM to `~/.tmux/plugins/tpm`, which `.tmux.conf` runs. Plugins
themselves are installed by TPM on first `tmux` start (`prefix + I`), not by Ansible, because
TPM's installer is interactive.

## Ordering constraints

The role order in `site.yml` is load-bearing:

1. `base` before everything — downloads need `curl`/`git`, and `unzip` is required for yazi.
2. `nix` before `cli_tools` only matters on a truly fresh box (Nix is how Ansible exists).
3. `shell` before `dotfiles` — `.zshrc` sources oh-my-zsh.
4. `dotfiles` last — it overwrites shell config, so nothing after it should depend on the
   pre-chezmoi state.

## Common commands

```bash
# full provision
./bootstrap.sh

# targeted runs
ansible-playbook site.yml --tags tools
ansible-playbook site.yml --tags dotfiles
ansible-playbook site.yml --skip-tags node

# preview without changing anything
ansible-playbook site.yml --check --diff

# upgrade one tool: bump the version in group_vars/all.yml, then
ansible-playbook site.yml --tags tools
```

## Changing what gets installed

- **Add a tool** — if it is in apt, append to `base_packages` in `group_vars/all.yml`. If it
  needs an upstream binary, append an entry to `opt_tools` in
  `roles/cli_tools/defaults/main.yml` (`name`, `version`, `url`, `root`, `binaries`) and bump
  `cli_versions`.
- **Upgrade a pinned tool** — change its value under `cli_versions` in `group_vars/all.yml`.
- **Add a machine-specific package** — put it in `group_vars/all.yml`; there is intentionally
  only one package list to avoid drift.

`root` in `opt_tools` is the wrapper directory inside the archive. Neovim and yazi archives
contain one (`nvim-linux-x86_64/`, `yazi-x86_64-unknown-linux-gnu/`); lazygit and lazyssh
archives are flat, so `root` is `""`. Getting this wrong produces symlinks to nonexistent
binaries, not a failed install.

## Assumptions

- Ubuntu/Debian (apt) on `x86_64` or `arm64`. Arch mappings for both are already in
  `group_vars/all.yml`.
- Runs against `localhost`; root-requiring tasks escalate with `become` (needs sudo).
- Arch Linux/NixOS are **not** supported — `base` is apt-specific.

## Troubleshooting

**`sudo: interactive authentication is required`** — the playbook escalates with `become`.
Run it as a user with passwordless sudo, or run with `-K` to supply a sudo password.

**Nix command not found after install** — Nix writes to `/nix/var/nix/profiles/default/bin`.
`bootstrap.sh` prepends that to `PATH`; a manual shell needs the same, or a re-login.

**`.zshrc` reverted my changes** — chezmoi owns it. Edit
`~/.local/share/chezmoi/dot_zshrc` and run `chezmoi apply`, never edit `~/.zshrc` directly.

**A GitHub download 404s** — a pinned version was bumped without its asset name following
the upstream rename. Check `cli_versions` against the release page; asset naming differs per
project (`v` prefixes, `x86_64` vs `amd64` vs `aarch64`).
