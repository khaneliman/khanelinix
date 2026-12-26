# audit-package: python3Packages.fakeredis darwin
# audit-review: Drop once https://github.com/NixOS/nixpkgs/issues/607050 is fixed in nixpkgs-unstable.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (
      _pyFinal: pyPrev:
      prev.lib.optionalAttrs (pyPrev ? fakeredis) {
        fakeredis = pyPrev.fakeredis.overridePythonAttrs (
          old:
          let
            upstreamFixed =
              prev.lib.versionOlder "2.41.0" old.version
              || prev.lib.any (t: prev.lib.hasInfix "test_increx_byfloat_bounds" t) (old.disabledTests or [ ]);
          in
          prev.lib.warnIf upstreamFixed
            "overlays/fakeredis: upstream nixpkgs updated fakeredis (${old.version}); verify whether Darwin disabledTests workaround (nixpkgs#607050) can be removed"
            {
              disabledTests = (old.disabledTests or [ ]) ++ [
                "test_increx_byfloat_bounds"
                "test_hash_fields_expire_in_order_and_once"
              ];
            }
        );
      }
    )
  ];
}
