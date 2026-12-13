# if you're on a fresh machine run `nix run nixpkgs#just`
set unstable
set lists

user := `whoami`

homeMan := if which("home-manager") {
  "home-manager"
} else {
  "nix shell nixpkgs#home-manager --command home-manager"
}

# Bump flake inputs for the current host, then apply the configuration.
default host="": (bump host) (switch host)

# Bump flake inputs for the current host. Not for Dolomite.
bump host="":
  #!/usr/bin/env bash
  set -euo pipefail
  host="{{host}}"
  if [ -z "$host" ]; then
    if [ -e /etc/NIXOS ]; then
      host=$(hostname -s)
    else
      host="{{user}}"
    fi
  fi
  if [ "$host" = dolomite ]; then
    echo 'Refusing to bump Dolomite from nixfiles.' >&2
    exit 1
  fi

  case "$host" in
    craton)
      nix flake update nixpkgs-stable home-manager-stable nixvim-stable rex
      ;;
    tom.monaghan1|tmonaghan)
      nix flake update nixpkgs home-manager nixvim rex imds-broker sandy
      ;;
    *)
      echo "Unknown host context: $host" >&2
      exit 1
      ;;
  esac

# Apply NixOS by hostname, or standalone Home Manager by username. Not for Dolomite.
switch host="":
  #!/usr/bin/env bash
  set -euo pipefail
  if [ -t 2 ]; then
    report_status() {
      printf '\033]7501;state=%s:app=switch\033\\' "$1" >&2 || :
    }
    trap 'case $? in
      0) report_status done ;;
      130|143) report_status idle ;;
      *) report_status error ;;
    esac' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    report_status working
  fi
  host="{{host}}"
  local_hostname=$(hostname -s)
  if [ "$local_hostname" = dolomite ] || [ "$host" = dolomite ]; then
    echo 'Refusing to switch Dolomite from nixfiles.' >&2
    exit 1
  fi
  if [ -z "$host" ]; then
    if [ -e /etc/NIXOS ]; then
      host=$local_hostname
    else
      host="{{user}}"
    fi
  fi

  if [ -e /etc/NIXOS ]; then
    run_args=()
    rebuild_args=()
    if [ "$host" = craton ]; then
      run_args+=(--verbose)
      rebuild_args+=(--print-build-logs)
    else
      echo "Switch output: sudo journalctl -fu nixfiles-switch.service"
    fi
    sudo systemd-run --unit=nixfiles-switch.service --service-type=exec --same-dir \
      --wait --collect --setenv=PATH=/run/current-system/sw/bin --setenv=SUDO_UID \
      "${run_args[@]}" /run/current-system/sw/bin/nixos-rebuild switch --flake ".#$host" "${rebuild_args[@]}"
  else
    {{homeMan}} switch -b bak --flake ".#$host"
  fi

# Build craton's NixOS config on dolomite and deploy it over SSH
deploy-craton action="switch" host="craton.tailfe1871.ts.net":
  #!/usr/bin/env bash
  set -euo pipefail
  if [ "$(hostname -s)" != dolomite ]; then
    echo 'Refusing to deploy craton from outside dolomite (needs dolomite-1 signing key).' >&2
    exit 1
  fi
  case "{{action}}" in
    switch|test|boot) ;;
    *)
      echo "Unsupported nixos-rebuild action: {{action}} (expected switch, test, or boot)" >&2
      exit 1
      ;;
  esac
  {{just_executable()}} bump craton
  nixos-rebuild "{{action}}" --flake .#craton --target-host "tom@{{host}}" --use-substitutes --ask-sudo-password

news:
  {{homeMan + " news --flake .#" + user}}

# Evaluate a home-manager configuration key for a given host (tom.monaghan1, tmonaghan, dolomite, or craton)
eval host attr:
  #!/usr/bin/env bash
  set -euo pipefail
  if [ "{{host}}" = "dolomite" ] || [ "{{host}}" = "craton" ]; then
    nix eval --json '.#nixosConfigurations.{{host}}.config.home-manager.users.tom.{{attr}}' | jq .
  else
    nix eval --json '.#homeConfigurations."{{host}}".config.{{attr}}' | jq .
  fi

# Evaluate all hosts and run node unit tests
check:
  nix eval --raw '.#homeConfigurations."tom.monaghan1".activationPackage.drvPath' && echo ""
  nix eval --raw '.#homeConfigurations.tmonaghan.activationPackage.drvPath' && echo ""
  nix eval --raw '.#nixosConfigurations.dolomite.config.system.build.toplevel.drvPath' && echo ""
  nix eval --raw '.#nixosConfigurations.craton.config.system.build.toplevel.drvPath' && echo ""
  node --test 'modules/tools/**/*.test.mjs'

# Show the revision and date of the nixpkgs pin in flake.lock
nixpkgs-pin:
  jq -r '.nodes.nixpkgs.locked | "rev:  \(.rev)\ndate: \(.lastModified | strftime("%Y-%m-%d"))"' flake.lock
