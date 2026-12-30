# audit-package: btrfs-assistant linux
# audit-review: Track khaneliman/btrfs-assistant feat/unified-storage-tree-ui until upstream merges and nixpkgs packages 4.x.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  btrfs-assistant = prev.btrfs-assistant.overrideAttrs (
    old:
    let
      helperPath = prev.lib.makeBinPath [
        prev.btrfs-progs
        prev.coreutils
        prev.diffutils
        prev.util-linux
      ];
    in
    {
      version = "3.99.0-unstable-2026-12-29";

      src = prev.fetchFromGitLab {
        owner = "khaneliman";
        repo = "btrfs-assistant";
        rev = "048d5ca7903d9bb9435cdc9f839cd45e6942d185";
        hash = "sha256-VX+KrRD3BKPgZ0QVE8AVODYpf1ZOyvYc2ufLx1CSC/w=";
      };

      patches = [ ];
      prePatch = "";
      postPatch = ''
        substituteInPlace src/helper/main.cpp \
          --replace-fail \
            'setenv("PATH", "/usr/bin:/usr/sbin:/bin:/sbin", 1);' \
            'setenv("PATH", "${helperPath}:/run/current-system/sw/bin:/usr/bin:/usr/sbin:/bin:/sbin", 1);'

        substituteInPlace src/common/SettingRules.cpp data/btrfs-assistant.toml \
          --replace-fail /usr/bin/snapper ${prev.lib.getExe prev.snapper} \
          --replace-fail /usr/bin/ssh ${prev.lib.getExe' prev.openssh "ssh"}
      '';

      buildInputs = (old.buildInputs or [ ]) ++ [
        prev.diffutils
        prev.openssh
        prev.tomlplusplus
      ];

      meta = old.meta // {
        mainProgram = "btrfs-assistant";
      };
    }
  );
}
