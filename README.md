# NixOS Configuration

Personal NixOS configuration managed with flakes. One configuration per
machine in `hosts/` (currently `haptop`, a Framework 13 laptop), sharing
everything else.

## Quick Start

```bash
# Build the system for this machine (picks hosts/<hostname>)
sudo nixos-rebuild switch --flake .

# Or from anywhere (registered in nix registry), naming the host
sudo nixos-rebuild switch --flake fintos#haptop
```

Setting up a new machine, adding a host, or recovering from a lost disk?
See [docs/new-machine.md](docs/new-machine.md). Back up the state Nix can't
recreate (sops age key, SSH keys, VM host keys) with `scripts/backup-state.sh`.

## Directory Structure

```
.
├── flake.nix                   # Inputs; mkHost builds one system per hosts/<name>
├── home.nix                    # Home-manager entry point (all hosts)
│
├── hosts/                      # One directory per machine
│   └── haptop/                 # Framework 13 (AMD AI 300) laptop
│       ├── default.nix         # Hardware module, hostname, roles, stateVersion
│       └── hardware-configuration.nix  # Generated hardware scan
│
├── lib/                        # Shared constants
│   └── user.nix                # Centralized user identity (name, email, SSH keys)
│
├── agent/                      # Shared by the coding agents (pi, Claude Code)
│   ├── instructions/           # Global instructions: shared.md + per-tool parts
│   ├── skills.nix              # Dev skills linked into both tools
│   ├── models.nix              # Ollama model definitions
│   └── openrouter-models.nix   # OpenRouter models for pi
│
├── modules/                    # Reusable modules
│   ├── nixos/
│   │   ├── common.nix          # Shared system config, imported by every host
│   │   ├── agent-host.nix      # Role: microVMs, VM secrets, Ollama
│   │   ├── radicle.nix         # Per-host Radicle identity options
│   │   └── gnome.nix, tor.nix, zsh.nix
│   └── home-manager/
│       └── programs/pi.nix     # pi coding agent (imported by microvms/pi.nix)
│
├── profiles/                   # Profiles that configure modules for this user
│   ├── radicle.nix             # Radicle node restart on config change
│   ├── radicle-service.nix     # Radicle service config (sops secrets, connect peers)
│   └── rust.nix                # Rust toolchain (rustup, cargo config)
│
├── home/                       # Home-manager feature configurations
│   ├── emacs/                  # Emacs (rycee emacs-init module)
│   │   ├── default.nix         # Entry point, prelude, packages
│   │   ├── base.nix            # Core packages (autorevert, saveplace)
│   │   ├── ui.nix              # Theme (base16, beacon, nyan-mode)
│   │   ├── org.nix             # Org-mode
│   │   └── languages/          # Per-language support (rust, nix, haskell, web)
│   ├── git.nix                 # Git + delta + difftastic
│   ├── zsh.nix                 # Zsh + autosuggestions + direnv
│   ├── starship.nix            # Starship prompt
│   ├── trend.nix               # trend (momentum trading), weekly timer
│   ├── secrets.nix             # sops-nix home-manager secrets
│   └── destiny.nix             # Custom package derivation
│
├── overlays/                   # Nixpkgs overlays
│   ├── radicle-node.nix        # Radicle 1.8.0 (ahead of nixpkgs)
│   └── pi-packages.nix         # Pi extensions + RustDex CLI
│
├── microvm.nix                 # MicroVM declarations (pi, playground)
├── microvm/                    # MicroVM infrastructure
│   ├── base.nix                # Parameterized base for all VMs
│   ├── home.nix                # Home-manager for VM guests
│   └── network.nix             # Bridge + NAT for VM networking
├── microvms/                   # Per-VM NixOS extensions
│   ├── pi.nix                  # Coding agent VM (pi + Claude Code)
│   └── playground.nix          # General-purpose VM
│
├── docs/
│   ├── new-machine.md          # Fresh install / disaster recovery runbook
│   └── trend.md                # trend: keys, weekly timer, routine
├── scripts/
│   └── backup-state.sh         # Encrypted backup of keys Nix can't recreate
│
└── secrets/                    # SOPS-encrypted secrets
    └── secrets.yaml
```

### Conventions

- **`hosts/<name>/`** holds only what differs per machine: hardware (from
  [nixos-hardware](https://github.com/NixOS/nixos-hardware)), the hardware
  scan, hostname, `stateVersion`, its Radicle identity settings
  (`fintos.radicle`, one identity per machine), and which roles it imports
- **`modules/nixos/common.nix`** is shared by every host; optional roles such
  as `agent-host.nix` are imported by the hosts that want them
- **`modules/`** contains reusable modules (option-defining ones use `mkOption`, `mkEnableOption`)
- **`profiles/`** contains configurations that *set values* on those modules
- **`home/`** contains home-manager feature configs (programs, shells, editors)
- **`lib/user.nix`** is the single source of truth for user identity — imported wherever user constants are needed
- **`agent/models.nix`** defines Ollama models as an attrset, consumed by `modules/nixos/agent-host.nix`, `microvms/pi.nix` and `emacs/default.nix`

## Secrets

Secrets (API keys, passphrases) are managed with [sops-nix](https://github.com/Mic92/sops-nix) and encrypted in `secrets/secrets.yaml`.

```bash
# Edit secrets
sops secrets/secrets.yaml

# After updating age keys in .sops.yaml
sops updatekeys secrets/secrets.yaml
```

`.sops.yaml` (committed) lists the age public keys the file is encrypted for:
the host key in `~/.config/sops/age/keys.txt` and the playground VM's SSH
host key. Back the private key up; without it the secrets can't be decrypted.

### Adding a new secret

Adding a secret is three edits plus a rebuild. Steps 2–3 apply only when the
secret must reach a microvm (e.g. the pi VM); host-only secrets stop after
step 1 and declaring the secret.

```bash
# 1. Add the value under a new top-level key in the encrypted file
sops secrets/secrets.yaml            # e.g.  my_api_key: sk-...
```

2. **Declare it** in `modules/nixos/common.nix` under `sops.secrets`:

   ```nix
   secrets = {
     # ...existing...
     my_api_key = {};
   };
   ```

3. **Expose it to a VM** (skip for host-only secrets). The host renders a
   sops template and `piVmSecrets` copies it into `/run/vm-secrets/pi/`,
   which is shared into the guest at `/run/secrets/`. In
   `modules/nixos/agent-host.nix`, add a template alongside the existing
   `pi-*` ones:

   ```nix
   sops.templates."pi-my-key" = {
     content = config.sops.placeholder.my_api_key;
     group = "kvm";
     mode = "0440";
   };
   ```

   and add `pi-my-key:my_api_key` (template name : file name in the VM) to
   the `for pair in ...` list in `system.activationScripts.piVmSecrets` in
   the same file.

   Then consume it in the guest. For an API key that pi should export as an
   env var, add it to `programs.pi.apiKeyFiles` in `microvms/pi.nix`:

   ```nix
   apiKeyFiles.MY_API_KEY = "/run/secrets/my_api_key";
   ```

4. **Apply** on the host (rebuilds and restarts affected VMs):

   ```bash
   sudo nixos-rebuild switch --flake fintos
   ```

Example: the pi VM's `openrouter_api_key` follows exactly this path — declared
in `sops.secrets`, templated as `pi-openrouter-key`, copied to
`/run/vm-secrets/pi/openrouter_api_key`, and exported as `$OPENROUTER_API_KEY`
via `apiKeyFiles`. Verify a VM secret landed:

```bash
ssh fintohaps@192.168.83.8 'zsh -lic "echo -n \$OPENROUTER_API_KEY | head -c 6"'
```

## MicroVMs

[microvm-nix](https://microvm-nix.github.io/microvm.nix/intro.html) provides sandboxed VM environments, primarily for AI coding agents with filesystem access.

VMs share `/home/fintohaps/Developer` via virtiofs (read-write) and secrets via scoped virtiofs mounts. The host decrypts secrets with sops and exposes only per-VM scoped directories.

The VMs run on hosts that import the `agent-host` role
(`modules/nixos/agent-host.nix`).

### Coding agents in pi-vm

pi-vm runs two coding agents with the same global instructions and skills
(both from `agent/`):

- **pi** (`pi`): uses the Anthropic and OpenRouter API keys from sops, and
  Ollama on the host.
- **Claude Code** (`claude`): signs in with your Claude subscription. Do it
  once per VM (the login is kept in the VM's `home.img`):

  ```bash
  ssh-pi-oauth        # on the host: ssh into pi-vm with the login ports forwarded
  claude login        # in pi-vm; follow the prompts
  ```

  `claude` ignores the `ANTHROPIC_API_KEY` that pi exports, so it never
  falls back to API billing. Skills are linked into `~/.claude/skills/` on
  each rebuild; edits to a skill on the host apply immediately.

To change the instructions, edit `agent/instructions/shared.md` (both tools)
or `pi.md` / `claude-code.md`; to add a skill, add it to `agent/skills.nix`.
Then rebuild on the host and restart the VM.

### Diagnostics

```bash
# VM service
journalctl -xeu microvm@<vm-name>.service --no-pager

# Virtiofs
journalctl -xeu microvm-virtiofsd@<vm-name>.service --no-pager

# TAP interfaces
journalctl -xeu microvm-tap-interfaces@<vm-name>.service --no-pager
```

## Development

```bash
# Format all .nix files
nix fmt
```

## Merging PDFs

I always end up needing to merge two PDFs, so here is the command:

```
pdftk [<a>.pdf <b>.pdf ...] cat output <final>.pdf
```
