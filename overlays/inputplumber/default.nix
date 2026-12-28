# audit-review: Drop once Jovian's InputPlumber no longer ships the D-Bus demo.
_: _final: prev:
prev.lib.optionalAttrs (prev ? jovianPackages) {
  jovianPackages = prev.jovianPackages.overrideScope (
    _: jovian: {
      inputplumber = jovian.inputplumber.overrideAttrs (old: {
        # NixOS starts the real daemon via systemd. Keep its bus policy intact.
        postInstall = old.postInstall + ''
          service="$out/share/dbus-1/system-services/org.shadowblip.InputPlumber.service"
          grep -Fxq 'Name=com.github.guelfey.Demo' "$service"
          rm "$service"
        '';
      });
    }
  );
}
