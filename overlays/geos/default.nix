# audit-package: geos darwin
# audit-review: Drop once geos unit-geom-Envelope passes under ARM64 Darwin Clang 23.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  geos = prev.geos.overrideAttrs (
    old:
    let
      upstreamChanged = prev.lib.versionOlder "3.14.1" old.version || (old ? checkPhase);
    in
    prev.lib.warnIf upstreamChanged
      "overlays/geos: upstream geos updated (${old.version}); verify whether skipping unit-geom-Envelope on Darwin can be removed"
      {
        checkPhase = ''
          runHook preCheck
          ctest -j "$NIX_BUILD_CORES" --output-on-failure -E '^unit-geom-Envelope$'
          runHook postCheck
        '';
      }
  );
}
