{
  config,
  pkgs,
  lib,
  ...
}: let
  # Generate worktrunk's fish completions and core shell function at build time,
  # renaming the upstream `wt` function to `__wt_core` so our PR-naming wrapper
  # (./worktrunk-wt-wrapper.fish) can delegate to it.
  worktrunkFishIntegration = pkgs.runCommand "worktrunk-fish-integration" {} ''
    export HOME="$TMPDIR"
    export XDG_CONFIG_HOME="$TMPDIR/.config"
    mkdir -p "$out/functions" "$out/completions"
    ${pkgs.worktrunk}/bin/wt config shell install fish --yes
    cp "$XDG_CONFIG_HOME/fish/completions/wt.fish" "$out/completions/wt.fish"
    ${pkgs.worktrunk}/bin/wt config shell init fish \
      | ${pkgs.gnused}/bin/sed 's/^function wt$/function __wt_core/;s/^function wt /function __wt_core /' \
      > "$out/functions/__wt_core.fish"
  '';
in
  lib.mkIf config.nixfiles.context.role.desktop {
    # Worktrunk (`wt`) — git worktree manager for parallel agent workflows.
    # https://worktrunk.dev
    #
    # The user config is managed declaratively via ./worktrunk-config.toml, which
    # is symlinked (read-only) to ~/.config/worktrunk/config.toml — edit that file
    # to change settings. Project config (.config/wt.toml) stays per-repo.

    home.packages = [pkgs.worktrunk];

    xdg.configFile = {
      # See ./worktrunk-config.toml for the scaffold and inline documentation.
      "worktrunk/config.toml".source = ./worktrunk-config.toml;
      "fish/completions/wt.fish".source = "${worktrunkFishIntegration}/completions/wt.fish";
      "fish/functions/__wt_core.fish".source = "${worktrunkFishIntegration}/functions/__wt_core.fish";
      "fish/functions/wt.fish".source = ./worktrunk-wt-wrapper.fish;
    };
  }
