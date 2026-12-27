{
  config,
  lib,
  pkgs,
  codexPackage,
}:
let
  desktop = config.programs.codexDesktopLinux;
  manifest = "chromium/NativeMessagingHosts/com.openai.codexextension.json";
  package = pkgs.runCommand "codex-chromium" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
    # The bundled CLI links directly into the selected Desktop payload. The
    # user's CLI can instead be a gateway wrapper with no sibling resources.
    resources=$(dirname "$(readlink -f ${lib.getExe desktop.bundledCliPackage})")
    runtime="$resources/cua_node"
    scripts="$resources/plugins/openai-bundled/plugins/chrome/scripts"

    # Run the pinned installer in the sandbox. Publish only Chromium's manifest,
    # never write to other browser profiles or patch a mutable plugin cache.
    export HOME="$TMPDIR/home"
    cd "$runtime/lib"
    "$runtime/bin/node" --input-type=module -e '
      await import("@oai/browser-desktop/service");
      const { install } = await import(process.argv[1]);
      await install();
    ' "$scripts/installManifest.mjs"
    install -Dm644 "$HOME/.config/${manifest}" "$out/share/${manifest}"
    test -x "$(${lib.getExe pkgs.jaq} -r .path "$out/share/${manifest}")"
    makeWrapper "$runtime/bin/node" "$out/bin/codex-browser-doctor" \
      --add-flags "$scripts/check-native-host-manifest.js --browser chrome" \
      --set-default CODEX_CHROMIUM_NATIVE_HOST_MANIFEST_PATH ${lib.escapeShellArg "${config.xdg.configHome}/${manifest}"}
    CODEX_CHROMIUM_NATIVE_HOST_MANIFEST_PATH="$out/share/${manifest}" "$out/bin/codex-browser-doctor"

    # Desktop supplies these settings itself after first launch. Keep headless
    # CLI sessions usable before then without overriding Desktop's environment.
    makeWrapper "$runtime/bin/node_repl" "$out/libexec/node_repl" \
      --set-default CODEX_CLI_PATH ${lib.getExe codexPackage} \
      --set-default NODE_REPL_TRUSTED_CODE_PATHS "$runtime/lib/node_modules" \
      --set-default NODE_REPL_TRUSTED_SERVICES '{"browser":"@oai/browser-desktop/service"}' \
      --set-default BROWSER_USE_AVAILABLE_BACKENDS chrome
  '';
in
{
  enable =
    pkgs.stdenv.hostPlatform.isLinux && (desktop.enable or false) && config.programs.chromium.enable;
  inherit manifest package;
  server = {
    command = "${package}/libexec/node_repl";
    startup_timeout_sec = 120;
    env_vars = [
      "BROWSER_USE_ACCESS_EXECUTOR_ID"
      "BROWSER_USE_ACCESS_PIPE_PATH"
      "BROWSER_USE_ACCESS_VERIFYING_IDENTITY"
    ];
  };
}
