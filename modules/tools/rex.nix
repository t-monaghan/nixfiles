{
  config,
  lib,
  pkgs,
  ...
}: let
  shortcutsPopup = pkgs.writeShellApplication {
    name = "rex-shortcuts-popup";
    runtimeInputs = [pkgs.fzf pkgs.jq]
      ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin config.programs.rex.package;
    text = ''
      export REX_SHORTCUT_ROWS=${./rex/shortcut-rows.jq}
      ${builtins.readFile ./rex/show-shortcuts.sh}
    '';
  };
  sessionSettings = {
    shortcuts_popup = lib.getExe shortcutsPopup;
  };
  trackSessions = pkgs.writeShellScript "rex-track-sessions" ''
    state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/rex"
    ${lib.getExe' pkgs.coreutils "mkdir"} -p "$state_dir"
    unset REX_SESSION REX_BLOCK REX_CLIENT
    exec ${lib.getExe config.programs.rex.package} --autostart=false do ${./rex}/track-sessions.lua --all --fail-fast
  '';
in {
  programs = lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
    rex = {
      enable = config.nixfiles.context.role.desktop;
      config = ./rex/init.lua;
    };
  };

  targets = lib.optionalAttrs (pkgs.stdenv.hostPlatform.isDarwin && config.nixfiles.context.role.desktop) {
    darwin.defaults."com.superlogical.rex" = {
      "Workspace.terminalCursorBlinkIntervalMilliseconds" = 417;
      "Workspace.terminalCursorBlinkUsesCustomInterval" = true;
    };
  };

  xdg.configFile = {
    "rex/init.lua" = lib.mkIf (!pkgs.stdenv.hostPlatform.isDarwin) {
      source = ./rex/init.lua;
    };
    "rex/worktree.lua".source = ./rex/worktree.lua;
    "rex/session-settings.lua" = {
      text = ''
        return rex.json.decode([==[${builtins.toJSON sessionSettings}]==])
      '';
    };
    "rex/history.lua".source = ./rex/history.lua;
  };

  launchd.agents.rex-session-history = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && config.nixfiles.context.role.desktop) {
    enable = true;
    config = {
      ProgramArguments = ["${trackSessions}"];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 10;
      ProcessType = "Background";
    };
  };
}
