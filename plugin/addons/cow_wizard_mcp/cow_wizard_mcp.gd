@tool
extends EditorPlugin

const PORT = 6969
const VERSION = "0.1.0"
const LOG_MAX = 200

var _tcp: TCPServer
var _peers: Array[WebSocketPeer] = []
var _logs: Array[String] = []


func _enter_tree() -> void:
	_tcp = TCPServer.new()
	var err = _tcp.listen(PORT)
	if err != OK:
		push_error("CowWizardMCP: failed to bind port %d (err %d)" % [PORT, err])
		return
	set_process(true)
	_append_log("[plugin] listening on ws://localhost:%d" % PORT)
	print("CowWizardMCP: listening on ws://localhost:%d" % PORT)


func _exit_tree() -> void:
	for peer in _peers:
		peer.close()
	_peers.clear()
	if _tcp:
		_tcp.stop()
	_tcp = null


func _process(_delta: float) -> void:
	if not _tcp:
		return

	if _tcp.is_connection_available():
		var stream := _tcp.take_connection()
		var ws := WebSocketPeer.new()
		ws.accept_stream(stream)
		_peers.append(ws)
		_append_log("[plugin] peer connected")
		print("CowWizardMCP: peer connected")

	for peer in _peers.duplicate():
		peer.poll()
		var state: int = peer.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			while peer.get_available_packet_count() > 0:
				_handle_packet(peer, peer.get_packet().get_string_from_utf8())
		elif state == WebSocketPeer.STATE_CLOSED:
			_append_log("[plugin] peer disconnected")
			print("CowWizardMCP: peer disconnected")
			_peers.erase(peer)


func _handle_packet(peer: WebSocketPeer, raw: String) -> void:
	var json := JSON.new()
	if json.parse(raw) != OK:
		_send(peer, {"error": "invalid json"})
		return

	var msg: Dictionary = json.get_data()
	var cmd: String = msg.get("cmd", "")

	match cmd:
		"ping":
			_send(peer, {"status": "ok", "version": VERSION})
		"get_scene_tree":
			var root := EditorInterface.get_edited_scene_root()
			if root == null:
				_send(peer, {"error": "no scene open"})
			else:
				_send(peer, {"scene": _serialize_node(root)})
		"log":
			var text: String = msg.get("text", "")
			if text.is_empty():
				_send(peer, {"error": "missing 'text' field"})
			else:
				_append_log(text)
				_send(peer, {"status": "ok"})
		"tail_log":
			var n: int = msg.get("lines", LOG_MAX)
			_send(peer, {"logs": _logs.slice(max(0, _logs.size() - n))})
		"clear_logs":
			_logs.clear()
			_send(peer, {"status": "ok"})
		_:
			_send(peer, {"error": "unknown cmd: %s" % cmd})


func _append_log(text: String) -> void:
	var ts := Time.get_datetime_string_from_system()
	_logs.append("%s %s" % [ts, text])
	if _logs.size() > LOG_MAX:
		_logs.pop_front()


func _send(peer: WebSocketPeer, data: Dictionary) -> void:
	peer.send_text(JSON.stringify(data))
	peer.poll()


func _serialize_node(node: Node) -> Dictionary:
	var result := {
		"name": node.name,
		"type": node.get_class(),
		"path": str(node.get_path()),
		"children": []
	}
	for child in node.get_children():
		result["children"].append(_serialize_node(child))
	return result
