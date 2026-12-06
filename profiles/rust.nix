{
  pkgs,
  config,
  lib,
  ...
}: let
  rustupExe = lib.getExe pkgs.rustup;

  # Toolchain used when a project has no rust-toolchain.toml.
  defaultToolchain = "stable";

  # Components the editor (lsp-mode -> rust-analyzer) needs on that toolchain.
  components = ["rust-analyzer" "rust-src"];
in {
  home = {
    sessionPath = ["$HOME/.cargo/bin"];
    packages = with pkgs; [rustup];
  };

  home.file.".cargo/config.toml".text = ''
    [target.x86_64-unknown-linux-gnu]
    linker = "${lib.getExe pkgs.clang}"
    rustflags = ["-C", "link-arg=-fuse-ld=${lib.getExe pkgs.mold}"]
  '';

  # rustup keeps toolchains in ~/.rustup, outside the Nix store, so a fresh
  # machine has none and rust-analyzer fails with "no default is configured".
  # Declare the default toolchain and editor components here; rustup still
  # does the download. Runs on every home-manager activation but only acts
  # when something is missing. Never fails activation (e.g. no network at
  # boot): it warns and retries on the next rebuild.
  home.activation.rustupDefaults = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if ! ${rustupExe} default 2>/dev/null | grep -qv '^no default'; then
      noteEcho "rustup: setting default toolchain to ${defaultToolchain}"
      run ${rustupExe} default ${defaultToolchain} \
        || warnEcho "rustup: could not install ${defaultToolchain} (offline?); will retry on next activation"
    fi

    if ${rustupExe} toolchain list 2>/dev/null | grep -q '^${defaultToolchain}'; then
      installed="$(${rustupExe} component list --installed --toolchain ${defaultToolchain} 2>/dev/null || true)"
      missing=""
      for c in ${lib.escapeShellArgs components}; do
        printf '%s\n' "$installed" | grep -q "^$c" || missing="$missing $c"
      done
      if [ -n "$missing" ]; then
        noteEcho "rustup: adding$missing to ${defaultToolchain}"
        run ${rustupExe} component add --toolchain ${defaultToolchain} $missing \
          || warnEcho "rustup: could not add$missing (offline?); will retry on next activation"
      fi
    fi
  '';
}
