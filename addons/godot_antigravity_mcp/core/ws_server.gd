@tool
extends RefCounted

## Native Godot 4 WebSocketPeer JSON-RPC 2.0 server with multi-client support,
## full-duplex push notifications, 16MB frame buffers, optional token auth,
## and sub-millisecond ping/pong latency tracking.

signal rpc_request_received(client_id: int, req_id: Variant, method: String, params: Dictionary)
signal client_connected(client_id: int, info: Dictionary)
signal client_disconnected(client_id: int, info: Dictionary)
signal auth_rejected(reason: String)

const WS_BUFFER_BYTES := 16 * 1024 * 1024
const WS_MAX_PACKETS := 256
const WS_HEARTBEAT_SEC := 10.0
const HANDSHAKE_TIMEOUT_MS := 5000

var _tcp: TCPServer = TCPServer.new()
var _peers: Dictionary = {} # int -> Dictionary
var _next_id: int = 1
var _port: int = 6572
var _host: String = "127.0.0.1"
var _listening: bool = false
var _listen_error: String = ""
var _required_token: String = ""
var _pushed_count: int = 0
var _last_rtt_ms: float = 0.0


func start(port: int, host: String = "127.0.0.1", token: String = "") -> int:
	stop()
	_port = port
	_host = host
	_required_token = token.strip_edges()
	var err := _tcp.listen(_port, _host)
	if err != OK:
		_listening = false
		_listen_error = "Port %d bind failed (err %d)" % [_port, err]
		return err
	_listening = true
	_listen_error = ""
	return OK


func stop() -> void:
	for cid in _peers.keys():
		var entry: Dictionary = _peers[cid]
		var ws: WebSocketPeer = entry["ws"]
		if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.close(1001, "Bridge shutting down")
	_peers.clear()
	if _tcp.is_listening():
		_tcp.stop()
	_listening = false


func set_required_token(token: String) -> void:
	_required_token = token.strip_edges()


func is_listening() -> bool:
	return _listening


func get_port() -> int:
	return _port


func get_listen_error() -> String:
	return _listen_error


func get_pushed_count() -> int:
	return _pushed_count


func get_last_rtt_ms() -> float:
	return _last_rtt_ms


func get_active_clients() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var now_ms := Time.get_ticks_msec()
	for cid in _peers.keys():
		var entry: Dictionary = _peers[cid]
		if not bool(entry.get("open", false)):
			continue
		if not bool(entry.get("authenticated", false)):
			continue
		var age_sec := maxi(0, int((now_ms - int(entry.get("last_seen_ms", now_ms))) / 1000))
		out.append({
			"id": cid,
			"transport": "ws",
			"client": String(entry.get("client", "mcp-ws")),
			"pid": String(entry.get("pid", "?")),
			"version": String(entry.get("version", "")),
			"age_sec": age_sec,
			"rtt_ms": float(entry.get("rtt_ms", 0.0)),
		})
	return out


func poll() -> void:
	if not _listening:
		return

	var now_ms := Time.get_ticks_msec()

	while _tcp.is_connection_available():
		var tcp_peer := _tcp.take_connection()
		if tcp_peer == null:
			continue
		var remote_host := tcp_peer.get_connected_host()
		if remote_host != "127.0.0.1" and remote_host != "::1" and not remote_host.is_empty():
			tcp_peer.disconnect_from_host()
			continue
		tcp_peer.set_no_delay(true)

		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = WS_BUFFER_BYTES
		ws.outbound_buffer_size = WS_BUFFER_BYTES
		ws.max_queued_packets = WS_MAX_PACKETS
		if "heartbeat_interval" in ws:
			ws.set("heartbeat_interval", WS_HEARTBEAT_SEC)
		var acc_err := ws.accept_stream(tcp_peer)
		if acc_err != OK:
			tcp_peer.disconnect_from_host()
			continue

		var cid := _next_id
		_next_id += 1
		_peers[cid] = {
			"id": cid,
			"ws": ws,
			"open": false,
			"authenticated": false,
			"announced": false,
			"connected_ms": now_ms,
			"last_seen_ms": now_ms,
			"client": "ws-client-%d" % cid,
			"pid": "?",
			"version": "",
			"rtt_ms": 0.0,
		}

	var to_remove: Array[int] = []
	for cid in _peers.keys():
		var entry: Dictionary = _peers[cid]
		var ws: WebSocketPeer = entry["ws"]
		ws.poll()
		var state := ws.get_ready_state()

		match state:
			WebSocketPeer.STATE_CONNECTING:
				if now_ms - int(entry["connected_ms"]) > HANDSHAKE_TIMEOUT_MS:
					ws.close(1008, "Handshake timeout")
					to_remove.append(cid)
			WebSocketPeer.STATE_OPEN:
				if not bool(entry["open"]):
					entry["open"] = true
					entry["last_seen_ms"] = now_ms
					if _required_token.is_empty():
						ws.close(4001, "Unauthorized: bridge auth token is not configured")
						auth_rejected.emit("Rejected WS client: bridge auth token is empty")
						to_remove.append(cid)
						continue
					# Check query token on initial connection
					var req_url := ws.get_requested_url()
					var query_tok := _extract_query_token(req_url)
					if not query_tok.is_empty() and query_tok == _required_token:
						entry["authenticated"] = true
					if bool(entry["authenticated"]):
						entry["announced"] = true
						client_connected.emit(cid, entry.duplicate())
				elif not bool(entry["authenticated"]) and (now_ms - int(entry["connected_ms"]) > HANDSHAKE_TIMEOUT_MS):
					ws.close(4001, "Authentication timeout")
					auth_rejected.emit("Auth timeout")
					to_remove.append(cid)
					continue

				while ws.get_available_packet_count() > 0:
					if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
						break
					var raw_bytes := ws.get_packet()
					if ws.get_packet_error() != OK:
						continue
					entry["last_seen_ms"] = now_ms
					_handle_packet(cid, entry, raw_bytes.get_string_from_utf8())
			WebSocketPeer.STATE_CLOSING:
				pass
			WebSocketPeer.STATE_CLOSED:
				if bool(entry.get("announced", false)):
					client_disconnected.emit(cid, entry.duplicate())
				to_remove.append(cid)

	for cid in to_remove:
		_peers.erase(cid)


func send_response(client_id: int, req_id: Variant, result: Dictionary, is_error: bool = false, error_code: int = -32000) -> void:
	if not _peers.has(client_id):
		return
	var entry: Dictionary = _peers[client_id]
	var ws: WebSocketPeer = entry["ws"]
	if ws == null or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var envelope: Dictionary
	if is_error:
		envelope = {
			"jsonrpc": "2.0",
			"id": req_id,
			"error": {
				"code": error_code,
				"message": String(result.get("error", "Bridge error")),
				"data": result,
			},
		}
	else:
		envelope = {
			"jsonrpc": "2.0",
			"id": req_id,
			"result": result,
		}
	ws.send_text(JSON.stringify(envelope))
	# Immediately flush outbound frame so unfocused Editor low-processor mode never stalls RPC replies
	ws.poll()


func broadcast_notification(event_name: String, params: Dictionary) -> int:
	if _peers.is_empty():
		return 0
	var payload := JSON.stringify({
		"jsonrpc": "2.0",
		"method": event_name,
		"params": params,
	})
	var sent := 0
	for cid in _peers.keys():
		var entry: Dictionary = _peers[cid]
		if not bool(entry.get("open", false)):
			continue
		if not bool(entry.get("authenticated", false)):
			continue
		var ws: WebSocketPeer = entry["ws"]
		if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			if ws.send_text(payload) == OK:
				ws.poll()
				sent += 1
	if sent > 0:
		_pushed_count += 1
	return sent


func _handle_packet(cid: int, entry: Dictionary, text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var msg := parsed as Dictionary
	var method := String(msg.get("method", "")).strip_edges()
	var req_id: Variant = msg.get("id", null)
	var params: Dictionary = msg.get("params", {}) if msg.get("params") is Dictionary else {}

	if method == "bridge.hello":
		var tok := String(params.get("token", "")).strip_edges()
		if not bool(entry["authenticated"]):
			if _required_token.is_empty() or tok != _required_token:
				send_response(cid, req_id, {"ok": false, "error": "Unauthorized: invalid auth token"}, true, -32001)
				var ws: WebSocketPeer = entry["ws"]
				ws.close(4001, "Unauthorized")
				auth_rejected.emit("Invalid token from %s" % String(params.get("client", "unknown")))
				return
			entry["authenticated"] = true

		var c_name := String(params.get("client", "")).strip_edges()
		if not c_name.is_empty():
			entry["client"] = c_name
		var pid_v: Variant = params.get("pid", "")
		if pid_v is int or pid_v is float:
			entry["pid"] = str(int(pid_v))
		elif not String(pid_v).strip_edges().is_empty():
			entry["pid"] = String(pid_v).strip_edges()
		entry["version"] = String(params.get("version", "")).strip_edges()

		if not bool(entry["announced"]):
			entry["announced"] = true
			client_connected.emit(cid, entry.duplicate())
		if req_id != null:
			rpc_request_received.emit(cid, req_id, "bridge.hello", params)
		return

	if not bool(entry["authenticated"]):
		if req_id != null:
			send_response(cid, req_id, {"ok": false, "error": "Unauthorized: send bridge.hello with valid token first"}, true, -32001)
		return

	if method == "bridge.ping":
		var client_ts := float(params.get("client_ts_ms", 0.0))
		if params.has("last_rtt_ms"):
			var rtt := maxf(0.0, float(params.get("last_rtt_ms", 0.0)))
			entry["rtt_ms"] = rtt
			_last_rtt_ms = rtt
		if req_id != null:
			send_response(cid, req_id, {
				"ok": true,
				"pong": true,
				"client_ts_ms": client_ts,
				"server_ticks_ms": Time.get_ticks_msec(),
			})
		return

	if method.is_empty():
		return

	rpc_request_received.emit(cid, req_id, method, params)


func _extract_query_token(url: String) -> String:
	var q_idx := url.find("?")
	if q_idx == -1:
		return ""
	var query := url.substr(q_idx + 1)
	for pair in query.split("&", false):
		var kv := pair.split("=", true, 1)
		if kv.size() == 2 and kv[0] == "token":
			return kv[1].uri_decode()
	return ""
