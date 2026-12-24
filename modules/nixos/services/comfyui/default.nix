{
  config,
  lib,
  pkgs,

  ...
}:
let
  cfg = config.khanelinix.services.comfyui;

  clipSegDirectory = "clipseg/clipseg-rd64-refined-fp16-safetensors";
  clipSegFiles = map (file: "${clipSegDirectory}/${file}") [
    "config.json"
    "merges.txt"
    "model.safetensors"
    "preprocessor_config.json"
    "special_tokens_map.json"
    "tokenizer_config.json"
    "vocab.json"
  ];
  allModelNames = lib.unique (builtins.attrNames cfg.models ++ builtins.attrNames cfg.externalModels);
  hasClipSegBundle = lib.all (name: builtins.elem name allModelNames) clipSegFiles;

  userName = config.khanelinix.user.name;
  homeCfg = lib.khanelinix.hmUserConfig config;

  # Generations belong where the desktop already looks for images. XDG user
  # dirs are Home Manager state, so fall back to the conventional path when
  # that module is absent.
  picturesDir =
    if homeCfg.xdg.userDirs.enable or false then
      homeCfg.xdg.userDirs.pictures
    else
      "${config.users.users.${userName}.home}/Pictures";

  localFirstSettings = (pkgs.formats.json { }).generate "comfyui-local-first-settings.json" {
    "Comfy.RightSidePanel.IsOpen" = false;
    "Comfy.Templates.SelectedRunsOn" = [ "ComfyUI" ];
    "Comfy.Workflow.AutoSave" = "off";
    "Comfy.Workflow.Persist" = true;
  };

  workflowPresets = pkgs.callPackage ./workflows.nix { };

  comfyUiGguf = pkgs.fetchFromGitHub {
    owner = "city96";
    repo = "ComfyUI-GGUF";
    rev = "6ea2651e7df66d7585f6ffee804b20e92fb38b8a";
    hash = "sha256-/ZwecgxTTMo9J1whdEJci8lEkOy/yP+UmjbpOAA3BvU=";
  };

  # Realize Nix-store models before activation. External models live in cfg.modelsDir.
  modelRoot = pkgs.linkFarm "comfyui-models" cfg.models;

  mkModelSection =
    basePath:
    {
      base_path = basePath;
      checkpoints = "checkpoints";
      diffusion_models = "diffusion_models";
      loras = "loras";
      text_encoders = "text_encoders";
      upscale_models = "upscale_models";
      unet = "diffusion_models";
      vae = "vae";
    }
    // lib.optionalAttrs hasClipSegBundle { clipseg = "clipseg"; };

  extraModelPaths = (pkgs.formats.yaml { }).generate "comfyui-extra-model-paths.yaml" (
    lib.optionalAttrs (cfg.models != { }) {
      khanelinix = mkModelSection modelRoot;
    }
    // lib.optionalAttrs (cfg.modelsDir != null) {
      ${if cfg.models == { } then "khanelinix" else "khanelinix_external"} = mkModelSection cfg.modelsDir;
    }
  );

  externalModelsManifest = (pkgs.formats.json { }).generate "comfyui-external-models.json" (
    lib.mapAttrsToList (target: spec: {
      inherit target;
      inherit (spec) url hash;
    }) cfg.externalModels
  );

  syncModelsCommand = pkgs.writeShellApplication {
    name = "comfyui-sync-models";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      models_dir=''${1:-${lib.escapeShellArg (toString cfg.modelsDir)}}
      check_only=false
      if [ "''${1-}" = "--check" ]; then
        check_only=true
        models_dir=''${2:-${lib.escapeShellArg (toString cfg.modelsDir)}}
      fi

      mkdir -p "$models_dir"
      declare -A seen_by_hash=()
      present=0
      downloaded=0
      linked=0
      failed=0

      sri_to_hex() {
        local hash=$1
        printf '%s' "''${hash#sha256-}" | base64 -d | od -An -tx1 | tr -d ' \n'
      }

      while IFS=$'\t' read -r target url hash; do
        dest="$models_dir/$target"
        expected=$(sri_to_hex "$hash")
        if [ -f "$dest" ]; then
          actual=$(sha256sum -- "$dest" | cut -d ' ' -f 1)
          if [ "$actual" = "$expected" ]; then
            seen_by_hash["$hash"]=$dest
            present=$((present + 1))
            continue
          fi
          printf 'Hash mismatch: %s (expected %s, got %s)\n' "$dest" "$expected" "$actual" >&2
        fi

        if [ "$check_only" = true ]; then
          printf 'Missing or invalid: %s\n' "$dest" >&2
          failed=$((failed + 1))
          continue
        fi

        mkdir -p "$(dirname "$dest")"
        if [ -n "''${seen_by_hash[$hash]:-}" ] && ln -f -- "''${seen_by_hash[$hash]}" "$dest" 2>/dev/null; then
          linked=$((linked + 1))
          printf 'Linked %s\n' "$target"
          continue
        fi

        tmp="$dest.part"
        printf 'Downloading %s\n' "$target"
        if ! curl --fail --location --continue-at - --output "$tmp" -- "$url"; then
          printf 'Failed to download %s\n' "$target" >&2
          failed=$((failed + 1))
          continue
        fi
        actual=$(sha256sum -- "$tmp" | cut -d ' ' -f 1)
        if [ "$actual" != "$expected" ]; then
          printf 'Downloaded hash mismatch for %s (expected %s, got %s)\n' "$target" "$expected" "$actual" >&2
          rm -f -- "$tmp"
          failed=$((failed + 1))
          continue
        fi
        chmod 0644 -- "$tmp"
        mv -f -- "$tmp" "$dest"
        seen_by_hash["$hash"]=$dest
        downloaded=$((downloaded + 1))
      done < <(jq -r '.[] | [.target, .url, .hash] | @tsv' ${externalModelsManifest})

      printf 'ComfyUI models: %d present, %d downloaded, %d linked, %d failed\n' \
        "$present" "$downloaded" "$linked" "$failed"
      [ "$failed" -eq 0 ]
    '';
  };
in
{
  options.khanelinix.services.comfyui = {
    enable = lib.mkEnableOption "local ComfyUI image and video generation";

    models = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      example = lib.literalExpression ''
        {
          "diffusion_models/qwen_image_fp8_e4m3fn.safetensors" = pkgs.fetchurl {
            name = "qwen_image_fp8_e4m3fn.safetensors";
            url = "https://huggingface.co/...";
            hash = "sha256-...";
          };
        }
      '';
      description = ''
        Model weights that ComfyUI reads through its extra model paths.

        Each key is a path relative to the model root, such as
        "diffusion_models/qwen_image_fp8_e4m3fn.safetensors". Each value is the
        fetched store path for that file. Weight curation is a host decision, so
        an empty set omits the extra model paths file and its flag.
      '';
    };

    modelsDir = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = "/var/lib/comfyui-models";
      description = ''
        Directory holding externally managed ComfyUI model weights outside
        `/nix/store`.

        When set, ComfyUI and SwarmUI read weights from this directory through
        extra model paths and read-only bind mounts instead of realizing them
        into the Nix store.
      '';
    };

    externalModels = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              description = "Download URL for the model file.";
            };
            hash = lib.mkOption {
              type = lib.types.str;
              description = "Expected SRI sha256 hash of the model file.";
            };
            meta = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              description = "License and provenance metadata for the model file.";
            };
          };
        }
      );
      default = { };
      description = ''
        Declarative manifest of model weights stored in `modelsDir`.

        Used to generate the `comfyui-sync-models` verification and download
        helper and to expose subdirectory layout to SwarmUI without adding
        multi-gigabyte weights to `/nix/store`.
      '';
    };

    cacheNodeOutputs = lib.mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = ''
        Whether ComfyUI keeps node outputs and loaded models between prompts.

        false passes --cache-none, which recomputes every node and re-reads the
        checkpoint from disk on each queued prompt. That keeps peak memory flat
        for long video runs, where the reload is a rounding error against
        sampling time. Image workflows sample in seconds, so the reload
        dominates instead. Enable this when image generation is the common
        workload, at the cost of retaining large intermediate tensors.
      '';
    };

    reserveVramGb = lib.mkOption {
      type = lib.types.nullOr lib.types.numbers.nonnegative;
      default = null;
      example = 2;
      description = ''
        Gigabytes of VRAM that ComfyUI leaves free for other GPU consumers.

        null omits --reserve-vram, which lets ComfyUI claim the whole card.
      '';
    };

    outputDir = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = "${picturesDir}/comfyui";
      defaultText = lib.literalExpression ''"''${xdg.userDirs.pictures}/comfyui"'';
      example = "/srv/comfyui-output";
      description = ''
        Directory that receives generated images and video.

        Defaults under the desktop user's XDG pictures directory, because
        ComfyUI's own gallery cannot show anything generated before the current
        process, which leaves a file manager as the only way to browse past
        work. The path is bind-mounted into the unit, so it still resolves
        under /home, where ProtectHome would otherwise substitute a tmpfs.

        The directory is created setgid so ComfyUI writes group-readable files
        and members of outputGroup can prune them.

        null keeps the output tree inside the state directory, which systemd
        creates 0700 and no desktop session can traverse.
      '';
    };

    outputGroup = lib.mkOption {
      type = lib.types.str;
      default = config.users.users.${userName}.group;
      defaultText = lib.literalExpression "config.users.users.\${khanelinix.user.name}.group";
      example = "media";
      description = ''
        Group that owns outputDir and therefore reads generated media.

        Only consulted when outputDir is set.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optional (
      cfg.modelsDir != null && cfg.externalModels != { }
    ) syncModelsCommand;

    services.comfyui = {
      enable = true;
      # ComfyUI-GGUF also needs sentencepiece, which ComfyUI already depends on.
      extraPackages = ps: [
        ps.gguf
        ps.protobuf
      ];
      extraArgs =
        let
          amdCfg = config.khanelinix.hardware.gpu.amd;
          isGfx1100 = amdCfg.enable && amdCfg.enableRocmSupport && amdCfg.rocmGfxTarget == "gfx1100";
        in
        lib.optionals isGfx1100 [
          # TODO(ROCm): Retest SDPA when gfx1100 Qwen output is fixed.
          # Tracking: https://github.com/Comfy-Org/ComfyUI/issues/14335
          # PyTorch SDPA corrupts Qwen output on gfx1100.
          "--use-split-cross-attention"
          # TODO(ROCm): Retest Triton when Wan output matches eager kernels on gfx1100.
          # Triton produced corrupt Wan output on gfx1100.
          "--disable-triton-backend"
        ]
        ++ [
          # Keep local installs free of paid API nodes and frontend network requests.
          "--disable-api-nodes"
        ]
        ++ lib.optional (!cfg.cacheNodeOutputs) "--cache-none"
        ++ lib.optional (
          cfg.models != { } || cfg.modelsDir != null
        ) "--extra-model-paths-config=${extraModelPaths}"
        ++ lib.optional (cfg.reserveVramGb != null) "--reserve-vram=${toString cfg.reserveVramGb}"
        ++ lib.optional (cfg.outputDir != null) "--output-directory=${cfg.outputDir}";
    };

    systemd = {
      # ProtectSystem=strict makes everything outside the state directory
      # read-only, and ProtectHome=tmpfs hides /home entirely. A bind mount is
      # applied after both, so it reaches through either one. ReadWritePaths
      # would not: under ProtectHome the tmpfs still shadows the target.
      tmpfiles.settings =
        lib.optionalAttrs (cfg.outputDir != null) {
          "10-khanelinix-comfyui-output".${cfg.outputDir}.d = {
            user = "comfyui";
            group = cfg.outputGroup;
            mode = "2775";
          };
        }
        // lib.optionalAttrs (cfg.modelsDir != null) {
          "10-khanelinix-comfyui-models".${cfg.modelsDir}.d = {
            user = userName;
            group = config.users.users.${userName}.group;
            mode = "0755";
          };
        };

      services.comfyui = {
        preStart = lib.mkAfter ''
          install -d -m 0755 \
            /var/lib/comfyui/user/default \
            /var/lib/comfyui/user/default/workflows/khanelinix

          ln -sfnT ${
            lib.fileset.toSource {
              root = ./local_first;
              fileset = lib.fileset.fileFilter (file: !file.hasExt "pyc") ./local_first;
            }
          } /var/lib/comfyui/custom_nodes/khanelinix_local_first
          ln -sfnT ${comfyUiGguf} /var/lib/comfyui/custom_nodes/ComfyUI-GGUF

          presetDir=/var/lib/comfyui/user/default/workflows/khanelinix
          presetState=/var/lib/comfyui/khanelinix-presets

          install -d -m 0755 "$presetState"

          # Seeding tracks the hash of what it last wrote. An untouched preset is
          # refreshed in place, so a corrected workflow reaches the host without
          # renaming the file. An edited one is left alone, because the hash no
          # longer matches. Neither case needs a new filename per revision.
          seedPreset() {
            source=$1
            name=$2
            destination=$presetDir/$name
            marker=$presetState/$name.sha256

            if [[ -e "$destination" ]]; then
              current=$(sha256sum < "$destination" | cut -d ' ' -f 1)

              if [[ -e "$marker" ]]; then
                seeded=$(cat "$marker" 2>/dev/null || true)
              else
                # Adopt presets from before hash tracking only when they still
                # match the declarative source. A different file is a user edit.
                seeded=$(sha256sum < "$source" | cut -d ' ' -f 1)
              fi

              if [[ "$current" != "$seeded" ]]; then
                return
              fi
            fi

            cp "$source" "$destination"
            chmod 0644 "$destination"
            sha256sum < "$destination" | cut -d ' ' -f 1 > "$marker"
          }

          seedPreset \
            ${workflowPresets}/01-qwen-image-2512.json \
            01-qwen-image-2512-q5.json
          seedPreset \
            ${workflowPresets}/02-qwen-image-edit-2511.json \
            02-qwen-image-edit-2511.json
          seedPreset \
            ${workflowPresets}/03-wan2.1-video.json \
            03-wan2.1-1.3b-video.json
          seedPreset \
            ${workflowPresets}/04-sdxl-cyberrealistic-landscape.json \
            04-sdxl-cyberrealistic-landscape.json
          seedPreset \
            ${workflowPresets}/04-sdxl-cyberrealistic-portrait.json \
            04-sdxl-cyberrealistic-portrait.json
          seedPreset \
            ${workflowPresets}/04-sdxl-cyberrealistic-product.json \
            04-sdxl-cyberrealistic-product.json
          seedPreset \
            ${workflowPresets}/05-sd15-realistic-vision.json \
            05-sd15-realistic-vision.json

          settingsFile=/var/lib/comfyui/user/default/comfy.settings.json
          settingsTmp="$settingsFile.tmp"

          if [[ -f "$settingsFile" ]]; then
            ${lib.getExe pkgs.jq} --slurp '.[0] * .[1]' \
              "$settingsFile" ${localFirstSettings} > "$settingsTmp"
          else
            cp ${localFirstSettings} "$settingsTmp"
          fi

          chmod 0644 "$settingsTmp"
          mv "$settingsTmp" "$settingsFile"
        '';

        # Start on demand: an idle API on the desktop GPU invites unattended jobs.
        wantedBy = lib.mkForce [ ];

        serviceConfig = {
          BindPaths = lib.mkIf (cfg.outputDir != null) [ cfg.outputDir ];
          BindReadOnlyPaths = lib.optional (cfg.modelsDir != null) cfg.modelsDir;
          MemoryHigh = "24G";
          MemoryMax = "26G";
          MemorySwapMax = 0;
          Nice = 10;
          OOMPolicy = "stop";
          OOMScoreAdjust = 750;
          Slice = "system-comfyui.slice";
        };
      };

      slices.system-comfyui = {
        description = "ComfyUI resource-control slice";
        sliceConfig = {
          CPUWeight = lib.mkDefault 20;
          IOWeight = lib.mkDefault 20;
          ManagedOOMMemoryPressure = "kill";
          ManagedOOMMemoryPressureLimit = "40%";
          ManagedOOMMemoryPressureDurationSec = "10s";
        };
      };
    };
  };
}
