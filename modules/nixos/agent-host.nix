# Role: run the coding-agent microVMs (pi, playground) and the services
# they use. Import from a host (hosts/<name>/default.nix) to enable it; the
# host must also set fintos.microvm.externalInterface.
#
# Provides:
#   - microvm host support, the VM bridge/NAT and the VM definitions
#   - pi's scoped secrets (/run/vm-secrets/pi), rendered by sops
#   - Ollama (reachable from the VMs) and Open WebUI
{
  config,
  inputs,
  ...
}: {
  imports = [
    inputs.microvm.nixosModules.host
    ../../microvm/network.nix
    ../../microvm.nix
  ];

  # Per-VM secret directories
  systemd.tmpfiles.rules = [
    "d /run/vm-secrets 0750 root kvm -"
    "d /run/vm-secrets/pi 0750 root kvm -"
  ];

  # Pi VM secrets, scoped to /run/vm-secrets/pi/ (shared into the VM).
  sops.templates = {
    "pi-env" = {
      content = ''
        ANTHROPIC_API_KEY=${config.sops.placeholder.anthropic_api_key}
        GEMINI_API_KEY=${config.sops.placeholder.gemini_api_key}
        OPENROUTER_API_KEY=${config.sops.placeholder.openrouter_api_key}
      '';
      group = "kvm";
      mode = "0440";
    };
    "pi-anthropic-key" = {
      content = config.sops.placeholder.anthropic_api_key;
      group = "kvm";
      mode = "0440";
    };
    "pi-openrouter-key" = {
      content = config.sops.placeholder.openrouter_api_key;
      group = "kvm";
      mode = "0440";
    };
    "pi-gemini-key" = {
      content = config.sops.placeholder.gemini_api_key;
      group = "kvm";
      mode = "0440";
    };
    # trend: the Kraken key that may only query funds, and the EODHD key.
    # Never the trade key.
    "pi-trend-kraken-query" = {
      content = config.sops.placeholder.trend_kraken_query;
      group = "kvm";
      mode = "0440";
    };
    "pi-eodhd-api-key" = {
      content = config.sops.placeholder.eodhd_api_key;
      group = "kvm";
      mode = "0440";
    };
  };

  # Publish the pi VM's sops-rendered secrets into the virtiofs-shared
  # directory as REAL files. sops renders each template to
  # /run/secrets/rendered/<name> and points the shared path at it via an
  # ABSOLUTE symlink, which dangles inside the guest (whose /run/secrets is
  # the shared dir, not the host's). Copying the resolved bytes makes them
  # readable in the VM. Runs after sops' setupSecrets activation script.
  system.activationScripts.piVmSecrets = {
    deps = ["setupSecrets"];
    text = ''
      install -d -m 0750 -o root -g kvm /run/vm-secrets/pi
      for pair in pi-env:agent.env pi-anthropic-key:anthropic_api_key \
                  pi-gemini-key:gemini_api_key pi-openrouter-key:openrouter_api_key \
                  pi-trend-kraken-query:trend_kraken_query pi-eodhd-api-key:eodhd_api_key; do
        src=/run/secrets/rendered/''${pair%%:*}
        dst=/run/vm-secrets/pi/''${pair##*:}
        # Never `exit` here: activation snippets are concatenated into one
        # script that also runs in the systemd initrd. Exiting skips the
        # final `ln -s ... /run/current-system`, and boot then fails with
        # "Switch root target contains no usable init". A missing secret
        # (e.g. no sops age key yet on a fresh install) must only warn.
        if [ ! -e "$src" ]; then
          echo "piVmSecrets: rendered secret missing, skipping: $src" >&2
          _localstatus=1
          continue
        fi
        rm -f "$dst"
        install -m 0440 -o root -g kvm "$src" "$dst"
      done
    '';
  };

  # Enable Ollama for AI agent models
  services.ollama = {
    enable = true;
    # Listen on all interfaces so microvms can reach the API.
    # Access is scoped via the firewall rule below (microbr only).
    host = "0.0.0.0";
    loadModels = map (m: m.id) (builtins.attrValues (import ../../agent/models.nix));
  };

  # Allow microvms on the bridge to reach the Ollama API.
  networking.firewall.interfaces."microbr".allowedTCPPorts = [11434];

  # Query Ollama on localhost:11434
  services.open-webui.enable = true;
}
