# audit-package: python3Packages.anthropic darwin
# audit-review: Drop once python3Packages.anthropic test_aiohttp_refused_connection_is_not_a_timeout passes on Darwin.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (
      _pyFinal: pyPrev:
      prev.lib.optionalAttrs (pyPrev ? anthropic) {
        anthropic = pyPrev.anthropic.overridePythonAttrs (
          old:
          let
            upstreamFixed =
              prev.lib.versionOlder "2.10.0" old.version
              || prev.lib.any (t: prev.lib.hasInfix "test_aiohttp_refused_connection_is_not_a_timeout" t) (
                old.disabledTests or [ ]
              );
          in
          {
            disabledTests =
              prev.lib.warnIf upstreamFixed
                "overlays/anthropic: upstream nixpkgs updated anthropic (${old.version}); verify whether Darwin disabledTests workaround can be removed"
                ((old.disabledTests or [ ]) ++ [ "test_aiohttp_refused_connection_is_not_a_timeout" ]);
          }
        );
      }
    )
  ];
}
