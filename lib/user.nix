# Centralized user constants for the configuration
#
# Import this file where user-specific values are needed:
#   let user = import ../lib/user.nix; in { ... }
#
# This provides a single source of truth that can be updated
# when migrating to a new machine or adapting for multiple users.
{
  username = "fintohaps";
  fullName = "Fintan Halpenny";
  email = "fintan.halpenny@gmail.com";
  homeDirectory = "/home/fintohaps";

  # SSH public keys
  sshKeys = {
    # Primary signing/authentication key
    primary = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEFsaRqAJ1r6bBFwlcWzJKN7DdjItQDumCNc0wqw6Dvk";
    # One key per machine, named after its hostname. The microvms on a
    # machine accept that machine's key (microvm.nix).
    haptop = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINhqYNMEUOVTtFX++YkEayHRG54k980SpOIAYx60JiK0 fintohaps@haptop";
  };
}
