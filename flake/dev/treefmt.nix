{
  inputs,
  lib,
  ...
}:
{
  imports = lib.optional (inputs.treefmt-nix ? flakeModule) inputs.treefmt-nix.flakeModule;

  perSystem =
    { pkgs, ... }:
    let
      # Single source of truth: `statix check` auto-discovers ./statix.toml, but
      # treefmt-nix always passes its own generated --config, so mirror the
      # checked-in ruleset here instead of maintaining two lists.
      statixConfig = lib.importTOML ../../statix.toml;
    in
    {
      treefmt = lib.mkIf (inputs.treefmt-nix ? flakeModule) {
        flakeCheck = true;
        flakeFormatter = true;

        projectRootFile = "flake.nix";

        programs = {
          actionlint.enable = true;
          biome = {
            enable = true;
            excludes = [
              "*.html"
              "*.scss"
            ];
            settings.formatter.formatWithErrors = true;
          };
          clang-format.enable = true;
          deadnix = {
            enable = true;
            no-lambda-arg = true;
          };
          deno = {
            enable = true;
            # Using biome for these
            excludes = [
              "*.html"
              "*.scss"
              "*.ts"
              "*.js"
              "*.json"
              "*.jsonc"
              "*.yaml"
              "*.yml"
            ];
          };
          fantomas.enable = true;
          fish_indent.enable = true;
          gofmt.enable = true;
          nixf-diagnose = {
            enable = true;
            priority = -1;
            package = pkgs.nixf-diagnose;
          };
          nixfmt = {
            enable = true;
            package = pkgs.nixfmt;
          };
          prettier = {
            enable = true;
            includes = [
              "*.html"
              "*.scss"
            ];
          };
          ruff-check = {
            enable = true;
            extendSelect = [ "I" ];
          };
          ruff-format.enable = true;
          rustfmt.enable = true;
          shfmt = {
            enable = true;
            indent_size = 4;
          };
          statix = {
            enable = true;
            priority = -2;
            package = pkgs.statix;
            disabled-lints = statixConfig.disabled;
            excludes = statixConfig.ignore;
          };
          stylua.enable = true;
          taplo.enable = true;
          yamlfmt.enable = true;
        };

        settings =
          let
            fileLib = inputs.self.lib.file;
            repoRoot = ../..;

            licenseMarkers = [
              "LICENSE"
              "LICENSE.md"
              "LICENSE.txt"
            ];
            # These templates are maintained here; their licenses preserve upstream attribution.
            maintainedTemplates = [
              "templates/angular"
              "templates/go"
              "templates/node"
              "templates/rust"
            ];
            rootPrefix = "${toString repoRoot}/";

            findLicensedDirectories =
              dir:
              let
                subdirectories = map (name: dir + "/${name}") (fileLib.listDirectories dir);
                nestedDirectories = lib.concatMap findLicensedDirectories subdirectories;
                relativeDirectory = lib.removePrefix rootPrefix (toString dir);
              in
              lib.optional (
                !(lib.elem relativeDirectory maintainedTemplates)
                && builtins.any (marker: builtins.pathExists (dir + "/${marker}")) licenseMarkers
              ) "${relativeDirectory}/**"
              ++ nestedDirectories;

            licensedDirectoryExcludes = findLicensedDirectories repoRoot;
          in
          {
            global.excludes = [
              "*.editorconfig"
              "*.envrc"
              "*.gitconfig"
              "*.git-blame-ignore-revs"
              "*.gitignore"
              "*.gitattributes"
              "*CODEOWNERS"
              "*LICENSE"
              "*flake.lock"
              "*.conf"
              "*.gif"
              "*.ico"
              "*.ini"
              "*.micro"
              "*.png"
              "*.svg"
              "*.tmux"
              "*/config"
              # Excludes for formatter inputs that break template/style assumptions
              "*.ac"
              "*.css" # Exclude CSS files from formatting since we use Nix template variables
              "*.csproj"
              "*.fsproj"
              "*.in"
              "*.kdl"
              "*.kvconfig"
              "*.rasi"
              "*.sln"
              "*.xml"
              "*.zsh"
              "*Makefile"
              "*makefile"

              # Unique files
              "homes/x86_64-linux/nixos@CORE-PW0D2M1A/git/windows-compat-config"
              "lib/base64/ascii"
              "modules/darwin/services/yabai/extraConfig"
              "modules/home/programs/graphical/bars/sketchybar/dynamic-island-sketchybar/helper/islandhelper"
              "modules/home/programs/graphical/bars/sketchybar/dynamic-island-sketchybar/scripts/islands/music/get_artwork.scpt"
              "modules/home/programs/graphical/bars/sketchybar/dynamic-island-sketchybar/scripts/islands/volume/data/cache"
              "modules/home/programs/graphical/bars/sketchybar/dynamic-island-sketchybar/sketchybarrc"
              "systems/x86_64-linux/khanelinix/displays/hyprlandOutput"
              "systems/x86_64-linux/khanelinix/displays/swayOutput"
            ]
            ++ licensedDirectoryExcludes;

            formatter.ruff-format.options = [ "--isolated" ];
            formatter.nixf-diagnose.options = [
              "--ignore=sema-unused-def-lambda-witharg-formal"
              "--ignore=sema-primop-unknown"
            ];
          };
      };
    };
}
