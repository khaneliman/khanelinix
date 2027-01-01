lib:
let
  nixos = ".#nixosConfigurations.$1.config.system.build.toplevel";
  darwin = ".#darwinConfigurations.$1.config.system.build.toplevel";
  closureSize = recursive: target: ''
    outputs=$(nix build --no-link --print-out-paths "${target}") &&
      nix path-info --closure-size --human-readable ${lib.optionalString recursive "--recursive "}--stdin <<< "$outputs"
  '';
in
{
  ncs-sys = closureSize false nixos;
  ncs-darwin = closureSize false darwin;
  ncs-home = closureSize false ".#homeConfigurations.$1.activationPackage";
  ncs = closureSize true "nixpkgs#$1";
  ncsdc = closureSize true darwin;
  ncsnc = closureSize true nixos;
}
