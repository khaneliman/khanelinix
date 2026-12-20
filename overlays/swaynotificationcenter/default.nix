# audit-package: swaynotificationcenter linux
# audit-review: Check PulseDaemon volume changes and on-demand menubar actions.
_: _final: prev: {
  swaynotificationcenter = prev.swaynotificationcenter.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./inline-menus.patch
      ./volume-operations.patch
      (prev.fetchpatch2 {
        name = "track-cardless-output-volume.patch";
        url = "https://github.com/ErikReider/SwayNotificationCenter/commit/9ef724f953e8b29d62d2cc712bb2172f067bd98b.patch?full_index=1";
        hash = "sha256-g11mQRfLLt4Dg80DjmuCUD3KqrxW4Sw+lAPuf3BSpNw=";
      })
    ];
  });
}
