# audit-package: syncthingtray-minimal linux
# audit-review: Drop once the connector tests accept Qt's password-redacted URLs.
_: _final: prev: {
  syncthingtray = prev.syncthingtray.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      (prev.fetchpatch2 {
        name = "syncthingtray-qt-redacted-url.patch";
        url = "https://github.com/Martchus/syncthingtray/commit/2f650614eb200c196fda939785416ed6c38301a0.patch";
        hash = "sha256-isk2Z8p8bbC8HxdxAvlrydlUBh844EnD+jnbu17lDPc=";
      })
    ];
  });
}
