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

  # trend (Kraken and EODHD keys). Each Kraken value is two lines: the API
  # key, then the private key. The trade key (Create & Modify Orders, never
  # withdrawals) is for this host only: it is never shared into a VM.
  sops.secrets.trend_kraken_query = {};
  sops.secrets.trend_kraken_trade = {};
  sops.secrets.eodhd_api_key = {};

  home.sessionVariables = {
    TREND_KRAKEN_KEY_FILE = config.sops.secrets.trend_kraken_query.path;
    TREND_KRAKEN_TRADE_KEY_FILE = config.sops.secrets.trend_kraken_trade.path;
    EODHD_API_KEY_FILE = config.sops.secrets.eodhd_api_key.path;
  };

  # Generate EnvironmentFile for radicle-node service
  sops.templates."radicle.env" = {
    content = ''
      RAD_PASSPHRASE=${config.sops.placeholder.${radPassphrase}}
    '';
  };
}
