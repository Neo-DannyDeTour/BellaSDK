@tool
extends RefCounted

## Hardened optional legacy HTTP/REST server on 127.0.0.1 for backward compatibility
## with v2.x clients and curl/REST tooling.
## Security: strictly rejects cross-origin browser requests (Origin header) and validates
## localhost Host header + optional X-Bridge-Token.

signal http_request_received(req_id: int, method: String, path: String, headers: Dictionary, body: String)
signal security_rejected(reason: String)

const CLIENT_TIMEOUT_MS := 10000
const MAX_BODY_BYTES := 16 * 1024 * 1024

var _server: TCPServer = TCPServer.new()
var _clients: Dictionary = {} # int -> Dictionary
var _next_id: int = 1
var _port: int = 6571
var _host: String = "127.0.0.1"
var _listening: bool = false
var _listen_error: String = ""
var _required_token: String = ""


func start(port: int, host: String = "127.0.0.1", token: String = "") -> int:
	stop()
	_port = port
	_host = host
	_required_token = token.strip_edges()
	var err := _server.listen(_port, _host)
	if err != OK:
		_listening = false
		_listen_error = "Port %d bind failed (err %d)" % [_port, err]
		return err
	_listening = true
	_listen_error = ""
	return OK


func stop() -> void:
	for cid in _clients.keys():
		var peer: StreamPeerTCP = _clients[cid].get("peer")
		if peer != null:
			peer.disconnect_from_host()
	_clients.clear()
	if _server.is_listening():
		_server.stop()
	_listening = false


func set_required_token(token: String) -> void:
	_required_token = token.strip_edges()


func is_listening() -> bool:
	return _listening


func get_port() -> int:
	return _port


func get_listen_error() -> String:
	return _listen_error


func poll() -> void:
	if not _listening:
		return

	var now_ms := Time.get_ticks_msec()
	while _server.is_connection_available():
		var peer := _server.take_connection()
		if peer == null:
			continue
		peer.set_no_delay(true)
		var cid := _next_id
		_next_id += 1
		_clients[cid] = {
			"peer": peer,
			"buffer": PackedByteArray(),
			"started_ms": now_ms,
			"sent_100": false,
			"dispatched": false,
		}

	var to_remove: Array[int] = []
	for cid in _clients.keys():
		var client: Dictionary = _clients[cid]
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		var status := peer.get_status()

		if status == StreamPeerTCP.STATUS_ERROR or status == StreamPeerTCP.STATUS_NONE:
			to_remove.append(cid)
			continue

		if now_ms - int(client["started_ms"]) > CLIENT_TIMEOUT_MS:
			_write_json_and_close(peer, 408, {"ok": false, "error": "Request timeout"})
			to_remove.append(cid)
			continue

		if bool(client["dispatched"]):
			continue

		var avail := peer.get_available_bytes()
		if avail > 0:
			var chunk := peer.get_data(avail)
			if int(chunk[0]) == OK:
				var buf: PackedByteArray = client["buffer"]
				buf.append_array(chunk[1])
				if buf.size() > MAX_BODY_BYTES:
					_write_json_and_close(peer, 413, {"ok": false, "error": "Payload too large"})
					to_remove.append(cid)
					continue
				client["buffer"] = buf

		var parsed := _try_parse_http_request(client["buffer"])
		if not bool(parsed["complete"]) and bool(parsed.get("needs_100_continue", false)) and not bool(client["sent_100"]):
			peer.put_data("HTTP/1.1 100 Continue\r\n\r\n".to_utf8_buffer())
			client["sent_100"] = true
		if bool(parsed["complete"]):
			var headers: Dictionary = parsed.get("headers", {})
			# Security 1: Reject browser cross-origin requests (DNS rebinding / CSRF protection)
			if headers.has("origin"):
				security_rejected.emit("Blocked HTTP request with Origin header: %s" % String(headers["origin"]))
				_write_json_and_close(peer, 403, {"ok": false, "error": "Cross-origin browser requests are forbidden"})
				to_remove.append(cid)
				continue
			# Security 2: Validate Host header points strictly to localhost
			var host_hdr := String(headers.get("host", "")).to_lower().strip_edges()
			if not host_hdr.is_empty():
				var host_only := host_hdr.split(":")[0]
				if host_only != "127.0.0.1" and host_only != "localhost" and host_only != "[::1]":
					security_rejected.emit("Blocked HTTP request with invalid Host: %s" % host_hdr)
					_write_json_and_close(peer, 403, {"ok": false, "error": "Invalid Host header"})
					to_remove.append(cid)
					continue
			# Security 3: Validate optional auth token
			if not _required_token.is_empty():
				var tok := String(headers.get("x-bridge-token", "")).strip_edges()
				if tok.is_empty():
					var auth_hdr := String(headers.get("authorization", "")).strip_edges()
					if auth_hdr.begins_with("Bearer "):
						tok = auth_hdr.substr(7).strip_edges()
				if tok != _required_token:
					security_rejected.emit("Blocked unauthorized HTTP request")
					_write_json_and_close(peer, 401, {"ok": false, "error": "Unauthorized: missing or invalid X-Bridge-Token"})
					to_remove.append(cid)
					continue

			client["dispatched"] = true
			http_request_received.emit(cid, String(parsed["method"]), String(parsed["path"]), headers, String(parsed["body"]))

	for cid in to_remove:
		_clients.erase(cid)


func send_response(req_id: int, status_code: int, payload: Dictionary) -> void:
	if not _clients.has(req_id):
		return
	var peer: StreamPeerTCP = _clients[req_id].get("peer")
	if peer != null:
		_write_json_and_close(peer, status_code, payload)
	_clients.erase(req_id)


func _write_json_and_close(peer: StreamPeerTCP, status_code: int, payload: Dictionary) -> void:
	var reason := "OK"
	match status_code:
		400: reason = "Bad Request"
		401: reason = "Unauthorized"
		403: reason = "Forbidden"
		404: reason = "Not Found"
		408: reason = "Request Timeout"
		409: reason = "Conflict"
		413: reason = "Payload Too Large"
		500: reason = "Internal Server Error"

	var body_bytes := JSON.stringify(payload).to_utf8_buffer()
	var header := (
		"HTTP/1.1 %d %s\r\n" % [status_code, reason]
		+ "Content-Type: application/json; charset=utf-8\r\n"
		+ "Content-Length: %d\r\n" % body_bytes.size()
		+ "Connection: close\r\n\r\n"
	)
	var packet := header.to_utf8_buffer()
	packet.append_array(body_bytes)
	peer.put_data(packet)
	peer.disconnect_from_host()


func _find_header_end(buf: PackedByteArray) -> Array[int]:
	var n := buf.size()
	for i in range(n - 3):
		if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			return [i, 4]
	for i in range(n - 1):
		if buf[i] == 10 and buf[i + 1] == 10:
			return [i, 2]
	return [-1, 0]


func _try_parse_http_request(buffer: PackedByteArray) -> Dictionary:
	var found := _find_header_end(buffer)
	var header_end := found[0]
	var sep_len := found[1]
	if header_end == -1:
		return {"complete": false}

	var header_text := buffer.slice(0, header_end).get_string_from_utf8()
	var lines := header_text.split("\n")
	if lines.is_empty():
		return {"complete": false}

	var request_line := lines[0].strip_edges()
	var parts := request_line.split(" ", false)
	if parts.size() < 2:
		return {"complete": true, "method": "GET", "path": "/", "headers": {}, "body": ""}

	var method := parts[0].to_upper()
	var req_path := parts[1]
	var query_idx := req_path.find("?")
	if query_idx != -1:
		req_path = req_path.substr(0, query_idx)

	var content_length := 0
	var headers: Dictionary = {}
	for i in range(1, lines.size()):
		var line := lines[i].strip_edges()
		var colon := line.find(":")
		if colon != -1:
			var key := line.substr(0, colon).strip_edges().to_lower()
			var val := line.substr(colon + 1).strip_edges()
			headers[key] = val
			if key == "content-length" and val.is_valid_int():
				content_length = maxi(0, int(val))

	var body_start := header_end + sep_len
	if buffer.size() < body_start + content_length:
		var expect_val := String(headers.get("expect", "")).to_lower()
		return {"complete": false, "needs_100_continue": expect_val.contains("100-continue")}

	var body_bytes := buffer.slice(body_start, body_start + content_length)
	return {
		"complete": true,
		"method": method,
		"path": req_path,
		"headers": headers,
		"body": body_bytes.get_string_from_utf8(),
	}
