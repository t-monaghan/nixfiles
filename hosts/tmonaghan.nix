{
  pkgs,
  username,
  ...
}: {
  imports = [../modules/home.nix];

  home = {
    inherit username;
    homeDirectory = "/Users/${username}";
    packages = [pkgs.terraform];
  };

  nixfiles.context = {
    host = "tmonaghan";
    role = {
      desktop = true;
    };
  };
}
