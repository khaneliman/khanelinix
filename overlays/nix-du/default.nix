# audit-package: nix-du darwin
# audit-review: Drop once nixpkgs-unstable updates nix-du past 1.2.4 (fixes cli_test_dir NotFound integration test failures).
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  nix-du =
    prev.lib.warnIf (prev.lib.versionOlder "1.2.4" prev.nix-du.version)
      "overlays/nix-du: upstream nixpkgs-unstable updated nix-du; verify whether doCheck = false can be removed"
      (
        prev.nix-du.overrideAttrs (old: {
          doCheck = false;
          doInstallCheck = true;
          nativeInstallCheckInputs = (old.nativeInstallCheckInputs or [ ]) ++ [ prev.versionCheckHook ];
        })
      );
}
