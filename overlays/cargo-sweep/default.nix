# audit-package: cargo-sweep
# audit-review: Drop or migrate to cargo-clean-all / cargo-storage once nixpkgs#607309 lands on channel.
_: _final: prev: {
  cargo-sweep =
    prev.lib.warnIf (prev.lib.versionOlder "0.8.0" prev.cargo-sweep.version)
      "overlays/cargo-sweep: upstream nixpkgs updated cargo-sweep; verify whether doCheck = false can be removed"
      (
        prev.cargo-sweep.overrideAttrs {
          # 6 integration tests fail under current Cargo; nixpkgs#607309 drops cargo-sweep on master.
          doCheck = false;
        }
      );
}
