# audit-package: sketchybar darwin
# audit-review: Check whether the locked source contains the deferred-resize fix before dropping the backport.
_: _final: prev: {
  sketchybar = prev.sketchybar.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      # Deferred resize callbacks must not retain embedded popup/bar windows.
      # Backport of https://github.com/FelixKratz/SketchyBar/pull/875 (26723d1).
      ./patches/sketchybar-2.24.0-deferred-surface-lifetime.patch
      # Coalesce display reconfiguration, sleep/wake, and unlock events off the
      # CoreGraphics callback and skip resetting unchanged bar topology
      # (see https://github.com/FelixKratz/SketchyBar/issues/776 and
      # https://github.com/FelixKratz/SketchyBar/pull/847).
      ./patches/sketchybar-2.24.1-coalesce-wake-reconfig.patch
      # Retain UUID-matched bars across display ID or arrangement changes and
      # avoid allocating SLSWindow instances for undrawn items or closed popups
      # (see https://github.com/FelixKratz/SketchyBar/pull/881 and
      # https://github.com/FelixKratz/SketchyBar/pull/887).
      ./patches/sketchybar-2.24.1-retain-and-lazy-windows.patch
      # Commit the visible wake transaction before dispatching async scripts,
      # pre-size item windows with cached order chains and tracking areas, and
      # coalesce app_windows queries while ignoring SketchyBar's own windows
      # (see https://github.com/FelixKratz/SketchyBar/issues/776 and
      # https://github.com/FelixKratz/SketchyBar/pull/847).
      ./patches/sketchybar-2.24.1-fast-wake-commit-and-app-windows.patch
    ];
  });
}
