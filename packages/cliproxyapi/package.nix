{
  buildGoModule,
  fetchFromGitHub,
  lib,
  stdenv,
  ...
}:

buildGoModule (finalAttrs: {
  pname = "cliproxyapi";
  version = "8.1.35-0";

  src = fetchFromGitHub {
    owner = "kaitranntt";
    repo = "CLIProxyAPIPlus";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ocqhoipSpZw/3BLuOLZhP61yDagH/n5b8CTPGOlKNyg=";
  };

  patches = [ ./copilot-responses-compatibility.patch ];

  vendorHash = "sha256-oRPCdh/a2uX0xsHCRQNG0VxXYRjmOB0biplo4407YH8=";

  subPackages = [ "cmd/server" ];

  ldflags = [
    "-s"
    "-w"
    "-X main.Version=${finalAttrs.version}"
    "-X main.Commit=49b3bc4"
    "-X main.BuildDate=2026-12-22T17:52:30Z"
  ];

  preCheck = ''
    ${lib.optionalString stdenv.hostPlatform.isDarwin ''
      go test -run '^$' ./internal/auth/copilot ./internal/runtime/executor
    ''}
    ${lib.optionalString (!stdenv.hostPlatform.isDarwin) ''
      go test ./internal/auth/copilot ./internal/runtime/executor
    ''}
  '';

  postInstall = ''
    mv "$out/bin/server" "$out/bin/cli-proxy-api"
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    "$out/bin/cli-proxy-api" --help >/dev/null

    runHook postInstallCheck
  '';

  meta = {
    description = "OpenAI, Gemini, Claude, and Codex compatible proxy with GitHub Copilot support";
    homepage = "https://github.com/kaitranntt/CLIProxyAPIPlus";
    changelog = "https://github.com/kaitranntt/CLIProxyAPIPlus/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    maintainers = [ lib.maintainers.khaneliman ];
    mainProgram = "cli-proxy-api";
    platforms = lib.platforms.unix;
    sourceProvenance = [ lib.sourceTypes.fromSource ];
  };
})
