#!/usr/bin/env bash
# Back up the machine state that Nix can't recreate, as one
# passphrase-encrypted archive. Store the result somewhere off this machine
# (password manager, cloud drive, USB stick).
#
#   scripts/backup-state.sh [output-file]
#
# The archive is for THIS machine: it holds its Radicle identity and Tor
# onion key, which must not be restored onto a different machine. Restore
# (see docs/new-machine.md, step 5):
#
#   mkdir restore && nix shell nixpkgs#age -c age -d fintos-state-<host>-*.tar.age | tar -x -C restore
#   tar -x -C ~ -f restore/home.tar
#   sudo tar -x -C / -f restore/system.tar   # if present
set -euo pipefail

# Use age from nixpkgs if it isn't installed.
if ! command -v age >/dev/null 2>&1; then
  exec nix --extra-experimental-features 'nix-command flakes' \
    shell nixpkgs#age -c "$0" "$@"
fi

host="$(hostname)"
out="${1:-$PWD/fintos-state-$host-$(date +%F).tar.age}"

# Paths relative to $HOME. Keep docs/new-machine.md in sync.
candidates=(
  .config/sops/age/keys.txt   # decrypts secrets/secrets.yaml (irreplaceable)
  .ssh                        # login/signing keys (lib/user.nix sshKeys)
  .radicle/keys               # this machine's Radicle identity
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
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

tar -C "$HOME" -cf "$stage/home.tar" "${paths[@]}"

# This machine's Tor onion service keys (its Radicle onion address).
# Owned by the tor user, so this part needs sudo.
system=(var/lib/tor/onion)
if sudo test -d /var/lib/tor/onion; then
  echo "Backing up (sudo):" >&2
  printf '  /%s\n' "${system[@]}" >&2
  sudo tar -C / -cf "$stage/system.tar" "${system[@]}"
  sudo chown "$(id -u):$(id -g)" "$stage/system.tar"
else
  echo "skip (missing): /var/lib/tor/onion" >&2
fi

tar -C "$stage" -c . | age -p -o "$out"
echo "Wrote $out" >&2
echo "Keep it off this machine; it contains private keys (encrypted with your passphrase)." >&2
