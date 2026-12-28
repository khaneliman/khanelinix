{ homeCfg, pkgs }:
let
  policyJson = (pkgs.formats.json { }).generate "t3code-policy.json" {
    schemaVersion = 1;
    organization = "khanelinix";
    limits = {
      telemetry = false;
      # Nix installs every build, so an update a client asks for cannot work.
      updates.mode = "off";
    };
  };
  t3codePackage =
    if (homeCfg.programs.t3code.package or null) != null then
      homeCfg.programs.t3code.package
    else
      pkgs.t3code;
in
{
  blockedHosts = [ "ingest.t3.codes" ];

  # Every T3 Code server and desktop app on the host loads this file, and
  # refuses to start on a key its version does not know. Check it with the
  # build that will load it.
  file =
    pkgs.runCommand "t3code-policy.json"
      {
        nativeBuildInputs = [ t3codePackage ];
      }
      ''
        HOME=$TMPDIR t3 policy check ${policyJson}
        cp ${policyJson} $out
      '';
}
