# audit-package: skhd darwin
# audit-review: Drop when skhd waits for Secure Keyboard Entry to end at startup.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  skhd = prev.skhd.overrideAttrs (old: {
    # loginwindow can hold secure input for hours. Exiting makes launchd
    # restart the agent repeatedly while the screen is locked.
    patches = (old.patches or [ ]) ++ [ ./wait-for-secure-input.patch ];
  });
}
