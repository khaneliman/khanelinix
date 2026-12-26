# audit-package: harfbuzz darwin
# audit-review: Drop once harfbuzz CoreText shaping tests pass on newer macOS without skipping harfbust.tests.
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  harfbuzz = prev.harfbuzz.overrideAttrs (
    old:
    let
      isCustomVariant =
        old.pname == "harfbuzz-icu" || prev.lib.elem "-Draster=enabled" (old.mesonFlags or [ ]);
    in
    prev.lib.optionalAttrs isCustomVariant (
      prev.lib.warnIf (prev.lib.versionOlder "14.5.1" old.version)
        "overlays/harfbuzz: upstream harfbuzz updated (${old.version}); verify whether skipping harfbust.tests on Darwin can be removed"
        {
          postPatch = (old.postPatch or "") + ''
            substituteInPlace test/shape/data/in-house/meson.build \
              --replace-fail "  'harfbust.tests'," ""
          '';
        }
    )
  );
}
