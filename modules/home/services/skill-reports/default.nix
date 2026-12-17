{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.khanelinix.services.skill-reports;
  tools = lib.getFile "modules/common/ai-tools";
  # Only project managed key names and model labels, never credentials or hook bodies.
  manifest = pkgs.writeText "provider-settings.json" (
    builtins.toJSON (
      lib.mapAttrs
        (
          name: program:
          {
            keys = lib.attrNames program.settings;
            models =
              lib.optional (program.settings ? model) program.settings.model
              ++ lib.optionals (name == "agy") (
                lib.concatMap (
                  alias:
                  let
                    match = builtins.match "agy --model \"([^\"]+)\"" alias;
                  in
                  lib.optionals (match != null) match
                ) (lib.attrValues config.home.shellAliases)
              );
          }
          // lib.optionalAttrs (program.settings ? features) {
            features = lib.attrNames program.settings.features;
            gateway = program.settings ? model_providers.cliproxyapi;
          }
        )
        (
          lib.filterAttrs (_: program: program.enable) {
            codex = config.programs.codex;
            claude = config.programs.claude-code;
            agy = config.programs.antigravity-cli;
          }
        )
    )
  );
  report = pkgs.writeShellApplication {
    name = "skill-report";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.python3
    ];
    text = ''
      umask 077
      root=${lib.escapeShellArg config.xdg.stateHome}/skill-reports
      mkdir -p "$root"
      export TMPDIR=${lib.escapeShellArg config.xdg.cacheHome}
      stamp=$(date -u +%Y%m%dT%H%M%SZ)
      export PATH=${lib.escapeShellArg config.home.profileDirectory}/bin:"$PATH"
      case "$1" in
        health|drift)
          file=$(mktemp "$root/.$1.XXXXXXXX")
          trap 'rm -f "$file"' EXIT
          if [[ "$1" == health ]]; then
            test -f "$HOME/.agentsview/sessions.db" || exit 0
            python3 -B ${tools}/skills/ai-session-audit/scripts/history_audit.py health \
              --skills-root ${tools}/skills > "$file"
          else
            python3 -B ${tools}/eval/drift.py ${manifest} "$root" > "$file"
          fi
          mv "$file" "$root/$1-$stamp.json"
          ;;
        routing)
          failed=0
          for provider in codex claude agy; do
            command -v "$provider" >/dev/null || continue
            python3 -B ${tools}/eval/run.py "$provider" "$root/$stamp/$provider" || failed=1
          done
          exit "$failed"
          ;;
        *) exit 2 ;;
      esac
    '';
  };
  schedules = {
    health = "weekly";
    routing = "monthly";
    drift = "monthly";
  };
in
{
  options.khanelinix.services.skill-reports.enable =
    lib.mkEnableOption "private skill usage, configuration drift and live CLI routing reports";

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    systemd.user = {
      services = lib.mapAttrs' (
        name: _:
        lib.nameValuePair "skill-${name}" {
          Unit.Description = "Report skill ${name}";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe report} ${name}";
            TimeoutStartSec = "90min";
            Environment =
              lib.optional (
                config.home.sessionVariables ? CODEX_HOME
              ) "CODEX_HOME=${config.home.sessionVariables.CODEX_HOME}"
              ++ lib.optional config.programs.claude-code.enable "CLAUDE_CONFIG_DIR=${config.programs.claude-code.configDir}";
          };
        }
      ) schedules;
      timers = lib.mapAttrs' (
        name: interval:
        lib.nameValuePair "skill-${name}" {
          Unit.Description = "Report skill ${name} ${interval}";
          Timer = {
            OnCalendar = interval;
            Persistent = true;
            RandomizedDelaySec = "30m";
          };
          Install.WantedBy = [ "timers.target" ];
        }
      ) schedules;
    };
  };
}
