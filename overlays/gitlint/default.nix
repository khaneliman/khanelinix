# audit-package: gitlint
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/601346.
_: _final: prev: {
  gitlint =
    prev.lib.warnIf
      (
        (prev.gitlint.dontCheckPythonMetadata or false)
        || prev.lib.versionOlder "0.19.1" prev.gitlint.version
        || (prev.python3Packages ? gitlint-core)
      )
      "overlays/gitlint: upstream nixpkgs updated gitlint (nixpkgs#601346); verify whether this overlay can be removed"
      (
        prev.gitlint.overrideAttrs {
          # Upstream builds from gitlint-core/ whose metadata name is gitlint-core.
          dontCheckPythonMetadata = true;
        }
      );
}
