# Web development support (HTML, CSS, Markdown, XML)
#
# JavaScript and TypeScript live in ./javascript.nix.
{pkgs, ...}: {
  programs.emacs.init.usePackage = {
    web-mode = {
      enable = true;
      mode = [''"\\.html\\'"''];
      config = ''
        (setq web-mode-attr-indent-offset 4
              web-mode-code-indent-offset 2
              web-mode-markup-indent-offset 2)
      '';
    };

    markdown-mode = {
      enable = true;
      mode = [
        ''"\\.mdwn\\'"''
        ''"\\.markdown\\'"''
        ''"\\.md\\'"''
      ];
      config = ''
        (custom-set-variables
            '(markdown-command "${pkgs.pandoc}/bin/pandoc"))
      '';
    };

    pandoc-mode = {
      enable = true;
      after = ["markdown-mode"];
      hook = ["markdown-mode"];
      bindLocal = {
        markdown-mode-map = {
          "C-c C-c" = "pandoc-run-pandoc";
        };
      };
    };

    nxml-mode = {
      enable = true;
      mode = [''"\\.xml\\'"''];
      config = ''
        (setq nxml-child-indent 4
              nxml-attribute-indent 4
              nxml-slash-auto-complete-flag t)
        (add-to-list 'rng-schema-locating-files
                     "~/.emacs.d/nxml-schemas/schemas.xml")
      '';
    };
  };
}
