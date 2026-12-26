# audit-package: wezterm darwin
# audit-review: Drop once nixpkgs fixes wezterm's vendored cairo-sys-rs under Darwin Clang 23 (-Wincompatible-pointer-types).
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  wezterm = prev.wezterm.overrideAttrs (
    old:
    let
      existingFlags = prev.lib.concatStringsSep " " (
        prev.lib.filter (s: s != "") [
          (toString (old.env.NIX_CFLAGS_COMPILE or ""))
          (toString (old.NIX_CFLAGS_COMPILE or ""))
        ]
      );
      upstreamChanged =
        prev.lib.versionOlder "0-unstable-2026-12-21" old.version
        || prev.lib.hasInfix "incompatible-pointer-types" existingFlags
        || prev.lib.hasInfix "cairo-image-source" (old.postPatch or "");
    in
    {
      env = (old.env or { }) // {
        NIX_CFLAGS_COMPILE =
          prev.lib.warnIf upstreamChanged
            "overlays/wezterm: upstream nixpkgs updated wezterm (${old.version}); verify whether the Darwin Clang 23 -Wno-error=incompatible-pointer-types workaround can be removed"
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
