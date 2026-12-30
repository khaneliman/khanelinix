{
  lib,
  alsa-lib,
  aws-lc,
  cargo,
  fetchFromGitHub,
  makeWrapper,
  pkg-config,
  rustPlatform,
  rustc,
  stdenv,
  ...
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "bevy_brp_mcp";
  version = "0.24.1";

  src = fetchFromGitHub {
    owner = "natepiano";
    repo = "bevy_brp";
    rev = "v${finalAttrs.version}";
    hash = "sha256-tyMhfQEeUcZeBc6Z54dmBmosfd8RT2BmL7O/vyWeHy0=";
  };

  patches = [
    ./progressive-tool-help.patch
  ];

  buildAndTestSubdir = "mcp";

  cargoHash = "sha256-2h0Y+Dlk68f9quC9s996pcJww8c/wN1aNkDvB+ahxmw=";

  nativeBuildInputs = [
    makeWrapper
    pkg-config
    rustPlatform.bindgenHook
  ];

  buildInputs = [ aws-lc ] ++ lib.optional stdenv.hostPlatform.isLinux alsa-lib;

  postFixup = ''
    wrapProgram $out/bin/bevy_brp_mcp \
      --suffix PATH : ${
        lib.makeBinPath [
          cargo
          rustc
        ]
      }
  '';

  doInstallCheck = true;

  installCheckPhase = ''
    runHook preInstallCheck

    response="$(
      printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"khanelinix-smoke","version":"0"}}}' \
        | "$out/bin/bevy_brp_mcp"
    )"
    grep -q '"protocolVersion":"2024-11-05"' <<< "$response"
    grep -q '"tools"' <<< "$response"

    runHook postInstallCheck
  '';

  meta = {
    description = "MCP server for Bevy Remote Protocol integration";
    homepage = "https://github.com/natepiano/bevy_brp";
    changelog = "https://github.com/natepiano/bevy_brp/blob/v${finalAttrs.version}/mcp/CHANGELOG.md";
    license = [
      lib.licenses.mit
      lib.licenses.asl20
    ];
    maintainers = [ lib.maintainers.khaneliman ];
    mainProgram = "bevy_brp_mcp";
    platforms = lib.platforms.unix;
    sourceProvenance = [ lib.sourceTypes.fromSource ];
  };
})
