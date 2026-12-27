{
  lib,
  stdenv,
  fetchzip,
  autoPatchelfHook,
  makeWrapper,
  antigravity-cli,
  curl,
  openssl,
  sqlite,
  procps,
  lsof,
  which,
  tzdata,
  ...
}:

let
  version = "0.87.0";

  sources = {
    x86_64-linux = {
      url = "https://github.com/steipete/CodexBar/releases/download/v${version}/CodexBarCLI-v${version}-linux-x86_64.tar.gz";
      hash = "sha256-8sbRBzdNg8mTtYfXzj/zL7ToCPhoCqcZ40fIlY/6bDU=";
    };
    aarch64-linux = {
      url = "https://github.com/steipete/CodexBar/releases/download/v${version}/CodexBarCLI-v${version}-linux-aarch64.tar.gz";
      hash = "sha256-cPt5Xm+VUAZY3XHOrJLa1O9a7V8DQffEKzEzw9LDQ7s=";
    };
    aarch64-darwin = {
      url = "https://github.com/steipete/CodexBar/releases/download/v${version}/CodexBarCLI-v${version}-macos-arm64.tar.gz";
      hash = "sha256-sKsl+eH7kFVjj54LzTYg3ypuTbInr8MPn/rch/0ns24=";
    };
    x86_64-darwin = {
      url = "https://github.com/steipete/CodexBar/releases/download/v${version}/CodexBarCLI-v${version}-macos-x86_64.tar.gz";
      hash = "sha256-66Svyz5fc+ueEYpwDPlrrDr3BBuOxU+OpEMeilEMf8A=";
    };
  };

  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "codexbar-cli is not packaged for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "codexbar-cli";
  inherit version;

  src = fetchzip (source // { stripRoot = false; });

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    autoPatchelfHook
    makeWrapper
  ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    curl
    openssl
    sqlite
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/share/codexbar-cli $out/lib

    install -Dm0755 CodexBarCLI $out/bin/.codexbar-wrapped
    install -Dm0644 VERSION $out/share/codexbar-cli/VERSION
    cp -r CodexBar_CodexBarCore.bundle $out/share/codexbar-cli/
    ln -s ../share/codexbar-cli/CodexBar_CodexBarCore.bundle $out/bin/CodexBar_CodexBarCore.bundle
    ln -s ../share/codexbar-cli/VERSION $out/bin/VERSION

    ${lib.optionalString stdenv.hostPlatform.isLinux ''
      # 0.56.4 falls back to a /proc lookup when lsof fails on inaccessible
      # mount namespaces, so lsof only needs to resolve to a real binary.
      substitute ${./path-redirect.c.in} path-redirect.c \
        --replace-fail @ps@ ${lib.getExe' procps "ps"} \
        --replace-fail @lsof@ ${lib.getExe lsof} \
        --replace-fail @which@ ${lib.getExe which} \
        --replace-fail @tzdata@ ${tzdata}/share/zoneinfo

      $CC -Wall -Wextra -Werror -pthread -shared -fPIC path-redirect.c \
        -o $out/lib/codexbar-path-redirect.so -ldl -lcrypto

      makeWrapper $out/bin/.codexbar-wrapped $out/bin/codexbar \
        --prefix PATH : ${lib.makeBinPath [ antigravity-cli ]} \
        --set LD_PRELOAD $out/lib/codexbar-path-redirect.so
    ''}

    ${lib.optionalString (!stdenv.hostPlatform.isLinux) ''
      ln -s $out/bin/.codexbar-wrapped $out/bin/codexbar
    ''}

    runHook postInstall
  '';

  doInstallCheck = stdenv.hostPlatform.isLinux;
  installCheckPhase = lib.optionalString stdenv.hostPlatform.isLinux ''
    runHook preInstallCheck

    $CC -Wall -Wextra -Werror -pthread ${./tests/path-redirect.c} -o path-redirect-test \
      -L$out/lib -Wl,-rpath,$out/lib -l:codexbar-path-redirect.so -lssl -lcrypto
    ./path-redirect-test
    "$out/bin/codexbar" --version | grep -Fq "${version}"

    runHook postInstallCheck
  '';

  meta = {
    description = "CLI for CodexBar AI usage monitoring";
    homepage = "https://github.com/steipete/CodexBar";
    license = lib.licenses.mit;
    mainProgram = "codexbar";
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
