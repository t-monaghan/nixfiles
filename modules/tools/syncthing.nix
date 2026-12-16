{
  config,
  lib,
  ...
}: {
  services.syncthing = lib.mkIf config.nixfiles.context.role.desktop {
    enable = true;
    overrideDevices = true;
    overrideFolders = true;
    settings = import ./syncthing-settings.nix;
  };
}
