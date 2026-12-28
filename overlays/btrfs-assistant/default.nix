# audit-package: btrfs-assistant linux
# audit-review: Drop once nixpkgs packages the upstream btrfs-assistant zetrian rewrite (4.x).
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
      version = "3.99.0-unstable-2026-12-24";

      src = prev.fetchFromGitLab {
        owner = "btrfs-assistant";
        repo = "btrfs-assistant";
        rev = "32f8f18c67b2a58b07aae58dcab09d6ed8d914b3";
        hash = "sha256-kWZWQgKzemiBuafYZaV2qCTwMb/n3HM2Mf+4h+YDOFs=";
      };

      patches = [ ./fstab-symlink.patch ];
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
