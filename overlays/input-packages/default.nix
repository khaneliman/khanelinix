{ inputs }:
final: _prev:
let
  inherit (final.stdenv.hostPlatform) system;
in
{
  #          ╭──────────────────────────────────────────────────────────╮
  #          │                       LLM programs                       │
  #          ╰──────────────────────────────────────────────────────────╯
  inherit (inputs.llm-agents.packages.${system})
    agentsview
    antigravity-cli
    ccusage
    claude-code
    code-review-graph
    git-surgeon
    rtk
    semble
    toon
    tuicr
    workmux
    zat
    ;

  # llm-agents instantiates nixpkgs without khanelinix overlays, so on Darwin
  # ck pulls an unpatched onnxruntime -> microsoft-gsl that fails under Clang 23.
  # Drop once overlays/microsoft-gsl is no longer needed.
  ck =
    if final.stdenv.hostPlatform.isDarwin then
      inputs.llm-agents.packages.${system}.ck.override { inherit (final) onnxruntime; }
    else
      inputs.llm-agents.packages.${system}.ck;

  # llm-agents instantiates nixpkgs without khanelinix overlays and bun2nix's
  # easyOverlay captures bun2nix's own perSystem cacheEntryCreator, so on
  # Darwin hunk pulls an unpatched zig_0_15 that fails under Clang 23.
  # Drop once overlays/zig is no longer needed.
  hunk =
    if final.stdenv.hostPlatform.isDarwin then
      let
        bun2nixSrc = inputs.llm-agents.inputs.bun2nix;
        bun2nixFlake =
          inputs.flake-parts.lib.mkFlake
            {
              inputs = bun2nixSrc.inputs // {
                self = bun2nixSrc // bun2nixFlake;
              };
            }
            {
              systems = [ system ];
              imports = [
                "${bun2nixSrc}/nix/cargo-toml.nix"
                "${bun2nixSrc}/nix/bun2nix.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/build-package.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/bun-with-node.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/cache-entry-creator.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/extract-package.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/override-package.nix"
                "${bun2nixSrc}/nix/fetch-bun-deps/patched-dependencies-to-overrides.nix"
                "${bun2nixSrc}/nix/mk-derivation.nix"
                "${bun2nixSrc}/nix/mk-derivation/bun2nix-no-op.nix"
                "${bun2nixSrc}/nix/mk-derivation/hook.nix"
                "${bun2nixSrc}/nix/write-bun-application.nix"
                "${bun2nixSrc}/nix/write-bun-script-bin.nix"
                { perSystem._module.args.pkgs = final; }
              ];
            };
      in
      inputs.llm-agents.packages.${system}.hunk.override {
        bun2nixLib = bun2nixFlake.packages.${system}.bun2nix;
      }
    else
      inputs.llm-agents.packages.${system}.hunk;

  # Darwin's sandbox crashes the binary's version check, although it runs
  # outside the sandbox. Keep Linux's install check enabled.
  opencode = inputs.llm-agents.packages.${system}.opencode.overrideAttrs (_old: {
    doInstallCheck = !final.stdenv.hostPlatform.isDarwin;
  });

  # Treat an enabled V1 feature with V2 disabled as an explicit protocol
  # choice. Otherwise Sol's model-catalog metadata silently promotes sessions
  # back to V2 and sends encrypted child prompts through the OAuth gateway.
  #
  # User-owned agent files may select configured providers. Project agents
  # retain the parent provider and authority boundary.
  codex =
    (inputs.llm-agents.packages.${system}.codex.override (old: {
      # openssl-sys links aws-lc through its OpenSSL-compatible openssl.pc and
      # cannot bind prefixed symbols. nixpkgs now prefixes symbols and ships
      # the shim only on request. Drop this once llm-agents sets both itself.
      aws-lc = old.aws-lc.override {
        withOpenSSLShim = true;
        symbolPrefix = null;
      };
    })).overrideAttrs
      (old: {
        patches = (old.patches or [ ]) ++ [
          ./patches/codex-force-multi-agent-v1.patch
          ./patches/codex-user-agent-provider.patch
          ./patches/codex-read-only-roles.patch
        ];
      });

  claude-desktop =
    let
      package = inputs.llm-agents.packages.${system}.claude-desktop;
    in
    # Chromium cannot infer Secret Service from wlroots desktop names and falls
    # back to plaintext basic_text storage despite an unlocked GNOME Keyring.
    if final.stdenv.hostPlatform.isLinux then
      package.override { commandLineArgs = "--password-store=gnome-libsecret"; }
    else
      package;

  github-copilot-cli = inputs.llm-agents.packages.${system}.copilot-cli.overrideAttrs (
    old:
    final.lib.optionalAttrs final.stdenv.hostPlatform.isDarwin {
      # The bundled Node binary probes a system OpenSSL file denied by the sandbox.
      preVersionCheck = (old.preVersionCheck or "") + ''
        export OPENSSL_CONF=/dev/null
      '';
      versionCheckKeepEnvironment = (old.versionCheckKeepEnvironment or [ ]) ++ [ "OPENSSL_CONF" ];
    }
  );
  pi-coding-agent = inputs.llm-agents.packages.${system}.pi;
}
