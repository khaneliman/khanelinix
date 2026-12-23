{
  autoPatchelfHook,
  buildNpmPackage,
  importNpmLock,
}:
buildNpmPackage {
  pname = "foo-bar";
  version = "0.1.0";

  src = ./.;

  # sass-embedded ships a prebuilt Dart binary that the build has to run.
  nativeBuildInputs = [ autoPatchelfHook ];
  dontAutoPatchelf = true;
  preBuild = ''
    autoPatchelf node_modules/sass-embedded-linux-*
  '';

  # The CLI otherwise stops the sandboxed build to ask about analytics.
  env.NG_CLI_ANALYTICS = "false";

  # Read integrity hashes from package-lock.json so that lockfile updates need
  # no separate npmDepsHash.
  npmDeps = importNpmLock { npmRoot = ./.; };
  inherit (importNpmLock) npmConfigHook;
}
