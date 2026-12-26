# audit-package: microsoft-gsl darwin
# audit-review: Drop once nixpkgs fixes microsoft-gsl tests under Clang 23 (-Weverything -Werror lifetime-safety suggestions).
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  microsoft-gsl = prev.microsoft-gsl.overrideAttrs (
    old:
    prev.lib.warnIf
      (
        prev.lib.versionOlder "4.2.2" old.version
        || prev.lib.hasInfix "-Werror" (old.postPatch or "")
        || prev.lib.hasInfix "lifetime-safety" (old.postPatch or "")
        || prev.lib.hasInfix "-Wno-error" (old.env.NIX_CFLAGS_COMPILE or "")
      )
      "overlays/microsoft-gsl: upstream nixpkgs updated microsoft-gsl (${old.version}); verify whether the Clang 23 -Werror workaround can be removed"
      {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace tests/CMakeLists.txt \
            --replace-fail "-Werror" ""
        '';
      }
  );
}
