# audit-package: cmake-format
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607284.
_: _final: prev: {
  cmake-format =
    prev.lib.warnIf
      (prev.cmake-format.pname == "cmakelang" || (prev.cmake-format.dontCheckPythonMetadata or false))
      "overlays/cmake-format: upstream nixpkgs fixed cmake-format metadata (nixpkgs#607284); remove this overlay"
      (
        prev.cmake-format.overrideAttrs {
          pname = "cmakelang";
        }
      );
}
