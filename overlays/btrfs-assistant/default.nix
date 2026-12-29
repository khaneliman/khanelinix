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
        rev = "004ae8668c2fd7bb9b4043a7c2a05922a29b3849";
        hash = "sha256-8w37j30TSDYQEvhGXIIBtcPCRoM6ZNBEZm65s1O1NjQ=";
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
