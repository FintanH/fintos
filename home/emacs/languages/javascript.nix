# JavaScript and TypeScript support
#
# Uses the built-in tree-sitter major modes (js-ts-mode, typescript-ts-mode,
# tsx-ts-mode) with typescript-language-server via lsp-mode.
{pkgs, ...}: {
  programs.emacs.extraPackages = epkgs: [
    (epkgs.treesit-grammars.with-grammars (g: [
      g.tree-sitter-javascript
      g.tree-sitter-typescript
      g.tree-sitter-tsx
      g.tree-sitter-jsdoc
    ]))
  ];

  programs.emacs.init.usePackage = {
    js = {
      enable = true;
      mode = [
        ''("\\.[cm]?jsx?\\'" . js-ts-mode)''
        ''("\\.json\\'" . js-mode)''
      ];
      hook = [
        "(js-ts-mode . subword-mode)"
        ''
          (js-ts-mode . (lambda ()
                          (direnv-update-environment)
                          (lsp-deferred)))
        ''
      ];
      config = ''
        (setq js-indent-level 2)
      '';
    };

    typescript-ts-mode = {
      enable = true;
      mode = [
        ''("\\.[cm]?ts\\'" . typescript-ts-mode)''
        ''("\\.tsx\\'" . tsx-ts-mode)''
      ];
      hook = [
        "(typescript-ts-base-mode . subword-mode)"
        ''
          (typescript-ts-base-mode . (lambda ()
                                       (direnv-update-environment)
                                       (lsp-deferred)))
        ''
      ];
      config = ''
        (setq typescript-ts-mode-indent-offset 2)
      '';
    };

    lsp-javascript = {
      enable = true;
      after = ["lsp-mode"];
      config = ''
        (setq lsp-clients-typescript-tls-path
              "${pkgs.typescript-language-server}/bin/typescript-language-server"
              ;; Prefer the project's node_modules/typescript when present.
              lsp-clients-typescript-prefer-use-project-ts-server t)

        ;; Otherwise use tsserver from Nix; lsp-mode would look for
        ;; `tsserver' on exec-path, fail, and never start the server.
        (lsp-dependency 'typescript
                        '(:system "${pkgs.typescript}/bin/tsserver"))
      '';
    };
  };
}
