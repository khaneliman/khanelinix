{
  lib,
  inputs,
  callPackage,
  coreutils,
  python314,
  writeShellApplication,
  ...
}:
let
  inherit (inputs.hermes-agent.inputs) uv2nix pyproject-nix pyproject-build-systems;
  workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
  pythonSet = (callPackage pyproject-nix.build.packages { python = python314; }).overrideScope (
    lib.composeManyExtensions [
      pyproject-build-systems.overlays.wheel
      (workspace.mkPyprojectOverlay { sourcePreference = "wheel"; })
    ]
  );
  environment = pythonSet.mkVirtualEnv "unifi-network-mcp-env" workspace.deps.default;
  tools = [
    "unifi_list_networks"
    "unifi_lookup_by_ip"
    "unifi_list_firewall_zones"
    "unifi_list_firewall_policies"
    "unifi_get_mdns_settings"
  ];
in
writeShellApplication {
  name = "unifi-network-mcp";
  # Do not inherit another controller, login, settings file or tool policy.
  text = ''
    exec ${coreutils}/bin/env -i \
      HOME=${environment} \
      UNIFI_NETWORK_HOST="''${1:?missing controller host}" \
      UNIFI_NETWORK_SSL_FINGERPRINT="''${2:?missing certificate fingerprint}" \
      UNIFI_NETWORK_API_KEY_FILE="''${3:?missing API key file}" \
      UNIFI_NETWORK_VERIFY_SSL=true \
      UNIFI_NETWORK_WEBSOCKET_ENABLED=false \
      UNIFI_MCP_HTTP_ENABLED=false \
      UNIFI_DEFER_CONTROLLER_INIT=true \
      UNIFI_TOOL_REGISTRATION_MODE=eager \
      UNIFI_META_TOOLS_ENABLED=false \
      UNIFI_ENABLED_TOOLS=${lib.concatStringsSep "," tools} \
      ${environment}/bin/unifi-network-mcp
  '';

  derivationArgs.postCheck = ''
    ${environment}/bin/python -I -B ${./check.py} "$target" ${lib.escapeShellArgs tools}
  '';

  meta = {
    description = "UniFi Network MCP server with a read-only network inspection tool set";
    homepage = "https://github.com/sirkirby/unifi-mcp";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
  };
}
