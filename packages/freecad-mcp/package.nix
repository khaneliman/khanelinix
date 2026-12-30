{
  lib,
  fetchFromGitHub,
  python3Packages,
  writableTmpDirAsHomeHook,
  ...
}:

python3Packages.buildPythonApplication (finalAttrs: {
  pname = "freecad-mcp";
  version = "0.1.35";

  src = fetchFromGitHub {
    owner = "neka-nat";
    repo = "freecad-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-A2iSA6ZX8TKNAX3M+8l+W3u3FtZxNnJGlhY5AxRx9us=";
  };

  pyproject = true;
  build-system = [ python3Packages.hatchling ];
  dependencies = with python3Packages; [
    mcp
    validators
  ];

  # MCP filters the subprocess environment, hiding Nix's Python dependencies.
  postPatch = ''
    substituteInPlace tests/test_tool_errors.py \
      --replace-fail 'import json' $'import json\nimport os' \
      --replace-fail 'args=[str(Path(__file__))])' \
        'args=[str(Path(__file__))], env={"PYTHONPATH": os.pathsep.join(sys.path)})'

    # Nix installs the CLI in $out/bin, outside Python's scripts directory.
    substituteInPlace tests/test_cli_discovery.py \
      --replace-fail 'sysconfig.get_path("scripts")' "'$out/bin'"
  '';

  # Headless subprocess tests write scripts under $HOME/.cache/freecad-mcp.
  nativeCheckInputs = [
    python3Packages.pytestCheckHook
    writableTmpDirAsHomeHook
  ];
  pythonImportsCheck = [ "freecad_mcp.server" ];
  # RPC tests bind loopback sockets inside the Darwin build sandbox.
  __darwinAllowLocalNetworking = true;

  postInstall = ''
    install -d "$out/share/freecad-mcp"
    cp -r addon/FreeCADMCP "$out/share/freecad-mcp/"
    install -m644 LICENSE "$out/share/freecad-mcp/LICENSE"
  '';

  postCheck = ''
    "$out/bin/freecad-mcp" --help >/dev/null
  '';

  meta = {
    description = "MCP server and FreeCAD add-on for parametric modeling";
    homepage = "https://github.com/neka-nat/freecad-mcp";
    license = lib.licenses.mit;
    mainProgram = "freecad-mcp";
    maintainers = [ lib.maintainers.khaneliman ];
    platforms = lib.platforms.unix;
  };
})
