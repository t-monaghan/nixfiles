{
  lib,
  pkgs,
  ...
}: let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  clip = pkgs.writeShellApplication {
    name = "clip";
    runtimeInputs = lib.optionals (!isDarwin) [pkgs.coreutils];
    text =
      if isDarwin
      then ''
        exec /usr/bin/pbcopy
      ''
      else ''
        if ! [ -t 1 ] && (true >/dev/tty) 2>/dev/null; then
          exec >/dev/tty
        fi

        if [ -n "''${TMUX:-}" ]; then
          printf '\033Ptmux;\033\033]52;c;'
          base64 | tr -d '\r\n'
          printf '\007\033\134'
        else
          printf '\033]52;c;'
          base64 | tr -d '\r\n'
          printf '\007'
        fi
      '';
  };

in {
  home.packages = [clip];
}
