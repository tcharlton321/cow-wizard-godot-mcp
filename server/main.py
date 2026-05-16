from mcp.server.fastmcp import FastMCP
from typing import Any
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
async def get_node_properties(node_path: str) -> dict:
    """Get all serializable properties of a node.

    Args:
        node_path: Absolute node path, e.g. /root/MyScene/Player
    """
    return await godot.send("get_node_properties", path=node_path)


@mcp.tool()
async def set_node_property(node_path: str, property: str, value: Any) -> dict:
    """Set a property on a node. Supports Godot types via dict notation:
    - Vector2: {"x": 0, "y": 0}
    - Vector3: {"x": 0, "y": 0, "z": 0}
    - Color: {"r": 1, "g": 0, "b": 0, "a": 1} or "#ff0000"
    - Rect2: {"x": 0, "y": 0, "w": 100, "h": 100}
    - Scalars, strings, bools: plain values

    Changes are undoable in the Godot editor (Ctrl+Z).

    Args:
        node_path: Absolute node path, e.g. /root/MyScene/Player
        property: Property name, e.g. position, scale, visible, text
        value: New value
    """
    return await godot.send("set_property", path=node_path, property=property, value=value)


@mcp.tool()
async def add_node(parent_path: str, type: str, name: str) -> dict:
    """Add a new node as a child of an existing node.

    Args:
        parent_path: Absolute path of parent node, e.g. /root/MyScene
        type: Godot class name, e.g. Node2D, Sprite2D, Label, CollisionShape2D
        name: Name for the new node
    """
    return await godot.send("add_node", parent_path=parent_path, type=type, name=name)


@mcp.tool()
async def remove_node(node_path: str) -> dict:
    """Remove a node from the scene. Undoable in editor.

    Args:
        node_path: Absolute node path, e.g. /root/MyScene/OldNode
    """
    return await godot.send("remove_node", path=node_path)


@mcp.tool()
async def select_node(node_path: str) -> dict:
    """Select a node in the Godot editor (highlights it in the scene tree and inspector).

    Args:
        node_path: Absolute node path, e.g. /root/MyScene/Player
    """
    return await godot.send("select_node", path=node_path)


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
