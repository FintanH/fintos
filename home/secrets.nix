{
  inputs,
  config,
  osConfig,
  ...
}: let
  # This machine's Radicle key passphrase (modules/nixos/radicle.nix).
  radPassphrase = osConfig.fintos.radicle.passphraseSecret;
in {
  imports = [inputs.sops-nix.homeManagerModules.sops];

  # Point to the age key you generated (see setup steps below)
  sops.age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
  sops.defaultSopsFile = ../secrets/secrets.yaml;

  sops.secrets.anthropic_api_key = {};
  sops.secrets.gemini_api_key = {};
  sops.secrets.${radPassphrase} = {};

  # Generate EnvironmentFile for radicle-node service
  sops.templates."radicle.env" = {
    content = ''
      RAD_PASSPHRASE=${config.sops.placeholder.${radPassphrase}}
    '';
  };
}
