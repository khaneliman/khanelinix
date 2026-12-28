# audit-package: vdirsyncer linux
# audit-review: Drop when GoogleSession refreshes before expiry and reuses the refreshed token.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  vdirsyncer = prev.vdirsyncer.overridePythonAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./google-refresh.patch ];
    postPatch = (old.postPatch or "") + ''
      cp ${./test_google_refresh.py} tests/test_google_refresh.py
    '';
  });
}
