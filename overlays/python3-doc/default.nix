# audit-package: python314.doc darwin
# audit-review: Drop once nixpkgs replaces preBuildSphinx = "ln -s Doc/tools tools" (collides with Tools/ on APFS).
_: _final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin (
  let
    origDoc = prev.python314.doc;
    fixedDoc =
      prev.lib.warnIf
        (
          prev.lib.versionOlder "3.14.11" prev.python314.version
          || (origDoc.postPatch or "") != ""
          || (origDoc.preBuildSphinx or "") != "ln -s Doc/tools tools"
        )
        "overlays/python3-doc: upstream nixpkgs updated python314 or its doc build; check if Darwin Sphinx 9.2 APFS workaround can be removed"
        (
          origDoc.overrideAttrs (old: {
            # Upstream works around Sphinx 9.2's CWD-relative html_search_scorer
            # with `ln -s Doc/tools tools`, which collides with CPython's
            # top-level Tools/ directory on case-insensitive macOS APFS.
            preBuildSphinx = "";
            postPatch = (old.postPatch or "") + ''
              substituteInPlace Doc/conf.py \
                --replace-fail 'html_search_scorer = "tools/static/search_scorer.js"' \
                               'html_search_scorer = os.path.abspath("tools/static/search_scorer.js")'
            '';
          })
        );
  in
  {
    python314 = prev.python314 // {
      doc = fixedDoc;
    };
  }
)
