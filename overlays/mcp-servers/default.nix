{ inputs }:
final: prev:
let
  addPyprojectVersionPatchHook =
    pkgName:
    let
      pkg = prev.${pkgName};
      hasHook = prev.lib.any (
        p: prev.lib.hasInfix "pyproject-version-patch-hook" (p.name or (toString p))
      ) (pkg.nativeBuildInputs or [ ]);
    in
    prev.lib.warnIf (hasHook || prev.lib.versionOlder "2.9.0" pkg.version)
      "overlays/mcp-servers: upstream nixpkgs fixed ${pkgName} (fixed on nixpkgs-master 53f56331567b); remove pyprojectVersionPatchHook override"
      (
        pkg.overrideAttrs (old: {
          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
            prev.python3Packages.pyprojectVersionPatchHook
          ];
        })
      );
in
{
  inherit (inputs.mcp-servers-nix.packages.${final.stdenv.hostPlatform.system})
    mcp-server-filesystem
    mcp-server-sequential-thinking
    ;

  mcp-server-fetch = addPyprojectVersionPatchHook "mcp-server-fetch";
  mcp-server-git = addPyprojectVersionPatchHook "mcp-server-git";
}
