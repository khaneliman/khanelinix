# audit-package: python3Packages.fastmcp
# audit-review: Drop once every nixpkgs input includes https://github.com/NixOS/nixpkgs/pull/609134 and https://github.com/NixOS/nixpkgs/pull/609804.
_: _final: prev: {
  pythonPackagesExtensions = (prev.pythonPackagesExtensions or [ ]) ++ [
    (
      _pyFinal: pyPrev:
      let
        upstreamSkips = pyPrev.fastmcp.disabledTests or [ ];
        skips = prev.lib.subtractLists upstreamSkips (
          [
            # Test expects no 'issuer' key, while current auth stack emits {'issuer': None}.
            "test_storage_data_structure"
          ]
          ++ prev.lib.optionals prev.stdenv.hostPlatform.isDarwin [
            # The session is gone by the last request: https://github.com/PrefectHQ/fastmcp/issues/8154
            "test_rejects_unlisted_host_or_origin_for_open_session"
          ]
        );
      in
      {
        fastmcp =
          prev.lib.warnIf (skips == [ ])
            "overlays/fastmcp: nixpkgs now skips every test this overlay does; remove it once no input needs it"
            (
              pyPrev.fastmcp.overrideAttrs {
                disabledTests = upstreamSkips ++ skips;
              }
            );
      }
    )
  ];
}
