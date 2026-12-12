# haptop: Framework 13 (AMD Ryzen AI 300 series) laptop.
#
# Shared configuration comes from modules/nixos/common.nix (added to every
# host by mkHost in flake.nix). This file holds only what is specific to
# this machine, plus the optional roles it uses.
{inputs, ...}: {
  imports = [
    # Framework 13 AMD AI 300 hardware support
    inputs.nixos-hardware.nixosModules.framework-amd-ai-300-series
    # Results of the hardware scan (regenerate on reinstall, see
    # docs/new-machine.md)
    ./hardware-configuration.nix

    # Roles
    ../../modules/nixos/agent-host.nix
    ../../modules/nixos/ledger.nix
  ];

  networking.hostName = "haptop";

  # Enable `fwupdmgr`: `refresh` to retrieve updates and `update` to apply them.
  services.fwupd.enable = true;

  # Wi-Fi interface the microvms are NATed through (check with `ip link`).
  fintos.microvm.externalInterface = "wlp192s0";

  # This machine's Radicle identity (modules/nixos/radicle.nix). The alias
  # and secret name predate per-host naming; kept so the existing identity
  # and its passphrase keep working.
  fintos.radicle = {
    alias = "fintohaps";
    passphraseSecret = "rad_passphrase";
    onionAddress = "67apylyibh2oeonhwjlkloezjpc2yupjzajfb4o63bwhe75uq2c2dvid.onion";
  };

  # Enable automatic login for the user.
  services.displayManager.autoLogin.enable = true;
  services.displayManager.autoLogin.user = "fintohaps";

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.11"; # Did you read the comment?
}
