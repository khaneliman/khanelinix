# audit-package: lldb darwin
# audit-review: Drop once nixpkgs adds darwin.sigtool (codesign) or disables LLDB_CODESIGN_IDENTITY for lldb 23 on Darwin.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  lldb = prev.lldb.overrideAttrs (
    old:
    let
      hasSigtool = prev.lib.any (p: (p.pname or "") == "sigtool") (old.nativeBuildInputs or [ ]);
      hasEmptyIdentity = prev.lib.any (f: prev.lib.hasInfix "LLDB_CODESIGN_IDENTITY=" (toString f)) (
        old.cmakeFlags or [ ]
      );
      upstreamChanged = prev.lib.versionOlder "23.1.7" old.version || hasSigtool || hasEmptyIdentity;
    in
    {
      nativeBuildInputs =
        prev.lib.warnIf upstreamChanged
          "overlays/lldb: upstream nixpkgs updated lldb (${old.version}); verify whether adding darwin.sigtool on Darwin can be removed"
          ((old.nativeBuildInputs or [ ]) ++ [ prev.darwin.sigtool ]);
    }
  );
}
