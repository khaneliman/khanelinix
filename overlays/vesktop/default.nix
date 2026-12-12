_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  vesktop = prev.vesktop.overrideAttrs (old: {
    # Upstream never throttles the renderer, so a window on a hidden space
    # keeps drawing every frame. Let Chromium pause it like a background tab.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/main/mainWindow.ts \
        --replace-fail "backgroundThrottling: false" "backgroundThrottling: true"
    '';
  });
}
