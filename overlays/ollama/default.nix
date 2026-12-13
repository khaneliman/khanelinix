_: _final: prev:
# nixpkgs builds Ollama without its MLX engine. The engine's Metal kernels need
# Apple's Metal compiler, which a Nix build cannot run, so MLX models fail to
# load. The official release ships them compiled. Its version does not follow
# nixpkgs; bump version and hash together.
prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isDarwin && prev.stdenv.hostPlatform.isAarch64) {
  ollama = prev.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "ollama";
    version = "0.40.21";

    src = prev.fetchurl {
      url = "https://github.com/ollama/ollama/releases/download/v${finalAttrs.version}/ollama-darwin.tgz";
      hash = "sha256-9us3Qvr6btm/4zfdy4BHpPw2m7dfTrQJd2FiThnAEqw=";
    };

    dontUnpack = true;
    # The release is signed; stripping would invalidate the signatures.
    dontFixup = true;

    # Ollama looks for its libraries beside the resolved binary.
    installPhase = ''
      runHook preInstall

      mkdir -p $out/bin $out/libexec/ollama
      tar -xzf $src -C $out/libexec/ollama
      ln -s ../libexec/ollama/ollama $out/bin/ollama

      runHook postInstall
    '';

    meta = {
      inherit (prev.ollama.meta) description homepage license;
      mainProgram = "ollama";
      platforms = [ "aarch64-darwin" ];
      sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
    };
  });
}
