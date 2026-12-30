{
  lib,
  fetchPypi,
  coreutils,
  python314,
  writeShellApplication,
  ...
}:
let
  python = python314.pkgs;
  wheel =
    {
      pname,
      version,
      hash,
      dependencies,
    }:
    python.buildPythonPackage {
      inherit pname version dependencies;
      format = "wheel";
      src = fetchPypi {
        inherit version hash;
        pname = lib.replaceStrings [ "-" ] [ "_" ] pname;
        format = "wheel";
        dist = "py3";
        python = "py3";
      };
    };

  # The server requires aiounifi == 95, while nixpkgs ships a newer client.
  aiounifi = wheel {
    pname = "aiounifi";
    version = "95";
    hash = "sha256-5NAvyOuRyb1nK5Y8gRIRx6NoG4ifgu0zxaSnz3dQ52c=";
    dependencies = with python; [
      aiohttp
      orjson
      pyotp
      segno
    ];
  };
  core = wheel {
    pname = "unifi-core";
    version = "0.4.144";
    hash = "sha256-K31PRpmtX6vvSXzjvlSEg36UzfGGFQkeCgXG8R5v7Ys=";
    dependencies = with python; [
      aiohttp
      multidict
      pydantic
      pyyaml
    ];
  };
  shared = wheel {
    pname = "unifi-mcp-shared";
    version = "0.7.4";
    hash = "sha256-Pd4a4rnfgzta0XVZ2BN9NavopIHxzBF47q2qtY9MAII=";
    dependencies =
      with python;
      [
        core
        anyio
        click
        cryptography
        jsonschema
        mcp
        multidict
        omegaconf
        pydantic-settings
        pyjwt
        python-dotenv
        python-multipart
        pyyaml
        starlette
      ]
      ++ mcp.optional-dependencies.cli;
  };
  server = wheel {
    pname = "unifi-network-mcp";
    version = "0.64.1";
    hash = "sha256-tLZbEefaM3uK6Cv4FGtYo99NGIEDpOUl42ZpGwvRR+w=";
    dependencies = [
      shared
      aiounifi
      python.typing-extensions
    ];
  };
  environment = python314.withPackages (_: [ server ]);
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
