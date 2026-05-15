import asyncio
import json
import websockets
from websockets.exceptions import ConnectionClosed

GODOT_URL = "ws://127.0.0.1:6969"

_ws = None
_lock = asyncio.Lock()


async def _connect():
    global _ws
    try:
        _ws = await websockets.connect(GODOT_URL)
    except OSError as e:
        raise RuntimeError(f"Cannot connect to Godot editor at {GODOT_URL}. Is the plugin enabled?") from e


async def send(cmd: str, **kwargs) -> dict:
    global _ws
    async with _lock:
        if _ws is None or _ws.closed:
            await _connect()
        payload = {"cmd": cmd, **kwargs}
        await _ws.send(json.dumps(payload))
        try:
            raw = await asyncio.wait_for(_ws.recv(), timeout=5.0)
        except asyncio.TimeoutError:
            raise RuntimeError(f"Godot did not respond to '{cmd}' within 5s")
        except ConnectionClosed:
            _ws = None
            raise RuntimeError("Godot connection closed unexpectedly")
        return json.loads(raw)
