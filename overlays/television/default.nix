# audit-package: television darwin
# audit-review: Drop once nixpkgs-unstable fixes television 0.15.9 target/*/assets/tv.1 install path.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  television =
    prev.lib.warnIf
      (
        prev.lib.versionOlder "0.15.9" prev.television.version
        || !(prev.lib.hasInfix "target/${prev.stdenv.hostPlatform.rust.cargoShortTarget}/assets/tv.1" (
          prev.television.postInstall or ""
        ))
      )
      "overlays/television: upstream nixpkgs-unstable updated television; verify whether the tv.1 man page workaround can be removed"
      (
        prev.television.overrideAttrs (old: {
          # build.rs derives assets/tv.1 from OUT_DIR ancestors, which misses target/<triple>/assets/tv.1.
          postInstall =
            builtins.replaceStrings
              [ "installManPage target/${prev.stdenv.hostPlatform.rust.cargoShortTarget}/assets/tv.1" ]
              [
                ''
                  tvMan="target/${prev.stdenv.hostPlatform.rust.cargoShortTarget}/assets/tv.1"
                  if [ ! -f "$tvMan" ]; then
                    tvMan="$(find target "''${CARGO_BUILD_BUILD_DIR:-target}" -name tv.1 -type f 2>/dev/null | head -n 1 || true)"
                  fi
                  if [ -n "$tvMan" ] && [ -f "$tvMan" ]; then
                    installManPage "$tvMan"
                  fi
                ''
              ]
              (old.postInstall or "");
        })
      );
}
