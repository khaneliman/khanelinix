# audit-package: sketchybar darwin
# audit-review: Check whether the locked source contains the deferred-resize fix before dropping the backport.
_: _final: prev: {
  sketchybar = prev.sketchybar.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      # Deferred resize callbacks must not retain embedded popup/bar windows.
      # Backport of https://github.com/FelixKratz/SketchyBar/pull/875 (26723d1).
      ./sketchybar-2.24.0-deferred-surface-lifetime.patch
      # Coalesce display reconfiguration, sleep/wake, and unlock events off the
      # CoreGraphics callback and skip resetting unchanged bar topology
      # (see https://github.com/FelixKratz/SketchyBar/issues/776 and
      # https://github.com/FelixKratz/SketchyBar/pull/847).
      ./sketchybar-2.24.1-coalesce-wake-reconfig.patch
      # Retain UUID-matched bars across display ID or arrangement changes and
      # avoid allocating SLSWindow instances for undrawn items or closed popups
      # (see https://github.com/FelixKratz/SketchyBar/pull/881 and
      # https://github.com/FelixKratz/SketchyBar/pull/887).
      ./sketchybar-2.24.1-retain-and-lazy-windows.patch
    ];
  });
}
