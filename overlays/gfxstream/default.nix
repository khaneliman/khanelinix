# audit-package: gfxstream darwin
# audit-review: Drop once nixpkgs fixes gfxstream MacNative.m under Darwin Clang 23 (-Wincompatible-pointer-types).
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  gfxstream = prev.gfxstream.overrideAttrs (
    old:
    let
      existingFlags = prev.lib.concatStringsSep " " (
        prev.lib.filter (s: s != "") [
          (toString (old.env.NIX_CFLAGS_COMPILE or ""))
          (toString (old.NIX_CFLAGS_COMPILE or ""))
        ]
      );
      upstreamChanged =
        prev.lib.versionOlder "0.1.2" old.version
        || prev.lib.hasInfix "incompatible-pointer-types" existingFlags
        || prev.lib.hasInfix "MacNative.m" (old.postPatch or "");
    in
    {
      env = (old.env or { }) // {
        NIX_CFLAGS_COMPILE =
          prev.lib.warnIf upstreamChanged
            "overlays/gfxstream: upstream nixpkgs updated gfxstream (${old.version}); verify whether the Darwin Clang 23 -Wno-error=incompatible-pointer-types workaround can be removed"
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
}
