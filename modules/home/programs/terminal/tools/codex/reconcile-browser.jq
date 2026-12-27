.mcp_servers.node_repl as $server
| ($server.command // "") as $command
| ($command | test("^/nix/store/[a-z0-9]{32}-codex-browser-use-linux-chromium-[^/]+/bin/codex-node-repl-mcp$")) as $legacy
| if $legacy or ($command | test("^/nix/store/[a-z0-9]{32}-codex-chromium/libexec/node_repl$"))
     or ($server == null and $static.node_repl != null) then
    if $static.node_repl == null then del(.mcp_servers.node_repl)
    else
      .mcp_servers //= {}
      | .mcp_servers.node_repl = (
        $static.node_repl * (($server // {}) | del(.command))
        | if $legacy and .default_tools_approval_mode == "approve"
          then del(.default_tools_approval_mode) else . end
      )
    end
  else . end
