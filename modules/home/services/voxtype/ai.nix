{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;

  voxtypeCfg = config.khanelinix.services.voxtype;
  cfg = voxtypeCfg.ai;

  waybarSignal = 10;

  aiConfig = pkgs.writeText "voxtype-ai.json" (
    builtins.toJSON {
      inherit (cfg)
        endpoint
        model
        defaultMode
        appModes
        ;
      modes = lib.mapAttrs (_: mode: {
        inherit (mode)
          instruction
          examples
          context
          model
          timeout
          ;
      }) cfg.modes;
      history = {
        inherit (cfg.history) enable retentionDays;
      };
    }
  );

  package = pkgs.writeShellApplication {
    name = "voxtype-ai";
    runtimeInputs = [
      pkgs.libnotify
      pkgs.procps
      pkgs.wl-clipboard
    ];
    text = ''
      export VOXTYPE_AI_CONFIG=${aiConfig}
      export VOXTYPE_AI_WAYBAR_SIGNAL=${toString waybarSignal}
      exec ${lib.getExe pkgs.python3} ${./voxtype-ai.py} "$@"
    '';
  };

  modeType = types.submodule {
    options = {
      instruction = mkOption {
        type = types.lines;
        description = "What the model should do with the transcript.";
      };
      examples = mkOption {
        type = types.listOf (
          types.submodule {
            options = {
              input = mkOption { type = types.str; };
              output = mkOption { type = types.str; };
            };
          }
        );
        default = [ ];
        description = "Spoken input and expected output pairs.";
      };
      context = mkOption {
        type = types.bool;
        default = false;
        description = "Send the active window, selection, clipboard and previous dictation.";
      };
      model = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Model for this mode; null uses the shared model.";
      };
      timeout = mkOption {
        type = types.ints.positive;
        # Loading the default model from cold takes 11 to 25 seconds; a warm
        # rewrite takes under one. Dictation starts warming it.
        default = 30;
        description = "Seconds to wait for the model before typing the raw transcript.";
      };
      key = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Key that starts this mode in the mode-select submap.";
      };
    };
  };
in
{
  options.khanelinix.services.voxtype.ai = {
    endpoint = mkOption {
      type = types.str;
      default = "http://localhost:11434/v1";
      description = "OpenAI-compatible API base URL.";
    };
    model = mkOption {
      type = types.str;
      # Mixture of experts with 3B active parameters, fast enough for short
      # rewrites on the khanelinix GPU.
      default = "qwen3-coder:30b";
      description = "Model used by modes that do not set their own.";
    };
    defaultMode = mkOption {
      type = types.str;
      default = "prompt";
      description = "Mode the default dictation bind uses while AI dictation is on.";
    };
    modes = mkOption {
      type = types.attrsOf modeType;
      default = { };
      description = "Named rewrite modes, each exposed as a Voxtype profile.";
    };
    appModes = mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            app = mkOption {
              type = types.str;
              description = "Regular expression matched against the window class or app id.";
            };
            title = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Optional regular expression matched against the window title.";
            };
            mode = mkOption {
              type = types.str;
              description = ''Mode for matching windows; "plain" forces streaming.'';
            };
          };
        }
      );
      default = [ ];
      description = "Per-app modes for the default bind, checked in order before the AI toggle.";
    };
    history = {
      enable = lib.mkEnableOption "history of rewritten dictations" // {
        default = true;
      };
      retentionDays = mkOption {
        type = types.ints.positive;
        default = 90;
        description = "Days to keep history entries.";
      };
    };
    package = mkOption {
      type = types.package;
      readOnly = true;
      default = package;
      description = "The voxtype-ai command.";
    };
    waybarSignal = mkOption {
      type = types.int;
      readOnly = true;
      default = waybarSignal;
      description = "Waybar signal that refreshes the AI dictation indicator.";
    };
  };

  config = lib.mkIf (voxtypeCfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    khanelinix.services.voxtype.ai.modes = {
      prompt = {
        key = lib.mkDefault "j";
        context = lib.mkDefault true;
        instruction = lib.mkDefault ''
          Clean up this dictated message, which the speaker will send to an AI
          coding agent. Keep the speaker's voice and first person, and keep each
          sentence's type: questions stay questions and requests stay requests.
          Keep every point, reason, constraint and detail, and never add
          anything that was not said. Remove only filler words, false starts and
          repetition, and fix grammar, punctuation and capitalization. If the
          dictation is already clear, return it almost unchanged.
        '';
        examples = lib.mkDefault [
          {
            input = "um so i think the build is failing because uh the lock file is stale, can you like update it and uh rerun the tests";
            output = "I think the build is failing because the lock file is stale. Can you update it and rerun the tests?";
          }
        ];
      };
      clean = {
        key = lib.mkDefault "k";
        instruction = lib.mkDefault ''
          Fix punctuation, capitalization and obvious transcription errors in this
          dictation. Remove filler words. Keep the wording otherwise unchanged.
        '';
      };
      message = {
        key = lib.mkDefault "l";
        context = lib.mkDefault true;
        instruction = lib.mkDefault ''
          Rewrite this dictation as a short, friendly chat message in the
          speaker's voice. Fix grammar and remove filler. Do not add greetings or
          sign-offs that were not spoken.
        '';
      };
    };

    home.packages = [ package ];

    services.voxtype.settings.profiles = lib.mapAttrs (name: mode: {
      post_process_command = "${lib.getExe package} rewrite --mode ${name}";
      # Longer than the helper's own timeout, so the helper reports the
      # failure and returns the raw transcript itself.
      post_process_timeout_ms = (mode.timeout + 5) * 1000;
      streaming = false;
    }) cfg.modes;
  };
}
