{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  cratonPowerCtl = pkgs.writeShellApplication {
    name = "craton-power-ctl";
    runtimeInputs = with pkgs; [config.services.rex.package coreutils gnugrep iproute2 jq systemd];
    text = builtins.readFile ./craton-power-ctl.sh;
  };
in {
  imports = [
    ./hardware-configuration.nix
    inputs.rex.nixosModules.default
  ];

  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      auto-optimise-store = true;
      extra-trusted-public-keys = [
        "dolomite-1:A3f4yIwk7+zLCEOlo4EhFKX2JILYE4yYijQT1DZW7a4="
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
  ];

  boot = {
    loader = {
      timeout = 0;
      systemd-boot = {
        enable = true;
        configurationLimit = 5;
      };
      efi.canTouchEfiVariables = true;
    };
  };

  fileSystems."/srv/backups" = {
    device = "/dev/disk/by-uuid/41f1eab0-7a16-4120-87be-2c91881a417e";
    fsType = "ext4";
    options = ["noatime" "nofail" "x-systemd.device-timeout=10s"];
  };

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 4 * 1024;
    }
  ];

  networking = {
    networkmanager = {
      enable = true;
      connectionConfig."ethernet.wake-on-lan" = "magic";
    };
    interfaces.enp2s0.wakeOnLan = {
      enable = true;
      policy = ["magic"];
    };
    hostName = "craton";
    firewall.interfaces.tailscale0.allowedTCPPorts = [45876 8000];
  };

  users.users.powerctl = {
    isSystemUser = true;
    group = "powerctl";
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      "restrict,command=\"/run/wrappers/bin/sudo -n --preserve-env=SSH_ORIGINAL_COMMAND,XDG_SESSION_ID ${lib.getExe cratonPowerCtl}\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII5JFYtnGSlz6Z/qRuusnT1wEdTFJYkRHx3kzCJWVyQa dolomite-craton-power"
    ];
  };
  users.groups.powerctl = {};

  security.sudo.extraRules = [
    {
      users = ["powerctl"];
      commands = [
        {
          command = lib.getExe cratonPowerCtl;
          options = ["NOPASSWD" "SETENV"];
        }
      ];
    }
  ];

  users.users.tom = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    packages = with pkgs; [
      vim
      tree
      parted
      age
      lsof
      dig
      tcpdump
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGumOqP9Fp+Ozt4aNyj6CMOdxdcs+LbhZACc4DdgD6U2 tomaghan@gmail.com"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILA8fMUiRTSP7vgj5ezBhhAeFJNlTQFgjdZf3WeYlHOf #SSH ID - @tmonaghan"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOXH2Tjp+NORpC+46yyAVzhmQbVQXBRVQaWAhW7RrysD tom@dolomite"
    ];
  };

  programs.fish = {
    enable = true;
    shellAbbrs = {
      j = "just";
      nv = "nvim";
      gco = "git checkout";
      gp = "git push";
      gpf = "git push --force-with-lease";
      gpu = "git pull --autostash --rebase";
      gs = "git status";
      gl = "tv git-log";
      gd = "git difftool";
      gdc = "git difftool --cached";
      ga = "git add";
      gc = "git commit -m";
      gcp = "print-commit-hash";
      ghpr = "gh pr checkout";
      gsc = "git stash clear";
      checks = "gh pr checks --required --watch";
      gsp = "git stash pop";
      gcob = "git checkout -b";
      grs = "git restore --staged";
      grim = "git rebase -i main";
      grm = "git rebase main";
      gap = "git add -p";
      gsl = "git stash list";
      gfm = "git fetch origin main:main";
      gca = "git commit --amend --no-edit";
      grp = "git restore -p";
      gcy = "copy-commit-hash";
      gfy = "copy-changed-file-path";
    };
  };
  environment.shells = [pkgs.fish];
  users.defaultUserShell = "/run/current-system/sw/bin/fish";

  home-manager.users.tom = import ./home.nix;

  environment.systemPackages = with pkgs; [
    ethtool
    git
    just
  ];

  services = {
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    rex = {
      enable = true;
      user = "tom";
      tailscale = {
        enable = true;
        hostname = "craton-rex";
        allowTailnetMembers = true;
        advertiseTags = ["tag:rex-server"];
      };
    };
    tailscale = {
      enable = true;
      openFirewall = true;
    };
    beszel.agent = {
      enable = true;
      smartmon.enable = true;
      environment = {
        KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILZ1ySHE2oyVEh2pqVbw9Hd2jISOsZcIEdXszgHf/ryO";
        LISTEN = "100.64.250.109:45876";
      };
    };
    restic.server = {
      enable = true;
      appendOnly = false;
      htpasswd-file = "/var/lib/restic-auth/htpasswd";
      dataDir = "/srv/backups";
    };
  };

  systemd.services = {
    beszel-agent = {
      requires = ["tailscale-online.target"];
      after = ["tailscale-online.target"];
      # allows beszel to read service logs
      serviceConfig.SupplementaryGroups = ["systemd-journal"];
    };
    restic-rest-server = {
      bindsTo = ["srv-backups.mount"];
      after = ["srv-backups.mount"];
      unitConfig.AssertPathIsMountPoint = "/srv/backups";
    };
    craton-backup-wake = {
      description = "Wake craton for daily Immich backup from dolomite";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.coreutils}/bin/true";
      };
    };
    craton-fallback-suspend = {
      description = "Fallback suspend for craton after daily backup window";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe cratonPowerCtl} fallback-suspend";
      };
    };
  };

  systemd.timers = {
    craton-backup-wake = {
      description = "Daily RTC wake timer for craton";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*-*-* 04:00:00 Australia/Melbourne";
        WakeSystem = true;
        Persistent = false;
      };
    };
    craton-fallback-suspend = {
      description = "Daily fallback suspend timer for craton";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*-*-* 06:00:00 Australia/Melbourne";
        Persistent = false;
      };
    };
  };

  time.timeZone = "Australia/Melbourne";
  i18n.defaultLocale = "en_AU.UTF-8";

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.05"; # Did you read the comment?
}
