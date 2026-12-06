#!/usr/bin/env bash
# Fresh-machine entrypoint: nix -> ansible -> site.yml
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NIX_BIN=/nix/var/nix/profiles/default/bin/nix

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

if [[ ! -x "$NIX_BIN" ]]; then
  log "Installing Determinate Nix"
  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
    | sh -s -- install --no-confirm
else
  log "Nix already installed"
fi

export PATH="/nix/var/nix/profiles/default/bin:$PATH"

if ! "$NIX_BIN" profile list --json | grep -q '"ansible"'; then
  log "Installing ansible into the nix profile"
  "$NIX_BIN" profile add nixpkgs#ansible
fi

cd "$REPO_DIR"
log "Running site.yml"
exec "$NIX_BIN" shell nixpkgs#ansible -c ansible-playbook site.yml "$@"
