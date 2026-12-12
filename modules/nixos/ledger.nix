# Role: Ledger hardware wallet support (udev rules + Ledger Live).
# Import from a host (hosts/<name>/default.nix) to enable it.
{pkgs, ...}: {
  hardware.ledger.enable = true;
  environment.systemPackages = [pkgs.ledger-live-desktop];
}
