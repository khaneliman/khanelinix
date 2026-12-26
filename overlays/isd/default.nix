# audit-package: isd
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607351.
_: _final: prev: {
  isd =
    prev.lib.warnIf
      (
        (prev.isd.dontCheckPythonMetadata or false)
        || prev.isd.pname == "isd-tui"
        || prev.lib.versionOlder "0.6.3" prev.isd.version
      )
      "overlays/isd: upstream nixpkgs updated isd (nixpkgs#607351); verify whether this overlay can be removed"
      (
        prev.isd.overrideAttrs {
          # Python project metadata is named isd-tui.
          dontCheckPythonMetadata = true;
        }
      );
}
