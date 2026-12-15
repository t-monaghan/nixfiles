{
  description = "Tom Monaghan's flake for system configuration across machines";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    nixpkgs-26-11.url = "github:nixos/nixpkgs/nixos-26.11";
    home-manager-26-11.url = "github:nix-community/home-manager/release-26.11";
    home-manager-26-11.inputs.nixpkgs.follows = "nixpkgs-26-11";
    nixvim-26-11.url = "github:nix-community/nixvim/nixos-26.11";
    nixvim-26-11.inputs.nixpkgs.follows = "nixpkgs-26-11";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.05";
    home-manager-stable.url = "github:nix-community/home-manager/release-26.05";
    home-manager-stable.inputs.nixpkgs.follows = "nixpkgs-stable";
    nixvim-stable.url = "github:nix-community/nixvim/nixos-26.05";
    nixvim-stable.inputs.nixpkgs.follows = "nixpkgs-stable";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    rex.url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
    rex.inputs.nixpkgs.follows = "nixpkgs";
    nixvim.url = "github:nix-community/nixvim";
    nixvim.inputs.nixpkgs.follows = "nixpkgs";
    imds-broker.url = "github:t-monaghan/imds-broker/feat/nix-flake";
    imds-broker.inputs.nixpkgs.follows = "nixpkgs";
    sandy.url = "github:t-monaghan/sandy/feat/nix-flake";
    sandy.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    ...
  }: let
    mkHost = import ./lib/mkHost.nix inputs;
    mkDolomiteHost = import ./lib/mkNixosHost.nix (inputs
      // {
        nixpkgs = inputs.nixpkgs-26-11;
        home-manager = inputs.home-manager-26-11;
        nixvim = inputs.nixvim-26-11;
      });
    mkCratonHost = import ./lib/mkNixosHost.nix (inputs
      // {
        nixpkgs = inputs.nixpkgs-stable;
        home-manager = inputs.home-manager-stable;
        nixvim = inputs.nixvim-stable;
      });
    darwinPkgs = nixpkgs.legacyPackages.aarch64-darwin;
    linuxPkgs = nixpkgs.legacyPackages.x86_64-linux;
  in {
    formatter = {
      aarch64-darwin = darwinPkgs.alejandra;
      x86_64-linux = linuxPkgs.alejandra;
    };

    checks = {
      aarch64-darwin = {
        "tom.monaghan1" = self.homeConfigurations."tom.monaghan1".activationPackage;
        tmonaghan = self.homeConfigurations.tmonaghan.activationPackage;
      };
      x86_64-linux = {
        craton = self.nixosConfigurations.craton.config.system.build.toplevel;
        dolomite = self.nixosConfigurations.dolomite.config.system.build.toplevel;
      };
    };

    homeConfigurations = {
      "tom.monaghan1" = mkHost "tom.monaghan1";
      "tmonaghan" = mkHost "tmonaghan";
    };

    lib.mkDolomite = {extraModules ? []}:
      mkDolomiteHost {
        modules = [./hosts/dolomite/configuration.nix] ++ extraModules;
      };
    lib.mkCraton = {extraModules ? []}:
      mkCratonHost {
        modules = [./hosts/craton/configuration.nix] ++ extraModules;
      };

    nixosConfigurations.dolomite = self.lib.mkDolomite {};
    nixosConfigurations.craton = self.lib.mkCraton {};
  };
}
