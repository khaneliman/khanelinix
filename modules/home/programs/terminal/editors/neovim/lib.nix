_:
let
  # Recursively unwrap mkIf/mkMerge/mkOverride module system wrappers
  # to extract actual package values from raw option definitions.
  collectPackages =
    lib: val:
    if builtins.isList val then
      lib.concatMap (collectPackages lib) val
    else if (val._type or "") == "if" then
      if val.condition then collectPackages lib val.content else [ ]
    else if (val._type or "") == "merge" then
      lib.concatMap (collectPackages lib) val.contents
    else if (val._type or "") == "override" then
      collectPackages lib val.content
    else
      [ val ];
in
{
  # Collect installed package names once so evaluating multiple profiles does
  # not repeatedly walk home.packages.definitionsWithLocations.
  mkInstalledPackageNameSet =
    { lib, options }:
    let
      definitions = options.home.packages.definitionsWithLocations;
      relevantDefinitions = builtins.filter (
        def: !lib.hasInfix "/modules/home/programs/terminal/editors/neovim" (toString def.file)
      ) definitions;
      packages = lib.concatMap (d: collectPackages lib d.value) relevantDefinitions;
      packageNames = map lib.getName (builtins.filter lib.isDerivation packages);
    in
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value = true;
      }) packageNames
    );

  # For each enabled nixvim dependency, resolve its actual package name and
  # check if it's already installed in home.packages.
  dependenciesToDisable =
    {
      lib,
      installedPackageNameSet,
      khanelivimConfiguration,
    }:
    let
      deps = khanelivimConfiguration.config.dependencies;
      depOptions = khanelivimConfiguration.options.dependencies or null;
      isActiveDependency =
        name:
        if depOptions == null then
          true
        else
          # Skip mkRemovedOptionModule stubs (option leaves with no enable
          # submodule), whose config values throw when evaluated.
          !(lib.isOption (depOptions.${name} or null)) && (depOptions.${name} or { }) ? enable;
    in
    builtins.filter (
      name:
      isActiveDependency name
      && deps.${name}.enable
      && deps.${name}.package != null
      && builtins.hasAttr (lib.getName deps.${name}.package) installedPackageNameSet
    ) (builtins.attrNames deps);
}
