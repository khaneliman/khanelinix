# audit-package: zig_0_15 darwin
# audit-package: zig_0_16 darwin
# audit-review: Drop once nixpkgs fixes zig_0_15 and zig_0_16 zig2.c under Darwin Clang 23 (-Wincompatible-pointer-types).
_: _final: prev:
let
  fixZig =
    attrName: expectedVersion: pkg:
    pkg.overrideAttrs (
      old:
      let
        existingFlags = prev.lib.concatStringsSep " " (
          prev.lib.filter (s: s != "") [
            (toString (old.env.NIX_CFLAGS_COMPILE or ""))
            (toString (old.NIX_CFLAGS_COMPILE or ""))
          ]
        );
        upstreamChanged =
          prev.lib.versionOlder expectedVersion old.version
          || prev.lib.hasInfix "incompatible-pointer-types" existingFlags;
      in
      {
        env = (old.env or { }) // {
          NIX_CFLAGS_COMPILE =
            prev.lib.warnIf upstreamChanged
              "overlays/zig: upstream nixpkgs updated ${attrName} (${old.version}); verify whether the Darwin Clang 23 -Wno-error=incompatible-pointer-types workaround can be removed"
              (
                prev.lib.concatStringsSep " " (
                  prev.lib.filter (s: s != "") [
                    (toString (old.env.NIX_CFLAGS_COMPILE or ""))
                    "-Wno-error=incompatible-pointer-types"
                  ]
                )
              );
        };
      }
    );
in
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  zig_0_15 = fixZig "zig_0_15" "0.15.2" prev.zig_0_15;
  zig_0_16 = fixZig "zig_0_16" "0.16.0" prev.zig_0_16;
}
