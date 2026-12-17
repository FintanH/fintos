# trend

trend (`~/Developer/trend`) is a CLI for Clenow's *Stocks on the Move* weekly
momentum rules, traded on Kraken. It has two parts: crypto (two thirds of
the account) and US stocks (one third, the S&P 500, from EODHD data). The
rules themselves are in trend's `docs/RULES.md`, which is their source of
truth. This page covers how fintos installs and runs trend.

trend never places an order by itself. The timer only writes plans. You
place orders with `trend review --submit`, answering y/n for each order.

## What fintos sets up

| What | Where |
| --- | --- |
| The `trend` flake input (the local checkout) | `flake.nix` |
| `trend` installed, key variables set, weekly timer | `home/trend.nix`, using trend's `homeManagerModules.default` |
| The three keys, decrypted for your user | `home/secrets.nix` |
| The query and EODHD keys, as system secrets for the pi VM | `modules/nixos/common.nix`, `modules/nixos/agent-host.nix` |
| The key variables inside the pi VM | `microvms/pi.nix` |

### Keys

All four keys live in `secrets/secrets.yaml`. Each Kraken value has two
lines: the API key, then the private key.

| sops key | Kraken permissions | Variable | Where it's used |
| --- | --- | --- | --- |
| `trend_kraken_query` | Query Funds, Query Ledger Entries | `TREND_KRAKEN_KEY_FILE` | haptop (shell and timer) and the pi VM |
| `trend_kraken_trade` | Create & Modify Orders, Query Open Orders & Trades, Cancel/Close Orders | `TREND_KRAKEN_TRADE_KEY_FILE` | haptop shell only |
| `eodhd_api_key` | n/a | `EODHD_API_KEY_FILE` | haptop (shell and timer) and the pi VM |
| `coingecko_api_key` | n/a (CoinGecko Demo API) | `COINGECKO_API_KEY_FILE` | haptop shell only, for `trend report` |

No key may ever have withdrawal permission.

The trade key is never shared into a VM and never given to the timer. It
is only set in your interactive shell on haptop, so only `trend review`
run by you can use it. Coding agents in the pi VM get the query-only key.

`TREND_SELL_OFF` (from `sellOff` in `home/trend.nix`, currently `RAD`) lists
assets being sold off slowly outside the rules. They're left out of the
account total, and every crypto plan gets a standing sell order for them,
capped at about a week of the market's typical trading (7 × the median
daily dollar volume of the last 30 days), so a big holding goes in weekly
slices. Session variables load at login: after changing them, log out and
back in (a new terminal is not enough).
It's also set in `microvms/pi.nix`.

### The timer

`trend-signals.timer` runs `trend signals --notify --stocks-dir
~/Developer/data/eodhd-stocks` every **Thursday at 06:00 UTC**.

- **Why Thursday:** the rules decide on Wednesday's close. Wednesday's
  crypto candle closes at 00:00 UTC on Thursday, and EODHD publishes the US
  close a few hours after the 21:00 UTC market close. 06:00 leaves time for
  both.
- **If haptop was off or asleep,** the run happens when it's next up
  (`Persistent=true`).
- **If a run fails,** for example because the network isn't up yet after
  waking, it retries every 10 minutes for up to an hour.
- **If Wednesday's US close isn't there yet** (a market holiday, or EODHD is
  late), no stock plan is written and the message says so. Run `trend
  signals` again later.

When the week's buys need more US dollars than the account holds, there's
also a cash plan (`cash-<date>.json`) that sells USDC, USDT and then euros
for what's missing. Euros count in the account at Kraken's EUR/USD rate, less
0.1% for converting them.

Plans go to `~/.local/state/trend/plans` and the day's API responses are
cached in `~/.cache/trend/kraken`.

## Weekly routine

On Thursday the notification says the plans are ready. Then, on haptop:

```bash
trend status                # holdings, each part's share, this week's plans
trend review                # go through the orders; sends nothing
trend review --validate     # Kraken checks the approved orders, never trades them
trend review --submit       # places the approved orders: they trade
```

With `--submit`:

- The cash plan comes first. Its conversions are priced at the bid so
  they fill at once and the buys after them have the dollars.
- Every other order is a post-only limit order at a fresh bid (buys) or ask
  (sells). Each order needs its own `y`.
- Open orders that hold what an order needs, such as last week's, are offered
  for cancelling first. Each cancel also needs a `y`.
- Every order carries a client order id derived from the date, pair, side
  and action. The review journal records what was placed, so running it
  again won't place an order twice.
- Stocks that aren't xStocks are listed for you to place by hand in the
  Kraken app, each with the command that records it once it fills, such as
  `trend holdings buy BRK.B 2`. xStocks need no record: trend reads them
  from the balances.

Other commands:

```bash
trend signals --cash 10000          # dry run for an empty account; no key needed
trend report --year 2026 --out ledger-2026.csv   # the year's Kraken ledger in EUR, for the accountants
trend holdings buy MSFT 3            # record an app order that filled (sell works too)
```

`trend report` writes one line per ledger entry, valued in euros at the ECB
reference rate for that UTC day. It doesn't calculate gains; the accountants
do. Entries with no value in the ledger, such as coins moved in or out, get
a market value from CoinGecko's euro price for that day (the Demo API covers
the past 365 days). The cost of coins deposited from a wallet still comes
from your own records.

Stocks held in the Kraken app are kept in
`~/.local/state/trend/stock-holdings.toml`, which `trend holdings` writes.

## Common tasks

### After changing trend

The input points at the local checkout (`git+file:`), so fintos only sees
committed changes, and only once the lock is updated:

```bash
cd ~/Developer/fintos
nix flake update trend
sudo nixos-rebuild switch --flake fintos#haptop
```

### Check the timer

```bash
systemctl --user list-timers trend-signals   # next run
systemctl --user start trend-signals         # run it now
journalctl --user -u trend-signals -e        # its output
```

### Change the schedule or sell-off list

Set them in `home/trend.nix`:

```nix
services.trend = {
  # ...
  onCalendar = "Thu *-*-* 08:00:00 UTC";
  sellOff = ["RAD"];
};
```

The module's other options are `stockHoldings` (another path for the
stock holdings file) and `notify` (default `true`). The options are defined in
trend's `nix/home-manager.nix`.

### Rotate a key

1. Create the new key on Kraken with the permissions in the table above, and
   no withdrawal permission.
2. Run `sops secrets/secrets.yaml` and replace the two lines.
3. Run `sudo nixos-rebuild switch --flake fintos#haptop`. This also restarts
   the pi VM, which picks up the new query key.
4. Delete the old key on Kraken.
