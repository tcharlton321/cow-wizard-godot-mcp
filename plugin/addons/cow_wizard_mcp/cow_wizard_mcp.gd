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

		"get_node_properties":
			var path: String = msg.get("path", "")
			var node := _get_node(path)
			if node == null:
				_send(peer, {"error": "node not found: %s" % path})
			else:
				_send(peer, {"path": path, "type": node.get_class(), "properties": _get_properties(node)})

		"set_property":
			var path: String = msg.get("path", "")
			var property: String = msg.get("property", "")
			var value = msg.get("value")
			var node := _get_node(path)
			if node == null:
				_send(peer, {"error": "node not found: %s" % path})
			elif property.is_empty():
				_send(peer, {"error": "missing 'property'"})
			else:
				var coerced = _coerce(node, property, value)
				var old_value = node.get(property)
				var ur := get_undo_redo()
				ur.create_action("Set %s.%s" % [node.name, property])
				ur.add_do_property(node, property, coerced)
				ur.add_undo_property(node, property, old_value)
				ur.commit_action()
				_send(peer, {"status": "ok", "property": property, "value": _variant_to_json(node.get(property))})

		"add_node":
			var parent_path: String = msg.get("parent_path", "")
			var type: String = msg.get("type", "Node")
			var node_name: String = msg.get("name", type)
			var root := EditorInterface.get_edited_scene_root()
			if root == null:
				_send(peer, {"error": "no scene open"})
			else:
				var parent := _get_node(parent_path) if not parent_path.is_empty() else root
				if parent == null:
					_send(peer, {"error": "parent not found: %s" % parent_path})
				else:
					var new_node: Node = ClassDB.instantiate(type)
					if new_node == null:
						_send(peer, {"error": "unknown type: %s" % type})
					else:
						new_node.name = node_name
						var ur := get_undo_redo()
						ur.create_action("Add %s '%s'" % [type, node_name])
						ur.add_do_method(parent, "add_child", new_node, true)
						ur.add_do_method(new_node, "set_owner", root)
						ur.add_undo_method(parent, "remove_child", new_node)
						ur.commit_action()
						_send(peer, {"status": "ok", "path": str(new_node.get_path())})

		"remove_node":
			var path: String = msg.get("path", "")
			var node := _get_node(path)
			if node == null:
				_send(peer, {"error": "node not found: %s" % path})
			elif node == EditorInterface.get_edited_scene_root():
				_send(peer, {"error": "cannot remove scene root"})
			else:
				var parent := node.get_parent()
				var ur := get_undo_redo()
				ur.create_action("Remove '%s'" % node.name)
				ur.add_do_method(parent, "remove_child", node)
				ur.add_undo_method(parent, "add_child", node, true)
				ur.add_undo_method(node, "set_owner", EditorInterface.get_edited_scene_root())
				ur.commit_action()
				_send(peer, {"status": "ok"})

		"select_node":
			var path: String = msg.get("path", "")
			var node := _get_node(path)
			if node == null:
				_send(peer, {"error": "node not found: %s" % path})
			else:
				EditorInterface.get_selection().clear()
				EditorInterface.get_selection().add_node(node)
				_send(peer, {"status": "ok"})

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


func _get_node(path: String) -> Node:
	if path.is_empty():
		return EditorInterface.get_edited_scene_root()
	return get_tree().root.get_node_or_null(path)


func _get_properties(node: Node) -> Dictionary:
	var result := {}
	for prop in node.get_property_list():
		var usage: int = prop.get("usage", 0)
		if usage & PROPERTY_USAGE_STORAGE == 0:
			continue
		var pname: String = prop.name
		var val = node.get(pname)
		if val != null:
			result[pname] = _variant_to_json(val)
	return result


func _coerce(node: Node, property: String, value) -> Variant:
	var current = node.get(property)
	if current == null or value == null:
		return value
	match typeof(current):
		TYPE_VECTOR2:
			if value is Dictionary:
				return Vector2(value.get("x", 0.0), value.get("y", 0.0))
		TYPE_VECTOR2I:
			if value is Dictionary:
				return Vector2i(int(value.get("x", 0)), int(value.get("y", 0)))
		TYPE_VECTOR3:
			if value is Dictionary:
				return Vector3(value.get("x", 0.0), value.get("y", 0.0), value.get("z", 0.0))
		TYPE_VECTOR3I:
			if value is Dictionary:
				return Vector3i(int(value.get("x", 0)), int(value.get("y", 0)), int(value.get("z", 0)))
		TYPE_COLOR:
			if value is Dictionary:
				return Color(value.get("r", 0.0), value.get("g", 0.0), value.get("b", 0.0), value.get("a", 1.0))
			elif value is String:
				return Color(value)
		TYPE_RECT2:
			if value is Dictionary:
				return Rect2(value.get("x", 0.0), value.get("y", 0.0), value.get("w", 0.0), value.get("h", 0.0))
		TYPE_RECT2I:
			if value is Dictionary:
				return Rect2i(int(value.get("x", 0)), int(value.get("y", 0)), int(value.get("w", 0)), int(value.get("h", 0)))
		TYPE_NODE_PATH:
			if value is String:
				return NodePath(value)
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return float(value)
	return value


func _variant_to_json(value) -> Variant:
	match typeof(value):
		TYPE_VECTOR2:
			return {"x": value.x, "y": value.y}
		TYPE_VECTOR2I:
			return {"x": value.x, "y": value.y}
		TYPE_VECTOR3:
			return {"x": value.x, "y": value.y, "z": value.z}
		TYPE_VECTOR3I:
			return {"x": value.x, "y": value.y, "z": value.z}
		TYPE_COLOR:
			return {"r": value.r, "g": value.g, "b": value.b, "a": value.a}
		TYPE_RECT2:
			return {"x": value.position.x, "y": value.position.y, "w": value.size.x, "h": value.size.y}
		TYPE_RECT2I:
			return {"x": value.position.x, "y": value.position.y, "w": value.size.x, "h": value.size.y}
		TYPE_NODE_PATH:
			return str(value)
		TYPE_OBJECT:
			return str(value)
		TYPE_ARRAY:
			var arr := []
			for item in value:
				arr.append(_variant_to_json(item))
			return arr
		TYPE_DICTIONARY:
			var d := {}
			for k in value:
				d[k] = _variant_to_json(value[k])
			return d
	return value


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
