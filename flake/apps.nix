_: {
  perSystem =
    { pkgs, lib, ... }:
    let
      inputGroups = import ./input-groups.nix;

      mkUpdateApp =
        name:
        { description, inputs }:
        {
          type = "app";
          meta.description = "Update ${description} inputs";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-${name}";
              meta = {
                mainProgram = "update-${name}";
                description = "Update ${description} inputs";
              };
              runtimeInputs = [ pkgs.nix ];
              text = ''
                set -euo pipefail

                echo "🔄 Updating ${description} inputs..."
                nix flake update ${lib.concatStringsSep " " inputs}

                echo "✅ ${description} inputs updated successfully!"
              '';
            }
          );
        };

      groupApps = lib.mapAttrs' (
        name: value: lib.nameValuePair "update-${name}" (mkUpdateApp name value)
      ) inputGroups;

      mkFastBuildApp = name: flakeRef: description: {
        type = "app";
        meta.description = description;
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "fast-build-${name}";
            runtimeInputs = [ pkgs.nix-fast-build ];
            text = ''
              nix-fast-build --flake ${flakeRef} --no-link "$@"
            '';
          }
        );
      };
    in
    {
      apps = groupApps // {
        update-all = {
          type = "app";
          meta.description = "Update all flake inputs";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-all";
              meta = {
                mainProgram = "update-all";
                description = "Update all flake inputs";
              };
              runtimeInputs = [ pkgs.nix ];
              text = ''
                set -euo pipefail

                echo "🔄 Updating main flake lock..."
                nix flake update

                echo "🔄 Updating dev flake lock..."
                nix flake update --flake ./flake/dev

                echo "✅ All flake locks updated successfully!"
              '';
            }
          );
        };

        ai-tools-eval = {
          type = "app";
          meta.description = "Validate, prepare, and score workflow routing evaluations";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "ai-tools-eval";
              runtimeInputs = [ pkgs.python3 ];
              text = ''
                export WORKFLOW_EVAL_DEFAULT_CORPUS=${../modules/common/ai-tools/eval/workflow-routing-baseline.json}
                exec python3 ${../modules/common/ai-tools/skills/ai-tools-architect/scripts/workflow_eval.py} "$@"
              '';
            }
          );
        };

        fast-build-checks =
          mkFastBuildApp "checks" ".#checks"
            "Evaluate and build checks with nix-fast-build";
        fast-build-packages =
          mkFastBuildApp "packages" ".#packages"
            "Evaluate and build packages with nix-fast-build";

        run-tests = {
          type = "app";
          meta.description = "Run focused Linux regression checks";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "run-tests";
              runtimeInputs = [
                pkgs.git
                pkgs.nix
                pkgs.python3
              ];
              text = ''
                exec python3 ${./apps/scripts/run_tests.py} "$@"
              '';
            }
          );
        };

        update-plugins =
          let
            pythonWithRich = pkgs.python3.withPackages (ps: with ps; [ rich ]);
          in
          {
            type = "app";
            meta.description = "Update plugin definitions/locks";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "update-plugins";
                runtimeInputs = [
                  pkgs.git
                  pkgs.nix
                  pythonWithRich
                ];
                text = ''
                  ${pythonWithRich}/bin/python3 ${./apps/scripts/update_plugins.py}
                '';
              }
            );
          };

        update-packages = {
          type = "app";
          meta.description = "Update local flake packages in separate commits";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-packages";
              runtimeInputs = [
                pkgs.git
                pkgs.nix
                pkgs.nix-update
                pkgs.python3
              ];
              text = ''
                ${pkgs.python3}/bin/python3 ${./apps/scripts/update_packages.py} "$@"
              '';
            }
          );
        };

        update-container-digests = {
          type = "app";
          meta.description = "Check or update a khanelilab OCI image digest";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-container-digests";
              runtimeInputs = [
                pkgs.git
                pkgs.python3
                pkgs.skopeo
              ];
              text = ''
                exec python3 ${./apps/scripts/update_container_digests.py} "$@"
              '';
            }
          );
        };

        audit-overrides = {
          type = "app";
          meta.description = "Audit overlay pins and input patches against locked nixpkgs";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "audit-overrides";
              runtimeInputs = [
                pkgs.nix
                pkgs.python3
              ];
              text = ''
                exec python3 ${./apps/scripts/audit_overrides.py} "$@"
              '';
            }
          );
        };

        fleet-status =
          let
            inherit
              ((import ../systems/fleet-defaults.nix { inherit lib; }).khanelinix.programs.terminal.tools.ssh)
              hosts
              magicDnsSuffix
              ;
            inventory = pkgs.writeText "fleet-status-inventory.json" (
              builtins.toJSON {
                inherit magicDnsSuffix;
                hosts = lib.mapAttrs (
                  _: host:
                  builtins.intersectAttrs {
                    hostname = null;
                    system = null;
                    username = null;
                    tailscaleIp = null;
                  } host
                ) hosts;
              }
            );
          in
          {
            type = "app";
            meta.description = "Check fleet SSH and configured Nix cache reachability";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "fleet-status";
                runtimeInputs = [
                  pkgs.curl
                  pkgs.nix
                  pkgs.openssh
                  pkgs.python3
                ];
                text = ''
                  exec python3 ${./apps/scripts/fleet_status.py} --inventory ${inventory} "$@"
                '';
              }
            );
          };

        deploy =
          let
            hosts = import ../systems/fleet-ssh-hosts.nix;

            formatRow =
              name: cfg:
              let
                pad =
                  str: n:
                  let
                    s = toString str;
                    diff = n - (lib.stringLength s);
                  in
                  if diff > 0 then s + lib.concatStrings (lib.genList (_: " ") diff) else "${s} ";
              in
              "${pad name 15}${pad cfg.hostname 22}${pad cfg.username 12}${cfg.system}";

            tableHeader = "NAME           HOSTNAME              USER        SYSTEM";
            tableRows = lib.concatStringsSep "\n" (lib.mapAttrsToList formatRow hosts);
            hostTable = "${tableHeader}\n${tableRows}";

            hostCases = lib.concatStringsSep "\n" (
              lib.mapAttrsToList (name: cfg: ''
                "${name}")
                  target_hostname="${cfg.hostname}"
                  target_user="${cfg.username}"
                  target_system="${cfg.system}"
                  target_ts_ip="${cfg.tailscaleIp or ""}"
                  target_deploy_action="${cfg.deployAction or "switch"}"
                  ;;
              '') hosts
            );
          in
          {
            type = "app";
            meta.description = "Deploy a host configuration remotely";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "deploy";
                meta = {
                  mainProgram = "deploy";
                  description = "Deploy a host configuration remotely";
                };
                runtimeInputs = [
                  pkgs.gawk
                  pkgs.nix
                  pkgs.openssh
                  (pkgs.nixos-rebuild-ng or pkgs.nixos-rebuild)
                ];
                text = ''
                  host_table='${hostTable}'
                  # Shell aliases run from arbitrary directories; nh already
                  # exports the checkout path, so fall back to it.
                  flake="''${NH_FLAKE:-''${FLAKE:-.}}"

                  print_usage() {
                    echo "Usage: deploy <host> [switch|boot|test|build] [extra args...]"
                    echo
                    echo "Available hosts:"
                    echo "$host_table"
                  }

                  if [ $# -eq 0 ]; then
                    print_usage
                    exit 1
                  fi

                  target_name="$1"
                  shift

                  action="switch"
                  if [ $# -gt 0 ]; then
                    case "$1" in
                      switch|boot|test|build)
                        action="$1"
                        shift
                        ;;
                      -*)
                        ;;
                      *)
                        action="$1"
                        shift
                        ;;
                    esac
                  fi

                  case "$target_name" in
                  ${hostCases}
                    *)
                      echo "Error: Unknown host '$target_name'" >&2
                      echo >&2
                      print_usage >&2
                      exit 1
                      ;;
                  esac

                  current_host="$(hostname 2>/dev/null || uname -n)"
                  current_short="''${current_host%%.*}"
                  target_short="''${target_hostname%%.*}"

                  if [ "$target_name" = "$current_host" ] || [ "$target_name" = "$current_short" ] || \
                     [ "$target_hostname" = "$current_host" ] || [ "$target_short" = "$current_short" ]; then
                    echo "Target host '$target_name' matches current machine ('$current_host')." >&2
                    echo "Use 'nixre' for local rebuilds." >&2
                    exit 1
                  fi

                  # Home Manager writes an SSH alias per host (port, user, agent
                  # forwarding) plus a <name>-ts twin on the tailnet. mDNS and
                  # MagicDNS both drop out on this fleet, so probe candidates in
                  # order and finish with the raw tailnet IP, which needs no
                  # name resolution at all. Aliases are matched by name, so the
                  # IP candidate re-applies the alias's port and user itself.
                  target=""
                  if [ "$action" != "build" ]; then
                    reachable() { ssh -o BatchMode=yes -o ConnectTimeout=5 "$@" true 2>/dev/null; }
                    if reachable "$target_name"; then
                      target="$target_name"
                    elif reachable "$target_name-ts"; then
                      echo "$target_hostname unreachable, using tailnet alias $target_name-ts" >&2
                      target="$target_name-ts"
                    else
                      port="$(ssh -G "$target_name" | awk '/^port /{print $2}')"
                      if [ -n "$target_ts_ip" ] && reachable -p "$port" "$target_user@$target_ts_ip"; then
                        echo "$target_name names unreachable, using tailnet ip $target_ts_ip" >&2
                        target="$target_user@$target_ts_ip"
                        export NIX_SSHOPTS="-p $port"
                      else
                        echo "Error: $target_name is unreachable over LAN, MagicDNS, and tailnet ip" >&2
                        exit 1
                      fi
                    fi
                  fi

                  case "$target_system" in
                    nixos)
                      case "$action" in
                        switch|boot|test|build) ;;
                        *)
                          echo "Error: Invalid action '$action' for NixOS host. Expected: switch, boot, test, build" >&2
                          exit 1
                          ;;
                      esac

                      if [ "$action" = "build" ]; then
                        nixos-rebuild build --flake "$flake#$target_name" "$@"
                        exit 0
                      fi

                      # gamescope-session.service is RefuseManualStart; a live
                      # switch stops it and leaves SDDM with no greeter and a
                      # black screen. Default such hosts to boot and say so.
                      if [ "$action" = "switch" ] && [ "''${target_deploy_action}" = "boot" ]; then
                        echo "$target_name runs a gamescope session; deploying with 'boot' (reboot to apply)" >&2
                        action=boot
                      fi

                      nixos-rebuild "$action" \
                        --flake "$flake#$target_name" \
                        --target-host "$target" \
                        --sudo \
                        "$@"
                      ;;

                    darwin)
                      case "$action" in
                        switch|build) ;;
                        boot|test)
                          echo "Error: Action '$action' is not supported on Darwin hosts (supported: switch, build)" >&2
                          exit 1
                          ;;
                        *)
                          echo "Error: Invalid action '$action' for Darwin host. Expected: switch, build" >&2
                          exit 1
                          ;;
                      esac

                      if [ "$action" = "build" ]; then
                        nix build "$flake#darwinConfigurations.''${target_name}.system" "$@"
                        exit 0
                      fi

                      # Mirror darwin-rebuild switch for the copied system: register
                      # the generation first so rollback can find it.
                      out_path="$(nix build "$flake#darwinConfigurations.''${target_name}.system" --no-link --print-out-paths "$@")"
                      nix copy --to "ssh-ng://$target" "$out_path"

                      ssh_opts=()
                      if [ -t 0 ]; then
                        ssh_opts+=("-t")
                      fi
                      # $1 is the copied system path on the remote shell.
                      # shellcheck disable=SC2016
                      remote_switch='
                        NIX_REMOTE=daemon "$1/sw/bin/nix-env" --profile /nix/var/nix/profiles/system --set "$1" &&
                          exec "$1/activate"
                      '
                      # shellcheck disable=SC2029,SC2086
                      ssh "''${ssh_opts[@]}" ''${NIX_SSHOPTS:-} "$target" \
                        "sudo /bin/sh -c '$remote_switch' sh '$out_path'"
                      ;;

                    *)
                      echo "Error: Unknown system '$target_system' for host '$target_name'" >&2
                      exit 1
                      ;;
                  esac
                '';
              }
            );
          };

        wake =
          let
            hosts = import ../systems/fleet-ssh-hosts.nix;
            wakeHosts = lib.filterAttrs (_: cfg: cfg ? wakeMac) hosts;

            formatRow =
              name: cfg:
              let
                pad =
                  str: n:
                  let
                    s = toString str;
                    diff = n - (lib.stringLength s);
                  in
                  if diff > 0 then s + lib.concatStrings (lib.genList (_: " ") diff) else "${s} ";
              in
              "${pad name 15}${cfg.wakeMac}";

            hostTable = lib.concatStringsSep "\n" (
              [ "NAME           MAC" ] ++ lib.mapAttrsToList formatRow wakeHosts
            );

            hostCases = lib.concatStringsSep "\n" (
              lib.mapAttrsToList (name: cfg: ''
                "${name}")
                  target_mac="${cfg.wakeMac}"
                  ;;
              '') wakeHosts
            );
          in
          {
            type = "app";
            meta.description = "Send a Wake-on-LAN/WLAN magic packet to a fleet host";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "wake";
                meta = {
                  mainProgram = "wake";
                  description = "Send a Wake-on-LAN/WLAN magic packet to a fleet host";
                };
                runtimeInputs = [ pkgs.wakeonlan ];
                text = ''
                  host_table='${hostTable}'

                  print_usage() {
                    echo "Usage: wake <host> [wakeonlan args...]"
                    echo
                    echo "Available hosts:"
                    echo "$host_table"
                  }

                  if [ $# -eq 0 ]; then
                    print_usage
                    exit 1
                  fi

                  target_name="$1"
                  shift

                  case "$target_name" in
                  ${hostCases}
                    *)
                      echo "Error: Unknown wake host '$target_name'" >&2
                      echo >&2
                      print_usage >&2
                      exit 1
                      ;;
                  esac

                  exec wakeonlan "$target_mac" "$@"
                '';
              }
            );
          };

        update-screenshots = {
          type = "app";
          meta.description = "Capture clean desktop screenshots and update README.md";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-screenshots";
              runtimeInputs = [
                pkgs.git
                pkgs.libwebp
                pkgs.oxipng
                pkgs.python3
              ]
              ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                pkgs.grim
              ];
              text = ''
                exec ${lib.getExe pkgs.python3} ${./apps/scripts/update_screenshots.py} "$@"
              '';
            }
          );
        };

        update-vicinae-extensions = {
          type = "app";
          meta.description = "Update pinned Vicinae Raycast extensions";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "update-vicinae-extensions";
              runtimeInputs = [
                pkgs.git
                pkgs.nix
                pkgs.python3
              ];
              text = ''
                exec ${pkgs.python3}/bin/python3 ${./apps/scripts/update_vicinae_extensions.py} "$@"
              '';
            }
          );
        };
      };
    };
}
