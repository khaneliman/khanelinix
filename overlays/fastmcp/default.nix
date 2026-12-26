# audit-package: python3Packages.fastmcp
# audit-review: Drop once nixpkgs-unstable updates fastmcp (https://github.com/NixOS/nixpkgs/pull/563493) or fixes test_storage_data_structure.
_: _final: prev: {
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (_pyFinal: pyPrev: {
      fastmcp =
        prev.lib.warnIf
          (
            builtins.elem "test_storage_data_structure" (pyPrev.fastmcp.disabledTests or [ ])
            || prev.lib.versionOlder "3.4.7" pyPrev.fastmcp.version
          )
          "overlays/fastmcp: upstream nixpkgs updated fastmcp (nixpkgs#563493); verify whether test_storage_data_structure skip can be removed"
          (
            pyPrev.fastmcp.overrideAttrs (old: {
              # Test expects no 'issuer' key, while current auth stack emits {'issuer': None}.
              disabledTests = (old.disabledTests or [ ]) ++ [
                "test_storage_data_structure"
              ];
            })
          );
    })
  ];
}
