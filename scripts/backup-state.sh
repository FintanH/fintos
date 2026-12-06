#!/usr/bin/env bash
# Back up the machine state that Nix can't recreate, as one
# passphrase-encrypted archive. Store the result somewhere off this laptop
# (password manager, cloud drive, USB stick).
#
#   scripts/backup-state.sh [output-file]
#
# Restore on a new machine (see docs/new-machine.md):
#
#   nix shell nixpkgs#age -c age -d fintos-state-*.tar.age | tar -x -C ~
set -euo pipefail

# Use age from nixpkgs if it isn't installed.
if ! command -v age >/dev/null 2>&1; then
  exec nix --extra-experimental-features 'nix-command flakes' \
    shell nixpkgs#age -c "$0" "$@"
fi

out="${1:-$PWD/fintos-state-$(date +%F).tar.age}"

# Paths relative to $HOME. Keep docs/new-machine.md in sync.
candidates=(
  .config/sops/age/keys.txt   # decrypts secrets/secrets.yaml (irreplaceable)
  .ssh                        # login/signing keys (lib/user.nix sshKeys)
  .radicle/keys               # Radicle identity
  .emacs.d/custom.el          # Emacs customize settings (nice to have)
)
# microvm SSH host keys; playground's is also a sops recipient.
for d in "$HOME"/microvm/*/ssh-host-keys; do
  [ -d "$d" ] && candidates+=("${d#"$HOME"/}")
done

paths=()
for p in "${candidates[@]}"; do
  if [ -e "$HOME/$p" ]; then
    paths+=("$p")
  else
    echo "skip (missing): ~/$p" >&2
  fi
done

if [ ${#paths[@]} -eq 0 ]; then
  echo "Nothing to back up." >&2
  exit 1
fi

echo "Backing up:" >&2
printf '  ~/%s\n' "${paths[@]}" >&2

umask 077
tar -C "$HOME" -c "${paths[@]}" | age -p -o "$out"
echo "Wrote $out" >&2
echo "Keep it off this machine; it contains private keys (encrypted with your passphrase)." >&2
