# Home-manager module used inside every coding-agent microvm.
# Sets up Zsh, the shell tooling and Claude Code.
{
  config,
  pkgs,
  lib,
  user,
  inputs,
  ...
}: let
  user-constants = import ../lib/user.nix;

  # Claude Code from llm-agents.nix (tracks releases more closely than
  # nixpkgs). Signs in with your Claude subscription (`claude login`), so
  # the wrapper drops ANTHROPIC_API_KEY: pi exports that key into every
  # shell in pi-vm, and Claude Code would otherwise prefer it and bill the
  # API. Edits the package's own single wrapProgram call (upstream avoids
  # double-wrapping); fails loudly if upstream changes that call.
  claude-code = let
    pkg = pkgs.llm-agents.claude-code;
    anchor = "--argv0 claude";
  in
    if lib.hasInfix anchor pkg.postFixup
    then
      pkg.overrideAttrs (old: {
        postFixup =
          builtins.replaceStrings [anchor] ["${anchor} --unset ANTHROPIC_API_KEY"] old.postFixup;
      })
    else throw "microvm/home.nix: llm-agents claude-code no longer wraps with '${anchor}'; update the ANTHROPIC_API_KEY override";
in {
  imports = [
    ../home/emacs
    ../home/git.nix

    ../home/starship.nix
    ../home/zsh.nix
    ../profiles/rust.nix
  ];

  options.microvm = {
    extraZshInit = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Extra lines to add to Zsh initContent for this VM.";
    };
  };

  config = {
    home.username = user;
    home.homeDirectory = "/home/${user}";
    xdg.enable = true;

    # Fixed OAuth callback port for claude login via SSH port forwarding.
    # On the host, use `ssh-pi-oauth` alias to forward this port.
    home.sessionVariables.MCP_OAUTH_CALLBACK_PORT = "51515";

    # Claude Code (`claude`). pi-vm adds instructions and skills in
    # microvms/pi.nix.
    programs.claude-code = {
      enable = true;
      package = claude-code;
    };

    home.packages = with pkgs; [
      delta
      difftastic
      direnv
      fd
      git
      htop
      jjui
      just
      jq
      mergiraf
      ripgrep
      tree
    ];

    # Slim jj identity so commits don't use the empty identity.
    # Editing happens on the host; the VMs run coding agents, so no
    # editor/diff tooling is configured here — just name and email from
    # lib/user.nix.
    programs.jujutsu = {
      enable = true;
      settings.user = {
        name = user-constants.fullName;
        email = user-constants.email;
      };
    };

    home.stateVersion = "25.11";
    programs.home-manager.enable = true;
  };
}
