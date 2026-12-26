# audit-package: python314.doc
# audit-review: Drop once nixpkgs fixes Python 3.14 Sphinx 9.2 search_scorer.js path.
_: _final: prev:
let
  origDoc = prev.python314.doc;
  fixedDoc =
    prev.lib.warnIf
      (
        prev.lib.versionOlder "3.14.11" prev.python314.version
        || (origDoc.postPatch or "") != ""
        || (origDoc.preInstallSphinx or "") != ""
      )
      "overlays/python3-doc: upstream nixpkgs updated python314 or its doc build; check if Sphinx 9.2 search_scorer.js workaround can be removed"
      (
        origDoc.overrideAttrs (old: {
          # Sphinx 9.2 resolves html_search_scorer ('tools/static/search_scorer.js')
          # relative to CWD instead of sphinxRoot ("Doc"). Resolve it via
          # os.path.abspath in Doc/conf.py (where CWD is Doc/) instead of
          # symlinking tools -> Doc/tools, which collides with CPython's
          # top-level Tools/ directory on case-insensitive macOS APFS.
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
