# audit-package: cmake-format darwin
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607284.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  cmake-format =
    prev.lib.warnIf
      (
        prev.cmake-format.pname == "cmakelang"
        || (prev.cmake-format.dontCheckPythonMetadata or false)
        || prev.lib.hasInfix "cmake-format" (prev.cmake-format.postPatch or "")
      )
      "overlays/cmake-format: upstream nixpkgs-unstable fixed cmake-format metadata (nixpkgs#607284); remove this overlay"
      (
        prev.cmake-format.overrideAttrs {
          pname = "cmakelang";
        }
      );
}
