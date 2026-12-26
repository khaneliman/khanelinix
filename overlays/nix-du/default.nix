# audit-package: nix-du
# audit-review: Drop once nixpkgs fixes nix-du 1.2.4 cli_test_dir NotFound integration test failures.
_: _final: prev: {
  nix-du =
    prev.lib.warnIf (prev.lib.versionOlder "1.2.4" prev.nix-du.version)
      "overlays/nix-du: upstream nixpkgs updated nix-du; verify whether doCheck = false can be removed"
      (
        prev.nix-du.overrideAttrs (old: {
          doCheck = false;
          doInstallCheck = true;
          nativeInstallCheckInputs = (old.nativeInstallCheckInputs or [ ]) ++ [ prev.versionCheckHook ];
        })
      );
}
