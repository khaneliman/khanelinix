# audit-package: npm-lockfile-fix darwin
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/607248.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  npm-lockfile-fix =
    prev.lib.warnIf
      (
        prev.lib.versionOlder "0.1.1" prev.npm-lockfile-fix.version
        || prev.lib.hasInfix "setup.py" (prev.npm-lockfile-fix.postPatch or "")
        || (prev.npm-lockfile-fix.dontCheckPythonMetadata or false)
      )
      "overlays/npm-lockfile-fix: upstream nixpkgs-unstable updated npm-lockfile-fix (nixpkgs#607248); verify whether this overlay can be removed"
      (
        prev.npm-lockfile-fix.overrideAttrs (old: {
          # The v0.1.1 tag still declares 0.1.0 in setup.py.
          postPatch = (old.postPatch or "") + ''
            substituteInPlace setup.py \
              --replace-fail 'version="0.1.0"' 'version="${old.version}"'
          '';
        })
      );
}
