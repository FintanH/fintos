# Pi-specific NixOS config layered on top of microvm/base.nix.
# Imported in microvm.nix alongside microvms/playground.nix.
#
# base.nix already provides:
#   - a persistent /home/fintohaps (home.img) with ~/Developer shared from
#     the host via virtiofs at the same path
#   - home-manager wired to microvm/home.nix for fintohaps
#   - SSH, networking, writable nix store overlay, sudo
#
# This file adds:
#   - pi-coding-agent via modules/home-manager/programs/pi.nix
#   - Claude Code (installed for every VM by microvm/home.nix) configured
#     with the same instructions and skills as pi (agent/)
#   - curated AgentSkills discovery
#   - virtiofs share of /run/vm-secrets/pi (scoped secrets, avoids sops inside VM)
#   - tmux (needed for pi sub-agent pattern)
#
{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  agentModels = import ../agent/models.nix;
  agentInstructions = import ../agent/instructions;
  agentSkills = import ../agent/skills.nix;
  openrouterModels = import ../agent/openrouter-models.nix;

  # Host bridge IP — the gateway address assigned in microvm/network.nix.
  hostIp = "192.168.83.1";

  # Transform agent/models.nix entries into pi models.json model objects.
  piOllamaModels = map (m:
    {
      id = m.id;
      name = m.name;
      contextWindow = m.context;
      maxTokens = m.output;
      reasoning = m.reasoning or false;
      input = ["text"];
      cost = {
        input = 0;
        output = 0;
        cacheRead = 0;
        cacheWrite = 0;
      };
    }
    // lib.optionalAttrs (m ? compat) {inherit (m) compat;}) (builtins.attrValues agentModels);

  # Transform agent/openrouter-models.nix entries into pi models.json objects.
  piOpenrouterModels = map (m:
    {
      id = m.id;
      name = m.name;
      contextWindow = m.context;
      maxTokens = m.output;
      reasoning = m.reasoning or false;
      input = m.input or ["text"];
      inherit (m) cost;
    }
    // lib.optionalAttrs (m ? compat) {inherit (m) compat;}) (builtins.attrValues openrouterModels);
in {
  # radicle-node-overlay inside the guest (pkgs.llm-agents comes from
  # microvm/base.nix). The host's overlays are not inherited by the guest's
  # separate NixOS evaluation.
  nixpkgs.overlays = [
    (import ../overlays/radicle-node.nix)
  ];

  # Secrets: share pi-scoped secrets via virtiofs.
  #
  # Running sops inside the VM causes an initrd ordering race: sops activates
  # before the virtiofs home share mounts, so the age key is never found.
  # The host decrypts secrets via sops templates to /run/vm-secrets/pi/.
  # We share only that scoped directory, not /run/secrets/ (which contains
  # host-only secrets like the Radicle passphrase).
  sops.secrets = lib.mkForce {};
  sops.age.keyFile = lib.mkForce null;

  # trend finds its keys in the shared secrets (modules/nixos/agent-host.nix).
  environment.sessionVariables = {
    TREND_KRAKEN_KEY_FILE = "/run/secrets/trend_kraken_query";
    EODHD_API_KEY_FILE = "/run/secrets/eodhd_api_key";
    TREND_SELL_OFF = "RAD";
  };

  microvm.shares = lib.mkAfter [
    {
      proto = "virtiofs";
      tag = "secrets";
      source = "/run/vm-secrets/pi";
      mountPoint = "/run/secrets";
    }
    # Host's Radicle repository data — only storage and cobs are shared,
    # never the host's keys or config.  Mounted read-only so the VM can
    # inspect repos via `rad` CLI without any write access.
    {
      proto = "virtiofs";
      tag = "rad-storage";
      source = "/home/fintohaps/.radicle/storage";
      mountPoint = "/var/lib/radicle/storage";
    }
    {
      proto = "virtiofs";
      tag = "rad-cobs";
      source = "/home/fintohaps/.radicle/cobs";
      mountPoint = "/var/lib/radicle/cobs";
    }
  ];

  # Enforce read-only at the mount level.
  fileSystems."/var/lib/radicle/storage".options = lib.mkAfter ["ro"];
  fileSystems."/var/lib/radicle/cobs".options = lib.mkAfter ["ro"];

  # Extra system packages
  environment.systemPackages = with pkgs; [
    tmux # pi's recommended mechanism for background/sub-agent processes

    # required for pi package installation
    nodejs_24
    git

    # RustDex CLI binary (code indexer for pi-rustdex extension)
    rustdex

    # GitNexus CLI (knowledge graph builder for pi-gitnexus extension)
    gitnexus

    # Radicle CLI (version-matched with host via overlay)
    radicle-node-overlay
  ];

  # Inject the pi home-manager module.
  # home-manager.sharedModules makes our modules available to all users.
  # home-manager.users.fintohaps is merged with the block in base.nix.
  home-manager.sharedModules = [
    ../modules/home-manager/programs/pi.nix
    # programs.radicle comes from upstream home-manager
  ];

  home-manager.users.fintohaps = {
    config,
    lib,
    pkgs,
    ...
  }: {
    # Pi - coding agent with curated AgentSkills discovery
    programs.pi = {
      enable = true;
      package = pkgs.llm-agents.pi;
      provider = "anthropic";
      defaultModel = "openrouter/anthropic/claude-opus-5";

      # Secrets arrive via the virtiofs share above (/run/vm-secrets/pi -> /run/secrets)
      apiKeyFile = "/run/secrets/anthropic_api_key";

      # OpenRouter key arrives via the same virtiofs secrets share.
      apiKeyFiles = {
        OPENROUTER_API_KEY = "/run/secrets/openrouter_api_key";
      };

      # Stable skills: Nix store paths, rebuilt on nixos-rebuild.
      stableSkillDirs = [
        # ../agent/skills/my-stable-skill
      ];

      # Dev skills, shared with Claude Code: see agent/skills.nix.
      inherit (agentSkills) devSkillsMount devSkillNames;

      # Pi packages as Nix derivations (peer-deps-only, fully declarative)
      packages = with pkgs.piPackages; [
        plan-mode # Structured planning (/plan)
        superpowers-plus # TDD enforcement (RED→GREEN→REFACTOR)
        gitnexus # Git integration
        rustdex # Rust documentation lookup
      ];

      # Pi-managed sources (packages with runtime deps or complex git repos)
      packageSources = [
        "npm:@zenobius/pi-worktrees" # Git worktree management
        "git:https://github.com/kotarac/pi-fetch" # URL fetching
        "git:github.com/jayshah5696/pi-agent-extensions" # Interactive code review
      ];

      # Ollama provider — models served by the host, reached via the bridge.
      customProviders = {
        providers.ollama = {
          baseUrl = "http://${hostIp}:11434/v1";
          api = "openai-completions";
          apiKey = "ollama";
          compat = {
            supportsDeveloperRole = false;
            supportsReasoningEffort = false;
          };
          models = piOllamaModels;
        };
        # OpenRouter — single gateway to OpenAI, Anthropic, and open-weight
        # models. Read the key directly from the secrets file at request time
        # (shell-independent; file published by system.activationScripts.piVmSecrets
        # on the host). apiKeyFiles below also exports it for zsh sessions.
        providers.openrouter = {
          baseUrl = "https://openrouter.ai/api/v1";
          api = "openai-completions";
          apiKey = "!cat /run/secrets/openrouter_api_key";
          authHeader = true;
          models = piOpenrouterModels;
        };
      };

      extraSettings = {
        thinking = "medium";
        # Ctrl+P / /model cycling. pi ships a built-in `openrouter` provider
        # with the full catalog, so we curate: only our tiered set is enabled.
        # enabledModels globs do NOT cross "/", so "openrouter/*" would match
        # only single-segment ids (auto/free/fusion) — we list full ids instead,
        # derived from the catalog so there is one source of truth.
        enabledModels =
          ["claude-*" "ollama/*"]
          ++ map (m: "openrouter/${m.id}") (builtins.attrValues openrouterModels);
      };

      agentsMd = agentInstructions.pi;

      # Subagent definitions — each becomes ~/.pi/agent/agents/<name>.md
      agents = {
        scout = {
          description = "Fast codebase recon — finds relevant code and returns structured context for handoff";
          model = "claude-haiku-4-5";
          tools = ["read" "grep" "find" "ls" "bash"];
          systemPrompt = builtins.readFile ./pi/agents/scout.md;
        };
        implementer = {
          description = "Implements code tasks autonomously with full tool access, following TDD and project conventions";
          systemPrompt = builtins.readFile ./pi/agents/implementer.md;
        };
        reviewer = {
          description = "Code review specialist — analyzes quality, correctness, security, and style";
          tools = ["read" "grep" "find" "ls" "bash" "rustdex"];
          systemPrompt = builtins.readFile ./pi/agents/reviewer.md;
        };
        nixos-specialist = {
          description = "NixOS and Nix configuration specialist — overlays, home-manager, microvm setup";
          systemPrompt = builtins.readFile ./pi/agents/nixos-specialist.md;
        };
      };
    };

    # Claude Code: the same global instructions and skills as pi. The
    # package and its sign-in behaviour come from microvm/home.nix.
    programs.claude-code.context = agentInstructions.claude-code;

    # Link the dev skills into ~/.claude/skills/. Claude Code expects one
    # directory per skill there, so collections (directories of skills,
    # e.g. obra/superpowers/skills) are expanded into their skills. Links
    # stay live: they point into the ~/Developer share, so skill edits on
    # the host apply without a rebuild; adding or removing a skill in a
    # collection needs a rebuild (or a VM restart) to update the links.
    # Only links pointing into devSkillsMount are managed; anything else in
    # ~/.claude/skills/ is left alone.
    home.activation.claudeCodeSkills = lib.hm.dag.entryAfter ["writeBoundary"] ''
      skills="$HOME/.claude/skills"
      mount=${lib.escapeShellArg agentSkills.devSkillsMount}
      run mkdir -p "$skills"

      # Drop links made by earlier activations.
      for l in "$skills"/*; do
        if [ -L "$l" ]; then
          case "$(readlink "$l")" in
            "$mount"/*) run rm "$l" ;;
          esac
        fi
      done

      link_skill() {
        local name="''${1##*/}"
        if [ -e "$skills/$name" ] || [ -L "$skills/$name" ]; then
          warnEcho "claude-code skills: '$name' already exists, not linking $1"
        else
          run ln -s "$1" "$skills/$name"
        fi
      }

      if [ ! -d "$mount" ]; then
        warnEcho "claude-code skills: $mount not found (is ~/Developer shared?); skipping"
      else
        for entry in ${lib.escapeShellArgs agentSkills.devSkillNames}; do
          dir="$mount/$entry"
          if [ -f "$dir/SKILL.md" ]; then
            link_skill "$dir"
          elif [ -d "$dir" ]; then
            # Shallowest first, so a skill is seen before any SKILL.md
            # nested inside it (e.g. in its examples), which is skipped.
            linked=()
            while IFS= read -r md; do
              skill="''${md%/SKILL.md}"
              for l in ''${linked[@]+"''${linked[@]}"}; do
                case "$skill" in "$l"/*) continue 2 ;; esac
              done
              link_skill "$skill"
              linked+=("$skill")
            done < <(${pkgs.findutils}/bin/find -L "$dir" -mindepth 2 -maxdepth 6 -name SKILL.md \
                       | ${pkgs.gawk}/bin/awk -F/ '{ print NF "\t" $0 }' \
                       | LC_ALL=C ${pkgs.coreutils}/bin/sort -n -k1,1 -k2 \
                       | ${pkgs.coreutils}/bin/cut -f2-)
            [ ''${#linked[@]} -gt 0 ] || warnEcho "claude-code skills: no skills found under $dir"
          else
            warnEcho "claude-code skills: $dir not found"
          fi
        done
      fi
    '';

    # Radicle — read-only CLI access to host's repository data.
    #
    # The VM has its own identity (keys) and config.  Storage and cobs are
    # mounted directly via virtiofs (read-only) — the host's keys never
    # enter the VM.  No radicle-node service runs here.

    # Declarative symlinks: virtiofs mounts → RAD_HOME so `rad` finds them.
    # Read-only is enforced at the mount level (fileSystems options above).
    home.file.".radicle/storage".source = config.lib.file.mkOutOfStoreSymlink "/var/lib/radicle/storage";
    home.file.".radicle/cobs".source = config.lib.file.mkOutOfStoreSymlink "/var/lib/radicle/cobs";

    # Generate Ed25519 keypair for the VM's Radicle identity (one-time)
    home.activation.setupRadicle = lib.hm.dag.entryAfter ["writeBoundary"] ''
      mkdir -p "$HOME/.radicle/node"
      if [ ! -f "$HOME/.radicle/keys/radicle" ]; then
        mkdir -p "$HOME/.radicle/keys"
        ${pkgs.openssh}/bin/ssh-keygen -t ed25519 -f "$HOME/.radicle/keys/radicle" -N "" -C "radicle"
      fi
    '';

    programs.radicle = {
      enable = true;
      cli.package = pkgs.radicle-node-overlay;
      uri.rad.browser.enable = false;
      uri.web-rad.enable = false;
      settings = {
        preferredSeeds = [];
        node = {
          alias = "pi-vm";
          # No listen addresses — we never run the node
          listen = [];
        };
      };
    };

    programs.tmux = {
      enable = true;
      terminal = "screen-256color";
      historyLimit = 50000;
      extraConfig = ''
        set -g mouse on
        unbind C-b
        set -g prefix C-a
        bind C-a send-prefix
      '';
    };
  };
}
