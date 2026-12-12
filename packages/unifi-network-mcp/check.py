"""Exercise the packaged stdio server without contacting a controller."""

import asyncio
import sys
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


async def check():
    key = Path("test-key").resolve()
    key.write_text("synthetic-key")
    key.chmod(0o600)
    server = StdioServerParameters(
        command=sys.argv[1],
        args=["127.0.0.1", "ab" * 32, str(key)],
        env={"UNIFI_ENABLED_CATEGORIES": "devices", "UNIFI_META_TOOLS_ENABLED": "true"},
    )
    async with stdio_client(server) as streams, ClientSession(*streams) as session:
        await session.initialize()
        result = await session.list_tools()
        assert not result.next_cursor
        for tool in result.tools:
            assert tool.annotations.read_only_hint, tool.name
            assert "console" not in tool.input_schema["properties"], tool.name
        names = sorted(tool.name for tool in result.tools)
        assert names == sorted(sys.argv[2:]), names


asyncio.run(asyncio.wait_for(check(), timeout=30))
