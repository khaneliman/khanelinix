# audit-package: swayfx-unwrapped linux
# audit-review: Drop once SwayFX handles libinput 1.32 circular scrolling like Sway.
_: _final: prev: {
  swayfx-unwrapped = prev.swayfx-unwrapped.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      (prev.fetchpatch2 {
        name = "handle-libinput-config-scroll-circular.patch";
        url = "https://github.com/swaywm/sway/commit/1652c54b73f67df17b7b4ab0b0f7048204aa8104.patch?full_index=1";
        hash = "sha256-BZGG0e9vTwCNe1j5J0QUA7wKfqxSEz3w5OH8PgvIL+k=";
      })
    ];
  });
}
