from mcp.server.fastmcp import FastMCP
import godot_client as godot

mcp = FastMCP("cow-wizard-godot-mcp")


@mcp.tool()
async def ping() -> dict:
    """Check if Godot editor is reachable."""
    return await godot.send("ping")


@mcp.tool()
async def get_scene_tree() -> dict:
    """Get the scene tree of the currently open scene in Godot editor."""
    return await godot.send("get_scene_tree")


@mcp.tool()
async def tail_log(lines: int = 200) -> dict:
    """Get the Godot log buffer tail. Returns last N lines (default 200)."""
    return await godot.send("tail_log", lines=lines)


@mcp.tool()
async def clear_logs() -> dict:
    """Clear the Godot log buffer."""
    return await godot.send("clear_logs")


if __name__ == "__main__":
    mcp.run()
