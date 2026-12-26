extends "res://src/shared/net_endpoint.gd"

const Arena = preload("res://src/shared/arena.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const MatchRoom = preload("res://src/server/match_room.gd")
const Rules = preload("res://src/shared/match_rules.gd")
const UpdateServer = preload("res://src/server/update_server.gd")
const PORT := 28740
const MAX_ROOMS := 8

var rooms: Dictionary = {}
var membership: Dictionary = {}
var lobby_requests: Dictionary = {}
var generation := 0
var directory_dirty := false

func _ready() -> void:
	(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.peer_disconnected.connect(_peer_left)
	var port := PORT
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = arg.get_slice("=", 1).to_int()
	if port < 1024 or port > 65535:
		push_error("Port must be between 1024 and 65535")
		get_tree().quit(1)
		return
	MatchRoom.Navigation.warm_up()
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_server(port, 48, UpdateServer.NETWORK_CHANNELS)
	if result != OK:
		push_error("ENet server failed on port %d: %s" % [port, error_string(result)])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	var updates := UpdateServer.new()
	updates.name = "Updates"
	add_child(updates)
	print("Breakwater server listening on UDP %d" % port)

func _peer_left(id: int) -> void:
	lobby_requests.erase(id)
	remove_member(id)

func _physics_process(_delta: float) -> void:
	for code: String in rooms:
		var room: RefCounted = rooms[code]
		var last_winner: int = room.winner
		room.advance()
		if room.winner != last_winner:
			directory_dirty = true
		for signal_event: Array in room.feedback:
			var recipient: int = signal_event[0]
			var heading := float(signal_event[2]) if signal_event.size() >= 3 else 0.0
			var damages := int(signal_event[3]) if signal_event.size() >= 4 else 0
			combat_feedback.rpc_id(recipient, membership[recipient][1], signal_event[1], heading, damages)
		room.feedback.clear()
		for entry: Array in room.eliminations:
			for id: int in room.members:
				elimination.rpc_id(id, membership[id][1], entry)
		room.eliminations.clear()
		if room.tick % 3 == 0:
			send_snapshot(room)
	if directory_dirty:
		directory_dirty = false
		broadcast_rooms()

func remove_member(id: int) -> void:
	if not membership.has(id):
		return
	var code: String = membership[id][0]
	var room: RefCounted = rooms[code]
	room.leave(id)
	membership.erase(id)
	if room.members.is_empty():
		room.body_world.get_parent().queue_free()
		rooms.erase(code)
	directory_dirty = true

func room_directory() -> Array:
	var listings := []
	for code: String in rooms:
		var room: RefCounted = rooms[code]
		if room.winner < 0 and room.members.size() < room.player_limit:
			# Clients released before the trench map only know indices 0 and 1.
			listings.append([code, room.members.size(), room.actors.size() - room.members.size(),
				roundi(room.respawn_ticks / 60.0), mini(room.map_id, 1), room.map_id, room.mode, room.player_limit])
	return listings

func broadcast_rooms() -> void:
	var listings := room_directory()
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	for peer: int in multiplayer.get_peers():
		var connection := enet.get_peer(peer)
		if not membership.has(peer) and connection != null and connection.get_state() == ENetPacketPeer.STATE_CONNECTED:
			receive_rooms.rpc_id(peer, listings)

func _on_directory_request() -> void:
	receive_rooms.rpc_id(multiplayer.get_remote_sender_id(), room_directory())

func _on_room_request(action: int, code: String, fill: int, seconds: int, allowed: int, selected_map: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if now - int(lobby_requests.get(id, -1000)) < 250:
		return
	lobby_requests[id] = now
	if action == 0:
		remove_member(id)
		room_reply.rpc_id(id, "", 0, "Вы вышли из комнаты", 0, 0)
		return
	if selected_map < Arena.LOBBY_PROTOCOL or selected_map >= Arena.LOBBY_PROTOCOL + Arena.MAP_NAMES.size():
		room_reply.rpc_id(id, "", 0, "Обновите клиент до версии сервера", 0, 0)
		return
	selected_map -= Arena.LOBBY_PROTOCOL
	if membership.has(id):
		return
	if action == 1:
		if rooms.size() >= MAX_ROOMS:
			room_reply.rpc_id(id, "", 0, "На сервере нет свободных комнат", 0, 0)
			return
		if allowed < 1 or allowed > Equipment.ALL or (allowed & 3) == 0:
			room_reply.rpc_id(id, "", 0, "Включите основное или второе оружие", 0, 0)
			return
		if selected_map < 0 or selected_map >= Arena.MAP_NAMES.size():
			return
		var mode := Rules.CONQUEST
		var minutes := Rules.DEFAULT_MINUTES
		if not code.is_empty():
			var settings := code.split(":", false, 2) if code.length() <= 5 else PackedStringArray()
			if (settings.size() != 2 or not settings[0].is_valid_int() or not settings[1].is_valid_int()
					or settings[0].to_int() not in range(Rules.NAMES.size())
					or settings[1].to_int() < 1 or settings[1].to_int() > Rules.MAX_MINUTES):
				room_reply.rpc_id(id, "", 0, "Некорректный режим или длительность матча", 0, 0)
				return
			mode = settings[0].to_int()
			minutes = settings[1].to_int()
		code = make_code()
		rooms[code] = MatchRoom.new(clampi(fill, 0, Arena.MAX_BOTS) + 1, seconds, allowed, selected_map, mode, minutes)
		rooms[code].enable_physics(self)
	elif action == 2:
		code = code.strip_edges().to_upper()
		if code.length() != 5 or not rooms.has(code):
			room_reply.rpc_id(id, "", 0, "Комната не найдена", 0, 0)
			return
	else:
		return
	var room: RefCounted = rooms[code]
	if action == 2 and room.mode != Rules.CONQUEST and allowed < Rules.JOIN_CAPABILITY:
		room_reply.rpc_id(id, "", 0, "Обновите клиент, чтобы играть в этом режиме", 0, 0)
		return
	if action == 2 and room.map_id == Arena.TRENCH_MAP and allowed <= Arena.TRENCH_MAP:
		room_reply.rpc_id(id, "", 0, "Обновите клиент, чтобы играть на этой карте", 0, 0)
		return
	if room.members.size() >= room.player_limit or room.winner >= 0:
		room_reply.rpc_id(id, "", 0, "Комната заполнена или матч завершён", 0, 0)
		return
	generation += 1
	membership[id] = [code, generation]
	room.join(id)
	room_reply.rpc_id(id, code, generation, "", room.slot_mask, room.map_id)
	directory_dirty = true

func make_code() -> String:
	var alphabet := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	while true:
		var code := ""
		for index in range(5):
			code += alphabet[randi_range(0, alphabet.length() - 1)]
		if not rooms.has(code):
			return code
	return ""

func _on_deploy_request(token: int, life: int, kit: Array, team: int, spawn_choice: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		rooms[entry[0]].deploy(sender, life, kit, team, spawn_choice)

func _on_interact_request(token: int, look: Vector2) -> void:
	if not look.is_finite() or absf(look.x) > PI + 0.001 or absf(look.y) > 1.46:
		return
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		rooms[entry[0]].interact(sender, look)

func _on_receive_input(token: int, packet: PackedByteArray) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		var network := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		var peer := network.get_peer(sender)
		var rtt := roundi(peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if peer else 0
		rooms[entry[0]].enqueue(sender, packet, rtt)

func send_snapshot(room: RefCounted) -> void:
	var raw: PackedByteArray = room.snapshot()
	var compressed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var use_compression := not compressed.is_empty() and compressed.size() < raw.size()
	var payload := compressed if use_compression else raw
	var raw_size := raw.size() if use_compression else 0
	var parts: Array[PackedByteArray] = []
	for offset in range(0, payload.size(), SNAPSHOT_CHUNK_SIZE):
		parts.append(payload.slice(offset, offset + SNAPSHOT_CHUNK_SIZE))
	for id: int in room.members:
		var own: Dictionary = room.actors[id]
		var respawn_left := clampi(int(own.respawn) - int(room.tick), 0, 1800)
		var header := PackedInt32Array([room.tick, own.ack, respawn_left, raw_size, 0, parts.size()])
		for index in range(parts.size()):
			header[4] = index
			receive_snapshot_part.rpc_id(id, membership[id][1], header, parts[index])
