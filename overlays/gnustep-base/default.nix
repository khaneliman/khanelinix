# audit-package: gnustep-base linux
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607236.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  gnustep-base =
    prev.lib.warnIf
      (
        prev.lib.any (
          p: prev.lib.hasInfix "bace6f54fd5fb882cb3adc79c87cc82d5c6d9c70" (p.name or (toString p))
        ) (prev.gnustep-base.patches or [ ])
        || prev.lib.versionOlder "1.29.0" prev.gnustep-base.version
      )
      "overlays/gnustep-base: upstream nixpkgs updated gnustep-base (nixpkgs#607236); verify whether Clang 23 patches can be removed"
      (
        prev.gnustep-base.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            # https://github.com/gnustep/libs-base/issues/589
            (prev.fetchpatch {
              url = "https://github.com/gnustep/libs-base/commit/bace6f54fd5fb882cb3adc79c87cc82d5c6d9c70.patch";
              hash = "sha256-+dYOpMulyB2A4O2yILrE0EhrerEmhmN1jY4xwgdxcYo=";
            })
            # https://github.com/gnustep/libs-base/issues/809
            (prev.fetchpatch {
              url = "https://github.com/gnustep/libs-base/commit/4a61eee44f537e5f83f68d447c29a6e5b6e40fdc.patch";
              hash = "sha256-f3v4JxHnUnIoyfecXx4B051OKyWXLLpHrUZbP9N4WYI=";
            })
          ];
        })
      );
}
