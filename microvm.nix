# Declares all coding-agent microvms (imported by the agent-host role,
# modules/nixos/agent-host.nix). Each VM keeps its own /var, nix store
# overlay and home on disk images in /var/lib/microvms/<name>/; ~/Developer
# and the SSH host keys come from the host.
{
  config,
  lib,
  pkgs,
  inputs,
  nurNoPkgs,
  ...
}: let
  inherit
    (inputs)
    nixpkgs-unstable
    microvm
    home-manager
    ;

  microvmBase = import ./microvm/base.nix;
  user-constants = import ./lib/user.nix;

  # The VMs accept the SSH key of the machine they run on: the entry in
  # lib/user.nix `sshKeys` named after this host.
  hostSshKey =
    user-constants.sshKeys.${config.networking.hostName}
    or (throw "microvm.nix: add an SSH public key for host '${config.networking.hostName}' to sshKeys in lib/user.nix");
  user = user-constants.username;
  home = "/home/${user}";
  group = config.users.users.${user}.group;

  # Host-side directory for each VM's persistent, host-provided state
  # (currently only its SSH host keys). Shared into the guest via virtiofs.
  workspaceFor = vmName: "${home}/microvm/${vmName}";
  vmNames = lib.attrNames config.microvm.vms;
in {
  microvm.vms.playground = {
    autostart = false;
    config = {
      imports = [
        microvm.nixosModules.microvm
        (microvmBase {
          vmName = "playground";
          hostName = "playground";
          ipAddress = "192.168.83.7";
          tapId = "microvm5";
          mac = "02:00:00:00:00:06";
          workspace = workspaceFor "playground";
          sshKey = hostSshKey;
          inherit user nixpkgs-unstable home-manager nurNoPkgs inputs;
        })
        ./microvms/playground.nix
      ];
    };
  };

  microvm.vms.pi = {
    autostart = true;
    config = {
      imports = [
        microvm.nixosModules.microvm
        {_module.args.inputs = inputs;}
        (microvmBase {
          vmName = "pi";
          hostName = "pi-vm";
          ipAddress = "192.168.83.8";
          tapId = "microvm6";
          mac = "02:00:00:00:00:07";
          workspace = workspaceFor "pi";
          sshKey = hostSshKey;
          inherit user nixpkgs-unstable home-manager nurNoPkgs inputs;
        })
        ./microvms/pi.nix
      ];
    };
  };

  # ── Add more VMs below ────────────────────────────────────────
  # microvm.vms.myprojectvm = { ... };
  # Use `workspace = workspaceFor "myprojectvm";` so it gets host keys below.

  # ── Host-side state the VMs need ──────────────────────────────
  # virtiofsd refuses to start if a share's source directory is missing,
  # and then the whole VM fails ("Dependency failed for MicroVM"). These
  # make a fresh install work without manual mkdir/ssh-keygen steps.

  # Directories shared into the VMs from the host home. Every level is
  # listed explicitly and owned by the user: tmpfiles would otherwise create
  # missing parents as root, and you then can't write to them.
  systemd.tmpfiles.rules = [
    "d ${home}/Developer 0755 ${user} ${group} -"
    # pi mounts Radicle storage/cobs read-only (see microvms/pi.nix).
    # `rad auth` still has to be run once to create the identity.
    "d ${home}/.radicle - ${user} ${group} -"
    "d ${home}/.radicle/storage - ${user} ${group} -"
    "d ${home}/.radicle/cobs - ${user} ${group} -"
  ];

  # Generate each VM's SSH host key if it doesn't exist yet. Existing keys
  # (e.g. restored from backup) are never touched. The keys stay owned by
  # the user so they are easy to back up (scripts/backup-state.sh).
  # NOTE: a newly generated key changes the VM's sops age recipient; see
  # docs/new-machine.md.
  systemd.services =
    {
      microvm-ssh-host-keys = {
        description = "Create SSH host keys for microvms";
        wantedBy = ["multi-user.target"];
        path = [pkgs.openssh pkgs.coreutils];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          install -d -m 0755 -o ${user} -g ${group} ${home}/microvm
          for vm in ${lib.escapeShellArgs vmNames}; do
            dir=${home}/microvm/$vm
            install -d -m 0755 -o ${user} -g ${group} "$dir"
            install -d -m 0700 -o ${user} -g ${group} "$dir/ssh-host-keys"
            key="$dir/ssh-host-keys/ssh_host_ed25519_key"
            if [ ! -e "$key" ]; then
              echo "Generating SSH host key for microvm $vm"
              ssh-keygen -q -t ed25519 -N "" -C "$vm" -f "$key"
              chown ${user}:${group} "$key" "$key.pub"
            fi
          done
        '';
      };
    }
    # Make each VM's virtiofsd wait for the keys. Drop-ins, so the
    # microvm.nix template units are extended rather than replaced.
    // lib.genAttrs (map (vm: "microvm-virtiofsd@${vm}") vmNames) (_: {
      overrideStrategy = "asDropin";
      requires = ["microvm-ssh-host-keys.service"];
      after = ["microvm-ssh-host-keys.service"];
    });
}
