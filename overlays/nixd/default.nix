# audit-package: nixd darwin
# audit-review: Drop once nixpkgs-unstable includes https://github.com/NixOS/nixpkgs/pull/606829.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  nixd =
    let
      needsPin = (prev.lib.functionArgs prev.nixd.override) ? llvmPackages;
    in
    prev.lib.warnIf (!needsPin)
      "overlays/nixd: upstream nixpkgs-unstable pinned nixd to llvmPackages_21 (nixpkgs#606829); remove this overlay"
      (if needsPin then prev.nixd.override { llvmPackages = prev.llvmPackages_21; } else prev.nixd);
}
