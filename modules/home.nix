{
  pkgs,
  config,
  lib,
  ...
}: let
  ctx = config.nixfiles.context;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
in {
  imports = [
    ./shell.nix
    # One file per program under ./tools/
    ./tools/claude-code.nix
    ./tools/ghostty.nix
    ./tools/hud.nix
    ./tools/neovim
    ./tools/omniwm.nix
    ./tools/pi-coding-agent.nix
    ./tools/ssh.nix
    ./tools/syncthing.nix
    ./tools/worktrunk.nix
  ];

  home.stateVersion = "23.11";
  programs.home-manager.enable = true;

  manual.manpages.enable = false;
  programs.man.enable = false;

  nix = lib.mkIf ctx.role.desktop {
    package = pkgs.nix;
    extraOptions = ''
      !include ${config.home.homeDirectory}/.config/secrets/access-tokens.conf
    '';
    gc.automatic = true;
  };

  home.packages = lib.mkIf ctx.role.desktop (
    (with pkgs; [
      wakeonlan
      # GUI apps
      gum
      mos
      betterdisplay
      (callPackage ./tools/notunes-package.nix {})
      obsidian

      # Development tools
      devbox
      just
      pnpm
      nodejs
      jetbrains-mono
      nerd-fonts.jetbrains-mono

      # Linters
      golangci-lint
      golangci-lint-langserver
      shellcheck

      # Python LSP tools (formatters are provided via neovim extraPackages)
      python313
      python313Packages.python-lsp-ruff
      python313Packages.pyls-isort
      python313Packages.black
    ])
    ++ lib.optionals ctx.role.work (with pkgs; [
      sandy
      imds-broker
    ])
  );

  targets = lib.optionalAttrs isDarwin {
    darwin.defaults."com.caldis.Mos" = {
      showPreference = false;
      SUEnableAutomaticChecks = false;
      smoothMouse = true;
      smooth = true;
      reverse = true;
      speed = 2.5;
      step = 35.0;
      stepX = 10.0;
      stepY = 10.0;
      duration = 3.0;
      durationTransition = 0.3;
    };
  };

  services = lib.mkIf ctx.role.desktop {
    home-manager.autoExpire = {
      enable = true;
      store.cleanup = true;
    };
  };

  xdg.configFile = lib.mkMerge [
    (lib.mkIf ctx.role.desktop {
      "raycast-scripts" = {
        source = ./tools/raycast-scripts;
        recursive = true;
      };
    })
    (lib.mkIf (ctx.role.desktop && ctx.role.work) {
      "sandy/config.json".text = builtins.toJSON {
        backend = "docker";
      };
    })
  ];

  programs.antigravity-cli.enable = lib.mkIf ctx.role.desktop true;
}
