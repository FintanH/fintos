# Setting up a new machine

How to go from a blank laptop to a working `haptop`, and what to back up so
that's quick. Written after rebuilding from a dead SSD in December 2026.

Most of the setup is declarative. The steps below cover the few things
Nix can't create for you: private keys, the hardware scan and accounts.

## What Nix does for you

After the first rebuild these are created or fixed automatically:

| What | Where |
| --- | --- |
| microvm SSH host keys (generated if missing) | `microvm.nix`, `microvm-ssh-host-keys.service` |
| `~/microvm/<vm>`, `~/Developer`, `~/.radicle/{storage,cobs}` (owned by you) | `microvm.nix`, tmpfiles |
| rustup default toolchain (`stable`) with `rust-analyzer` and `rust-src` | `profiles/rust.nix`, home-manager activation |
| microvm disk images in `/var/lib/microvms/<vm>/` (start empty) | microvm.nix module |
| Boot doesn't fail if sops can't decrypt yet | `configuration.nix`, `piVmSecrets` |
| Emacs starts without `~/.emacs.d/custom.el` | `home/emacs/default.nix` |

## Back up these (the only irreplaceable state)

Run this now and then, and keep the output off the laptop:

```bash
scripts/backup-state.sh          # writes fintos-state-<date>.tar.age, asks for a passphrase
```

It collects:

| Path | Why it matters |
| --- | --- |
| `~/.config/sops/age/keys.txt` | **The only way to decrypt `secrets/secrets.yaml`.** Losing it means recreating every secret. |
| `~/.ssh/` | Your SSH keys. `lib/user.nix` (`sshKeys`) lists the public halves, and the VMs only accept `sshKeys.haptop`. |
| `~/microvm/*/ssh-host-keys/` | VM host keys. Playground's is also a sops recipient. If they're regenerated, the VMs get new identities. |
| `~/.radicle/keys/` | Radicle identity. Its passphrase is `rad_passphrase` in sops. |
| `~/.emacs.d/custom.el` | Emacs customize settings (nice to have). |

Also make sure `.sops.yaml` is committed. It lists the public keys that
`secrets/secrets.yaml` is encrypted for.

## Fresh install

### 1. Install NixOS

Use the graphical installer. Disk encryption is optional either way: the
installer records what you chose in the generated config, and step 3 carries
that over.

### 2. Get this repo

```bash
nix-shell -p git --run 'git clone https://github.com/FintanH/fintos ~/fintos'
cd ~/fintos
```

### 3. Use this machine's hardware config

```bash
cp /etc/nixos/hardware-configuration.nix ./hardware-configuration.nix
grep -n 'luks\|initrd.secrets' /etc/nixos/configuration.nix
```

If you encrypted the disk, the installer also puts some LUKS lines in
`/etc/nixos/configuration.nix` (often the swap partition). Copy any lines the
`grep` finds into `hardware-configuration.nix`. Without them, boot hangs
waiting for a device that is never unlocked.

### 4. Check the network interface name

```bash
ip link
```

Make sure `externalInterface` in `microvm/network.nix` matches the Wi-Fi
interface (currently `wlp192s0`). The VMs have no internet access otherwise.

### 5. Restore your keys

**With a backup:**

```bash
nix shell nixpkgs#age -c age -d fintos-state-*.tar.age | tar -x -C ~
```

Skip to step 6.

**Without a backup (keys lost):**

1. Create a new sops key and re-create the secrets:
   ```bash
   nix shell nixpkgs#age nixpkgs#sops nixpkgs#ssh-to-age
   mkdir -p ~/.config/sops/age
   age-keygen -o ~/.config/sops/age/keys.txt      # prints the public key
   ```
   Put that public key in `.sops.yaml` in place of the old `haptop` key. The
   old `secrets/secrets.yaml` can't be decrypted any more, so replace it:
   ```bash
   rm secrets/secrets.yaml
   sops secrets/secrets.yaml
   ```
   It needs `anthropic_api_key`, `gemini_api_key`, `openrouter_api_key` and
   `rad_passphrase`. Issue new API keys and revoke the old ones.
2. Create a new SSH key and put the public key in `lib/user.nix` as
   `sshKeys.haptop` (and `primary` if that one was lost too):
   ```bash
   ssh-keygen -t ed25519 -C "fintohaps@haptop"
   ```
3. VM host keys are generated during the first rebuild (step 6). Afterwards,
   give playground its new sops recipient:
   ```bash
   ssh-to-age < ~/microvm/playground/ssh-host-keys/ssh_host_ed25519_key.pub
   # put the output in .sops.yaml as the playground key, then:
   sops updatekeys secrets/secrets.yaml
   ```
   Rebuild again after this.

### 6. Build and reboot

Flakes aren't enabled on a fresh install yet, so pass that in for the first
build:

```bash
sudo env NIX_CONFIG=$'experimental-features = nix-command flakes\naccept-flake-config = true' \
  nixos-rebuild boot --flake .#haptop
reboot
```

After this, plain `sudo nixos-rebuild switch --flake fintos` works.

### 7. After the first boot

```bash
rad auth                       # only if ~/.radicle/keys wasn't restored
systemctl status microvm@pi    # pi autostarts; playground: sudo systemctl start microvm@playground
ssh fintohaps@192.168.83.8     # pi   (192.168.83.7 = playground)
```

The rustup toolchain downloads during the first home-manager activation. If
that ran without network, run `sudo nixos-rebuild switch --flake fintos` again
once you're online.

Commit and push everything you changed (`hardware-configuration.nix`,
`.sops.yaml`, `secrets/secrets.yaml`, `lib/user.nix`), then run
`scripts/backup-state.sh`.

## Troubleshooting

Problems hit during the December 2026 rebuild, and their causes:

| Symptom | Cause / fix |
| --- | --- |
| Boot stops at `Switch root target contains no usable init` | Activation failed inside the systemd initrd (the default since NixOS 26.05), so `/run/current-system` was never created. An activation snippet must never `exit`. Find the failing one with `rd.systemd.break=pre-switch-root` on the kernel command line (press `e` in systemd-boot) and `journalctl -b` in the shell that opens. |
| Boot hangs waiting for a disk / LUKS device | The hardware config is from another machine, or the installer's LUKS lines weren't carried over. See step 3. |
| `Dependency failed for MicroVM 'pi'`, with `ssh-host-keys does not exist` in `journalctl -u 'microvm*pi*'` | `microvm-ssh-host-keys.service` didn't run. Check `systemctl status microvm-ssh-host-keys`. |
| `mkdir: Permission denied` under `~/microvm` | The directory was created by root. Fix with `sudo chown -R "$USER:$(id -gn)" ~/microvm`. |
| `ssh: Permission denied (publickey)` to a VM | `sshKeys.haptop` in `lib/user.nix` isn't your current `~/.ssh/id_ed25519.pub`. Update it, rebuild, then `sudo systemctl restart microvm@pi`. |
| rust-analyzer: `rustup could not choose a version` | No default toolchain yet. Rebuild while online; the activation step installs it. |
| `sudo grep ... /boot/loader/entries/*.conf: No such file` | `/boot` is readable only by root, so the `*` doesn't expand. Use `sudo sh -c '...'`. |
