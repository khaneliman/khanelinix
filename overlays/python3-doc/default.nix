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
          # relative to CWD instead of sphinxRoot ("Doc").
          postPatch = (old.postPatch or "") + ''
            if [ -d Doc/tools ] && [ ! -e tools ]; then
              ln -s Doc/tools tools
            fi
          '';
        })
      );
in
{
  python314 = prev.python314 // {
    doc = fixedDoc;
  };
}
