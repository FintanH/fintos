# trend: Clenow "Stocks on the Move" momentum on Kraken. Installs trend,
# sets its key variables, and runs `trend signals` every Thursday on a user
# timer; it only writes plans. Orders are placed by hand with
# `trend review --submit`. Keys are declared in home/secrets.nix.
{
  inputs,
  config,
  ...
}: {
  imports = [inputs.trend.homeManagerModules.default];

  services.trend = {
    enable = true;
    krakenKeyFile = config.sops.secrets.trend_kraken_query.path;
    tradeKeyFile = config.sops.secrets.trend_kraken_trade.path;
    eodhdKeyFile = config.sops.secrets.eodhd_api_key.path;
    coingeckoKeyFile = config.sops.secrets.coingecko_api_key.path;
    stocksDir = "${config.home.homeDirectory}/Developer/data/eodhd-stocks";
    # Holdings sold slowly outside the rules.
    sellOff = ["RAD"];
  };
}
