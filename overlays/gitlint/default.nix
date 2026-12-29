# audit-package: gitlint darwin
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/601346.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  gitlint =
    prev.lib.warnIf
      (
        prev.gitlint.pname == "gitlint-core"
        || (prev.gitlint.dontCheckPythonMetadata or false)
        || prev.lib.versionOlder "0.19.1" prev.gitlint.version
        || (prev.python3Packages ? gitlint-core)
      )
      "overlays/gitlint: upstream nixpkgs-unstable updated gitlint (nixpkgs#601346); verify whether this overlay can be removed"
      (
        prev.gitlint.overrideAttrs {
          # Upstream builds from gitlint-core/ whose metadata name is gitlint-core.
          dontCheckPythonMetadata = true;
        }
      );
}
