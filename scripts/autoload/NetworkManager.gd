extends Node

const DEFAULT_PORT: int = 7777
const DISCOVERY_PORT: int = 7778
const MAX_PLAYERS: int = 4

enum NetRole {
	OFFLINE = 0,
	HOST = 1,
	CLIENT = 2,
}

var role: NetRole = NetRole.OFFLINE
var lobby_state: Dictionary = {}
var discovered_servers: Dictionary = {}  # key: "ip:port" -> { name, ip, port, players, max_players, theme, in_game, last_seen }

var _host_port: int = DEFAULT_PORT
var _in_game: bool = false
var _broadcaster: PacketPeerUDP = null
var _listener: PacketPeerUDP = null
var _broadcast_timer: float = 0.0
var _local_player_name: String = "BOMBER"

# Signals for UI & Arena
signal lobby_updated(state: Dictionary)
signal chat_received(sender: String, slot: int, text: String)
signal connection_succeeded()
signal connection_failed_err(reason: String)
signal server_disconnected_err()
signal lan_servers_updated(servers: Array)
signal match_start_requested(config: Dictionary)
signal return_to_lobby_requested()

# In-game signals bridged from RPCs
signal client_input_received(peer_id: int, move_dir: Vector2i, bomb_seq: int)
signal state_snapshot_received(snapshot: Dictionary)
signal game_event_received(event_type: String, payload: Dictionary)


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	close_network()


func _process(delta: float) -> void:
	# Host LAN broadcast beacon
	if role == NetRole.HOST and _broadcaster != null:
		_broadcast_timer -= delta
		if _broadcast_timer <= 0.0:
			_broadcast_timer = 1.0
			_send_lan_beacon()

	# Client LAN discovery listener
	if _listener != null:
		var changed := false
		while _listener.get_available_packet_count() > 0:
			var pkt := _listener.get_packet()
			var sender_ip := _listener.get_packet_ip()
			var txt := pkt.get_string_from_utf8()
			var parsed = JSON.parse_string(txt)
			if parsed is Dictionary and parsed.get("game", "") == "bomb-runner":
				var port: int = int(parsed.get("port", DEFAULT_PORT))
				var key := "%s:%d" % [sender_ip, port]
				parsed["ip"] = sender_ip
				parsed["last_seen"] = Time.get_ticks_msec()
				discovered_servers[key] = parsed
				changed = true

		# Prune stale LAN entries (> 4s old)
		var now_ms := Time.get_ticks_msec()
		for k in discovered_servers.keys().duplicate():
			if now_ms - int(discovered_servers[k].get("last_seen", 0)) > 4000:
				discovered_servers.erase(k)
				changed = true

		if changed:
			lan_servers_updated.emit(discovered_servers.values())


func is_online() -> bool:
	return role != NetRole.OFFLINE


func is_host() -> bool:
	return role == NetRole.HOST


func is_client() -> bool:
	return role == NetRole.CLIENT


func get_local_peer_id() -> int:
	if not is_online() or multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func get_local_slot() -> int:
	var my_id := get_local_peer_id()
	var slots: Array = lobby_state.get("slots", [])
	for s in slots:
		if s.get("type", "") == "human" and int(s.get("peer_id", -1)) == my_id:
			return int(s.get("slot", 0))
	return -1


func get_lan_ips() -> Array[String]:
	var ips: Array[String] = []
	for addr in IP.get_local_addresses():
		if addr.contains(".") and not addr.begins_with("127.") and not addr.begins_with("169.254."):
			ips.append(addr)
	if ips.is_empty():
		ips.append("127.0.0.1")
	return ips


# ---------------------------------------------------------------------------
# LAN Discovery
# ---------------------------------------------------------------------------
func start_lan_discovery() -> void:
	stop_lan_discovery()
	discovered_servers.clear()
	_listener = PacketPeerUDP.new()
	var err := _listener.bind(DISCOVERY_PORT)
	if err != OK:
		# Port may already be in use by another local instance; silently allow manual IP join
		_listener = null


func stop_lan_discovery() -> void:
	if _listener != null:
		_listener.close()
		_listener = null
	discovered_servers.clear()


func _start_lan_broadcaster() -> void:
	_stop_lan_broadcaster()
	_broadcaster = PacketPeerUDP.new()
	_broadcaster.set_broadcast_enabled(true)
	_broadcaster.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	_broadcast_timer = 0.1


func _stop_lan_broadcaster() -> void:
	if _broadcaster != null:
		_broadcaster.close()
		_broadcaster = null


func _send_lan_beacon() -> void:
	if _broadcaster == null:
		return
	var human_count := 0
	for s in lobby_state.get("slots", []):
		if s.get("type", "") == "human":
			human_count += 1
	var payload := {
		"game": "bomb-runner",
		"host_name": lobby_state.get("host_name", "HOST"),
		"port": _host_port,
		"players": human_count,
		"max_players": MAX_PLAYERS,
		"theme": lobby_state.get("theme", "classic"),
		"in_game": _in_game,
	}
	_broadcaster.put_packet(JSON.stringify(payload).to_utf8_buffer())


# ---------------------------------------------------------------------------
# Host / Join / Disconnect
# ---------------------------------------------------------------------------
func host_game(port: int, host_name: String) -> Error:
	close_network()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = peer
	role = NetRole.HOST
	_host_port = port
	_in_game = false
	_local_player_name = host_name.strip_edges().to_upper().left(10)
	if _local_player_name.is_empty():
		_local_player_name = "HOST"

	lobby_state = {
		"host_name": _local_player_name,
		"port": port,
		"theme": "classic",
		"wins_needed": 3,
		"round_time": 120,
		"skulls_enabled": true,
		"bot_difficulty": GameConfig.BotDifficulty.NORMAL,
		"slots": [
			{"slot": 0, "type": "human", "name": _local_player_name, "peer_id": 1, "ready": true, "control": 0},
			{"slot": 1, "type": "open", "name": "OPEN SLOT", "peer_id": 0, "ready": false, "control": -1},
			{"slot": 2, "type": "bot", "name": "BOT RED", "peer_id": 0, "ready": true, "control": -1},
			{"slot": 3, "type": "bot", "name": "BOT BLUE", "peer_id": 0, "ready": true, "control": -1},
		],
	}

	_start_lan_broadcaster()
	lobby_updated.emit(lobby_state)
	return OK


func join_game(ip: String, port: int, pname: String) -> Error:
	close_network()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		return err

	multiplayer.multiplayer_peer = peer
	role = NetRole.CLIENT
	_in_game = false
	_local_player_name = pname.strip_edges().to_upper().left(10)
	if _local_player_name.is_empty():
		_local_player_name = "PLAYER"
	return OK


func close_network() -> void:
	_stop_lan_broadcaster()
	stop_lan_discovery()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	role = NetRole.OFFLINE
	_in_game = false
	lobby_state = {}


# ---------------------------------------------------------------------------
# MultiplayerPeer callbacks
# ---------------------------------------------------------------------------
func _on_peer_connected(_id: int) -> void:
	# Wait for peer to call rpc_register_player
	pass


func _on_peer_disconnected(id: int) -> void:
	if not is_host():
		return
	var slots: Array = lobby_state.get("slots", [])
	for s in slots:
		if s.get("type", "") == "human" and int(s.get("peer_id", 0)) == id:
			var old_name: String = str(s.get("name", "PLAYER"))
			s["type"] = "open"
			s["name"] = "OPEN SLOT"
			s["peer_id"] = 0
			s["ready"] = false
			rpc("rpc_receive_chat", "SYSTEM", -1, "%s LEFT THE GAME" % old_name)
			if _in_game:
				broadcast_game_event("peer_left", {"slot": int(s["slot"]), "name": old_name})
			break
	_sync_lobby_to_all()


func _on_connected_to_server() -> void:
	connection_succeeded.emit()
	rpc_id(1, "rpc_register_player", _local_player_name)


func _on_connection_failed() -> void:
	close_network()
	connection_failed_err.emit("COULD NOT CONNECT TO HOST")


func _on_server_disconnected() -> void:
	close_network()
	server_disconnected_err.emit()


# ---------------------------------------------------------------------------
# Host Lobby Controls
# ---------------------------------------------------------------------------
func host_cycle_slot(slot_idx: int) -> void:
	if not is_host() or slot_idx <= 0 or slot_idx >= MAX_PLAYERS:
		return
	var s: Dictionary = lobby_state["slots"][slot_idx]
	if s["type"] == "human":
		# Kick human? Better: only cycle non-human slots
		return
	match s["type"]:
		"open":
			s["type"] = "bot"
			s["name"] = "BOT " + GameConfig.PLAYER_DEFAULT_NAMES[slot_idx]
			s["ready"] = true
		"bot":
			s["type"] = "off"
			s["name"] = "CLOSED"
			s["ready"] = true
		_:
			s["type"] = "open"
			s["name"] = "OPEN SLOT"
			s["ready"] = false
	_sync_lobby_to_all()


func host_update_setting(key: String, value) -> void:
	if not is_host():
		return
	lobby_state[key] = value
	_sync_lobby_to_all()


func host_start_match() -> bool:
	if not is_host():
		return false
	# Count active combatants (humans + bots)
	var active := 0
	var final_slots: Array = []
	for s in lobby_state["slots"]:
		var copy: Dictionary = s.duplicate(true)
		if copy["type"] == "open":
			copy["type"] = "off"
		if copy["type"] == "human" or copy["type"] == "bot":
			active += 1
		final_slots.append(copy)
	if active < 2:
		return false

	_in_game = true
	var cfg := {
		"mode": GameConfig.GameMode.NET_BATTLE,
		"theme": lobby_state["theme"],
		"wins_needed": lobby_state["wins_needed"],
		"round_time": lobby_state["round_time"],
		"skulls_enabled": lobby_state["skulls_enabled"],
		"bot_difficulty": lobby_state["bot_difficulty"],
		"arcade_stage": 1,
		"slots": final_slots,
	}
	rpc("rpc_start_match", cfg)
	return true


func host_return_to_lobby() -> void:
	if not is_host():
		return
	_in_game = false
	rpc("rpc_return_to_lobby")
	_sync_lobby_to_all()


func _sync_lobby_to_all() -> void:
	if not is_host():
		return
	rpc("rpc_sync_lobby", lobby_state)


# ---------------------------------------------------------------------------
# Lobby RPCs
# ---------------------------------------------------------------------------
@rpc("any_peer", "reliable")
func rpc_register_player(pname: String) -> void:
	if not is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if _in_game:
		multiplayer.multiplayer_peer.disconnect_peer(sender)
		return
	var clean := pname.strip_edges().to_upper().left(10)
	if clean.is_empty():
		clean = "PLAYER"

	var slots: Array = lobby_state["slots"]
	var assigned := -1
	# First try an "open" slot, then replace a "bot" slot if needed
	for target_type in ["open", "bot", "off"]:
		for s in slots:
			if s["type"] == target_type:
				s["type"] = "human"
				s["name"] = clean
				s["peer_id"] = sender
				s["ready"] = false
				assigned = int(s["slot"])
				break
		if assigned >= 0:
			break

	if assigned < 0:
		multiplayer.multiplayer_peer.disconnect_peer(sender)
		return

	_sync_lobby_to_all()
	rpc("rpc_receive_chat", "SYSTEM", -1, "%s JOINED SLOT %d" % [clean, assigned + 1])


@rpc("any_peer", "call_local", "reliable")
func rpc_toggle_ready() -> void:
	if not is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	for s in lobby_state.get("slots", []):
		if s["type"] == "human" and int(s["peer_id"]) == sender:
			s["ready"] = not bool(s["ready"])
			break
	_sync_lobby_to_all()


@rpc("any_peer", "call_local", "reliable")
func rpc_send_chat(text: String) -> void:
	if not is_host():
		return
	var clean := text.strip_edges().left(60)
	if clean.is_empty():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var sender_name := "PLAYER"
	var slot_idx := 0
	for s in lobby_state.get("slots", []):
		if s["type"] == "human" and int(s["peer_id"]) == sender:
			sender_name = str(s["name"])
			slot_idx = int(s["slot"])
			break
	rpc("rpc_receive_chat", sender_name, slot_idx, clean)


@rpc("authority", "call_local", "reliable")
func rpc_receive_chat(sender: String, slot_idx: int, text: String) -> void:
	chat_received.emit(sender, slot_idx, text)


@rpc("authority", "call_local", "reliable")
func rpc_sync_lobby(state: Dictionary) -> void:
	lobby_state = state.duplicate(true)
	lobby_updated.emit(lobby_state)


@rpc("authority", "call_local", "reliable")
func rpc_start_match(cfg: Dictionary) -> void:
	_in_game = true
	GameConfig.match_config = cfg.duplicate(true)
	match_start_requested.emit(GameConfig.match_config)


@rpc("authority", "call_local", "reliable")
func rpc_return_to_lobby() -> void:
	_in_game = false
	return_to_lobby_requested.emit()


# ---------------------------------------------------------------------------
# In-Game RPCs
# ---------------------------------------------------------------------------
func send_client_input(move_dir: Vector2i, bomb_seq: int) -> void:
	if is_client():
		rpc_id(1, "rpc_client_input", move_dir.x, move_dir.y, bomb_seq)


@rpc("any_peer", "unreliable_ordered")
func rpc_client_input(mx: int, my: int, bomb_seq: int) -> void:
	if not is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	client_input_received.emit(sender, Vector2i(clampi(mx, -1, 1), clampi(my, -1, 1)), bomb_seq)


func broadcast_state_snapshot(snapshot: Dictionary) -> void:
	if is_host():
		rpc("rpc_state_snapshot", snapshot)


@rpc("authority", "unreliable_ordered")
func rpc_state_snapshot(snapshot: Dictionary) -> void:
	if is_client():
		state_snapshot_received.emit(snapshot)


func broadcast_game_event(event_type: String, payload: Dictionary) -> void:
	if is_host():
		rpc("rpc_game_event", event_type, payload)


@rpc("authority", "reliable")
func rpc_game_event(event_type: String, payload: Dictionary) -> void:
	if is_client():
		game_event_received.emit(event_type, payload)
