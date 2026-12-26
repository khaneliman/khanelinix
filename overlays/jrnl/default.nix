# audit-package: jrnl
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607181.
_: _final: prev: {
  jrnl =
    prev.lib.warnIf
      (
        builtins.elem "python-dateutil" (prev.jrnl.pythonRelaxDeps or [ ])
        || prev.lib.versionOlder "4.6" prev.jrnl.version
      )
      "overlays/jrnl: upstream nixpkgs updated jrnl (nixpkgs#607181); verify whether this overlay can be removed"
      (
        prev.jrnl.overrideAttrs (old: {
          pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "python-dateutil" ];
        })
      );
}
