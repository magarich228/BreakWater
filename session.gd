extends Node

const Arena = preload("res://arena.gd")
const Equipment = preload("res://equipment.gd")
const Vehicle = preload("res://vehicle_sim.gd")
const MatchRoom = preload("res://match_room.gd")
const Presentation = preload("res://presentation.gd")
const PORT := 28740
const MAX_ROOMS := 8
const CLIENT_HISTORY := 120
const SNAPSHOT_CHUNK_SIZE := 1240
const SNAPSHOT_MAX_SIZE := 8192
const LOOK_SENSITIVITY := 0.0039
const ADS_SENSITIVITY := 0.00325

var rooms: Dictionary = {}
var membership: Dictionary = {}
var lobby_requests: Dictionary = {}
var server_mode := false
var connected := false
var room_code := ""
var generation := 0
var view: Node3D

var command_id := 0
var sent := 0
var pending: Array = []
var frames: Array = []
var snapshot_tick := -1
var partial_snapshot_tick := -1
var snapshot_parts: Dictionary[int, PackedByteArray] = {}
var last_shot := 0
var local: Dictionary = {}
var yaw := 0.0
var pitch := 0.0
var weapon_slot := 0
var prone := false
var grenade_pressed := false
var finished := false
var next_feedback := 0
var trigger_held := false
var correction := Vector3.ZERO
var previous_prediction := Vector3.ZERO
var interpolation_tick := -1.0
var slot_mask := Equipment.ALL
var loadout: Array = Equipment.DEFAULT.duplicate()
var block_fire_until_release := false
var map_id := 0
var local_quad: Dictionary = {}
var previous_quad: Dictionary = {}
var quad_angle_error := Vector3.ZERO
var rendered_quad: Dictionary = {}
var aim_kick := Vector2.ZERO
var aim_pressure := 0.0
var predicted_shot_count := 0
var last_look_ms := 0
var round_number := 0

func _ready() -> void:
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_lost)
	multiplayer.server_disconnected.connect(_lost)
	multiplayer.peer_disconnected.connect(_peer_left)
	var args := OS.get_cmdline_user_args()
	if "--server" in args:
		server_mode = true
		var port := PORT
		for arg: String in args:
			if arg.begins_with("--port="):
				port = arg.get_slice("=", 1).to_int()
		if port < 1024 or port > 65535:
			push_error("Port must be between 1024 and 65535")
			get_tree().quit(1)
			return
		var peer := ENetMultiplayerPeer.new()
		var result := peer.create_server(port, 48, 3)
		if result != OK:
			push_error("ENet server failed on port %d: %s" % [port, error_string(result)])
			get_tree().quit(1)
			return
		multiplayer.multiplayer_peer = peer
		print("Breakwater server listening on UDP %d" % port)
	else:
		view = Presentation.new()
		add_child(view)

func connect_to_server(address: String, port: int) -> void:
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_client(address, port, 3)
	if result == OK:
		multiplayer.multiplayer_peer = peer
	else:
		view.set_status(error_string(result), false)

func _connected() -> void:
	connected = true
	view.set_status("Подключено к серверу", true)
	directory_request.rpc_id(1)

func _lost() -> void:
	connected = false
	multiplayer.multiplayer_peer = null
	reset_match()
	view.show_rooms([])
	view.set_status("Соединение с сервером потеряно", false)

func _peer_left(id: int) -> void:
	if server_mode:
		lobby_requests.erase(id)
		remove_member(id)

func remove_member(id: int) -> void:
	if not membership.has(id):
		return
	var code: String = membership[id][0]
	var room: RefCounted = rooms[code]
	room.leave(id)
	membership.erase(id)
	if room.members.is_empty():
		rooms.erase(code)
	broadcast_rooms()

func room_directory() -> Array:
	var listings := []
	for code: String in rooms:
		var room: RefCounted = rooms[code]
		if room.winner < 0 and room.members.size() < Arena.MAX_ACTORS:
			listings.append([code, room.members.size(), room.actors.size() - room.members.size(),
				roundi(room.respawn_ticks / 60.0), room.map_id])
	return listings

func broadcast_rooms() -> void:
	var listings := room_directory()
	for peer: int in multiplayer.get_peers():
		if not membership.has(peer):
			receive_rooms.rpc_id(peer, listings)

@rpc("any_peer", "call_remote", "reliable", 0)
func directory_request() -> void:
	if server_mode:
		receive_rooms.rpc_id(multiplayer.get_remote_sender_id(), room_directory())

@rpc("any_peer", "call_remote", "reliable", 0)
func room_request(action: int, code: String, fill: int, seconds: int, allowed: int, selected_map: int) -> void:
	if not server_mode:
		return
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
		code = make_code()
		rooms[code] = MatchRoom.new(fill, seconds, allowed, selected_map)
	elif action == 2:
		code = code.strip_edges().to_upper()
		if code.length() != 5 or not rooms.has(code):
			room_reply.rpc_id(id, "", 0, "Комната не найдена", 0, 0)
			return
	else:
		return
	var room: RefCounted = rooms[code]
	if room.members.size() >= Arena.MAX_ACTORS or room.winner >= 0:
		room_reply.rpc_id(id, "", 0, "Комната заполнена или матч завершён", 0, 0)
		return
	generation += 1
	membership[id] = [code, generation]
	room.join(id)
	room_reply.rpc_id(id, code, generation, "", room.slot_mask, room.map_id)
	broadcast_rooms()

func make_code() -> String:
	var alphabet := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	while true:
		var code := ""
		for index in range(5):
			code += alphabet[randi_range(0, alphabet.length() - 1)]
		if not rooms.has(code):
			return code
	return ""

@rpc("authority", "call_remote", "reliable", 0)
func room_reply(code: String, token: int, message: String, allowed: int, selected_map: int) -> void:
	reset_match()
	if code.is_empty():
		view.set_status(message, connected)
		return
	room_code = code
	generation = token
	slot_mask = allowed
	map_id = selected_map
	view.enter_room(code, allowed, loadout, selected_map)

@rpc("authority", "call_remote", "reliable", 0)
func receive_rooms(listings: Array) -> void:
	view.show_rooms(listings)

@rpc("any_peer", "call_remote", "reliable", 0)
func deploy_request(token: int, life: int, kit: Array, team: int = -1) -> void:
	if not server_mode:
		return
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		rooms[entry[0]].deploy(sender, life, kit, team)

@rpc("any_peer", "call_remote", "reliable", 0)
func interact_request(token: int, look: Vector2) -> void:
	if not server_mode or not look.is_finite() or absf(look.x) > PI + 0.001 or absf(look.y) > 1.46:
		return
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		rooms[entry[0]].interact(sender, look)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func receive_input(token: int, packet: PackedByteArray) -> void:
	if not server_mode:
		return
	var sender := multiplayer.get_remote_sender_id()
	var entry: Array = membership.get(sender, [])
	if not entry.is_empty() and entry[1] == token:
		rooms[entry[0]].enqueue(sender, packet)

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

@rpc("authority", "call_remote", "unreliable", 2)
func receive_snapshot_part(token: int, header: PackedInt32Array, part: PackedByteArray) -> void:
	if token != generation or room_code.is_empty() or header.size() != 6:
		return
	var tick := header[0]
	var raw_size := header[3]
	var index := header[4]
	var count := header[5]
	if (tick <= snapshot_tick or tick < partial_snapshot_tick or raw_size < 0 or raw_size > SNAPSHOT_MAX_SIZE
			or count < 1 or count > ceili(float(SNAPSHOT_MAX_SIZE) / SNAPSHOT_CHUNK_SIZE)
			or index < 0 or index >= count or part.is_empty() or part.size() > SNAPSHOT_CHUNK_SIZE):
		return
	if tick > partial_snapshot_tick:
		partial_snapshot_tick = tick
		snapshot_parts.clear()
	snapshot_parts[index] = part
	if snapshot_parts.size() != count:
		return
	var packet := PackedByteArray()
	for offset in range(count):
		packet.append_array(snapshot_parts[offset])
	snapshot_parts.clear()
	if raw_size > 0:
		packet = packet.decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if packet.size() < 15 or packet.decode_u32(0) != tick:
		return
	snapshot_tick = tick
	receive_snapshot(packet, header[1], header[2])

func receive_snapshot(packet: PackedByteArray, ack: int, respawn_left: int) -> void:
	Arena.select_map(map_id)
	var read := StreamPeerBuffer.new()
	read.data_array = packet
	var tick := read.get_u32()
	var winner := read.get_u8() - 1
	var round_id := read.get_u16()
	var seconds_left := read.get_u16()
	var score := Vector2i(read.get_u16(), read.get_u16())
	var flags: Array = []
	for index in range(Arena.flags().size()):
		flags.append([read.get_u8() - 1, read.get_16() * 0.001])
	var actors: Dictionary = {}
	var count := read.get_u8()
	for index in range(count):
		var id := read.get_32()
		var position := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
		var vertical := read.get_16() * 0.01
		var aim := Vector2(read.get_16(), read.get_16()) * 0.0001
		var bits := read.get_u8()
		var health := read.get_u8()
		var life := read.get_u16()
		var ammo := read.get_u8()
		var reserve := read.get_u8()
		var equipment := read.get_u8()
		actors[id] = {
			p = position, v = vertical, yaw = aim.x, pitch = aim.y, stance = bits & 3,
			team = (bits >> 2) & 1, weapon = bits >> 3,
			hp = health, life = life, ammo = ammo, reserve = reserve,
			reload = equipment & 1, grenade = bool(equipment & 2), sprint = bool(equipment & 4),
			waiting = bool(equipment & 8),
			air_tuck = bool(equipment & 16), pressure = 0.0, cycle_remaining = 0,
			reload_remaining = read.get_u8(), equip_remaining = read.get_u8(), down = read.get_u8(), recover = read.get_u8(),
			quiet_ticks = read.get_u8(), raise_ticks = read.get_u8(), fall_yaw = read.get_16() * 0.0001,
			drift = Vector2(read.get_16(), read.get_16()) * 0.01,
			planar = Vector2(read.get_16(), read.get_16()) * 0.01, lean = read.get_8() * 0.01,
			mount = read.get_8(), seat = read.get_u8(),
			kick = Vector2(read.get_16(), read.get_16()) * 0.0001, shots_fired = read.get_u16(),
			number = read.get_u16(), kills = read.get_16(), deaths = read.get_u16(), assists = read.get_u16(),
		}
		actors[id].ladder = actors[id].seat >> 1
		actors[id].seat &= 1
	var quads: Dictionary = {}
	var quad_count := read.get_u8()
	for index in range(quad_count):
		var id := read.get_u8()
		quads[id] = {id = id, p = Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01,
			speed = read.get_16() * 0.01, air = read.get_16() * 0.01, yaw = read.get_16() * 0.0001,
			pitch = read.get_16() * 0.0001, roll = read.get_16() * 0.0001, hp = read.get_u16(),
			driver = read.get_32(), passenger = read.get_32()}
		var forward := Arena.direction(quads[id].yaw, 0.0) * float(quads[id].speed)
		quads[id].merge({velocity = Vector2(forward.x, forward.z), turn_rate = 0.0, pitch_rate = 0.0, roll_rate = 0.0, steer = 0.0})
	var grenades: Dictionary = {}
	var grenade_count := read.get_u8()
	for index in range(grenade_count):
		var id := read.get_u16()
		var kind := read.get_u8()
		grenades[id] = [Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01, kind]
	var zone_count := read.get_u8()
	var zones: Dictionary = {}
	for index in range(zone_count):
		var id := read.get_u16()
		var kind := read.get_u8()
		var remaining := read.get_u16()
		zones[id] = [Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01, kind, remaining]
	var own_id := multiplayer.get_unique_id()
	if not actors.has(own_id):
		return
	if not frames.is_empty() and tick <= frames.back().tick:
		return
	if round_number != 0 and round_id != round_number:
		view.leave_room()
		view.enter_room(room_code, slot_mask, loadout, map_id)
		frames.clear()
		pending.clear()
		interpolation_tick = -1.0
	round_number = round_id
	var shots := read.get_u8()
	for index in range(shots):
		var sequence := read.get_u32()
		var age := read.get_u8() * Arena.TICK
		var subject := read.get_32()
		var detail := read.get_32()
		var kind := read.get_u8()
		var from := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
		var hit := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
		if sequence > last_shot:
			last_shot = sequence
			if kind >= Equipment.SHOT_EVENT:
				view.projectile_fired(sequence, subject, subject == own_id, kind - Equipment.SHOT_EVENT, from, hit, age, detail)
			else:
				match kind:
					3: view.show_blast(from)
					4: view.projectile_impact(subject, detail, from, hit)
					5: view.show_death(subject, from, hit)
					6: view.begin_throw(subject, detail, age, hit.x > 0.5)
					7: view.shell_inserted(from, subject == own_id)
					8: view.throw_gestures.erase(subject)
					9: view.flash_burst(from)
					10: view.repair_sparks(from)

	if read.get_available_bytes() >= quads.size() * 12:
		for quad: Dictionary in quads.values():
			quad.velocity = Vector2(read.get_16(), read.get_16()) * 0.001
			quad.turn_rate = read.get_16() * 0.001
			quad.pitch_rate = read.get_16() * 0.001
			quad.roll_rate = read.get_16() * 0.001
			quad.steer = read.get_16() * 0.001
	if read.get_available_bytes() >= actors.size():
		for actor: Dictionary in actors.values():
			actor.pressure = read.get_u8() / 255.0
	if read.get_available_bytes() >= actors.size():
		for actor: Dictionary in actors.values():
			actor.cycle_remaining = read.get_u8()
	for actor: Dictionary in actors.values():
		var supplies := read.get_u8()
		actor.grenades_left = supplies & 3
		actor.supplies_left = [(supplies >> 2) & 1, (supplies >> 3) & 1]
		actor.repair_vehicle = read.get_u8()
	var packs := {}
	var pack_count := read.get_u8()
	for index in range(pack_count):
		var id := read.get_u16()
		var bits := read.get_u8()
		var stock := read.get_u8()
		packs[id] = {weapon = bits & 31, team = bits >> 5, stock = stock,
			p = Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01}

	finished = winner >= 0
	frames.append({tick = tick, actors = actors, grenades = grenades, quads = quads, time = Time.get_ticks_usec()})
	while frames.size() > 10:
		frames.pop_front()
	reconcile(actors[own_id], ack, quads)
	if local.cycle_remaining > 0:
		next_feedback = maxi(next_feedback, ack + local.cycle_remaining)
	view.sync_weapon_cycle(local.weapon, local.cycle_remaining, ack, local.shots_fired)
	local.respawn_left = respawn_left
	view.update_hud(local, score, flags, winner, seconds_left)
	if view.scoreboard.visible:
		view.update_scoreboard(actors, own_id)
	view.sync_zones(zones)
	view.sync_packs(packs, local.team)

@rpc("authority", "call_remote", "reliable", 0)
func combat_feedback(token: int, kind: int, heading: float, damages: int) -> void:
	if token == generation and not room_code.is_empty():
		view.combat_feedback(kind, heading, damages)

@rpc("authority", "call_remote", "reliable", 0)
func elimination(token: int, entry: Array) -> void:
	if token == generation and not room_code.is_empty():
		view.show_elimination(entry, multiplayer.get_unique_id())

func reconcile(authority: Dictionary, ack: int, quads: Dictionary) -> void:
	var fresh: bool = local.is_empty() or local.life != authority.life
	var old_position: Vector3 = authority.p if fresh else local.p
	var old_quad := local_quad
	while not pending.is_empty() and pending.front()[0] <= ack:
		pending.pop_front()
	if fresh:
		yaw = authority.yaw
		pitch = authority.pitch
		weapon_slot = Equipment.slot_for(authority.weapon)
		prone = false
		correction = Vector3.ZERO
		previous_prediction = authority.p
		predicted_shot_count = authority.shots_fired
		aim_kick = authority.kick
		aim_pressure = authority.pressure
	else:
		if authority.shots_fired >= predicted_shot_count:
			aim_kick = aim_kick.lerp(authority.kick, 0.52)
			aim_pressure = lerpf(aim_pressure, authority.pressure, 0.6)
		predicted_shot_count = maxi(predicted_shot_count, authority.shots_fired)
	local = authority.duplicate()
	local_quad = {}
	if local.mount > 0 and local.seat == 0 and quads.has(local.mount):
		local_quad = quads[local.mount].duplicate()
	if local.hp > 0 and not fresh and not finished:
		for cmd: Array in pending:
			simulate_input(cmd[1], cmd[2])
		var error: Vector3 = old_position - local.p
		correction = (correction + error).limit_length(1.0) if error.length() < 1.8 else Vector3.ZERO
		previous_prediction -= error
	else:
		previous_prediction = local.p
	if not local_quad.is_empty() and local_quad.id == old_quad.get("id", 0) and not fresh:
		var error := Vector3(old_quad.pitch - local_quad.pitch, angle_difference(local_quad.yaw, old_quad.yaw),
			old_quad.roll - local_quad.roll)
		quad_angle_error = (quad_angle_error + error).limit_length(0.7)
		if not previous_quad.is_empty():
			previous_quad.pitch -= error.x
			previous_quad.yaw -= error.y
			previous_quad.roll -= error.z
	else:
		previous_quad = local_quad.duplicate()
		quad_angle_error = Vector3.ZERO

func reset_match() -> void:
	room_code = ""
	generation = 0
	command_id = 0
	sent = 0
	last_shot = 0
	grenade_pressed = false
	finished = false
	next_feedback = 0
	trigger_held = false
	pending.clear()
	frames.clear()
	snapshot_tick = -1
	partial_snapshot_tick = -1
	snapshot_parts.clear()
	local.clear()
	correction = Vector3.ZERO
	previous_prediction = Vector3.ZERO
	interpolation_tick = -1.0
	block_fire_until_release = false
	local_quad.clear()
	previous_quad.clear()
	quad_angle_error = Vector3.ZERO
	rendered_quad.clear()
	aim_kick = Vector2.ZERO
	aim_pressure = 0.0
	predicted_shot_count = 0
	round_number = 0
	if is_instance_valid(view):
		view.leave_room()

func _input(event: InputEvent) -> void:
	if not server_mode and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if (not server_mode and not room_code.is_empty() and event is InputEventKey and event.pressed and not event.echo
			and (event.physical_keycode == KEY_M or (view.tactical_open and event.keycode == KEY_ESCAPE))):
		view.toggle_tactical(not view.tactical_open)
		get_viewport().set_input_as_handled()
		return
	if (not server_mode and not room_code.is_empty() and event is InputEventKey
			and event.physical_keycode == KEY_TAB):
		view.scoreboard.visible = event.pressed
		if event.pressed and not frames.is_empty():
			view.update_scoreboard(frames.back().actors, multiplayer.get_unique_id())
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if server_mode or room_code.is_empty() or local.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		view.toggle_pause()
		return
	if local.hp <= 0:
		if not finished and not view.pause_panel.visible and local.get("respawn_left", 1) == 0 \
				and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			loadout = view.selected_loadout()
			block_fire_until_release = true
			deploy_request.rpc_id(1, generation, local.life, loadout, view.selected_team())
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		last_look_ms = Time.get_ticks_msec()
		var sensitivity := ADS_SENSITIVITY if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else LOOK_SENSITIVITY
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and local.weapon in Equipment.SNIPERS:
			sensitivity = 0.00088 if local.weapon == Equipment.AWP else 0.00121
		elif Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and local.weapon == Equipment.VSS:
			sensitivity = 0.00175
		yaw = wrapf(yaw - event.screen_relative.x * sensitivity, -PI, PI)
		pitch = clampf(pitch - event.screen_relative.y * sensitivity, -1.45, 1.45)
		if local.ladder != 0:
			yaw = clampf(yaw, -0.92, 0.92)
			pitch = clampf(pitch, -1.05, 0.95)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: weapon_slot = 0
			KEY_2: weapon_slot = 1
			KEY_3: weapon_slot = 2
			KEY_4: weapon_slot = 3
			KEY_Z: prone = not prone
			KEY_CTRL, KEY_C: prone = false
			KEY_G: grenade_pressed = true
			KEY_F: interact_request.rpc_id(1, generation, Vector2(yaw, pitch))

func _physics_process(_delta: float) -> void:
	if server_mode:
		for code: String in rooms:
			var room: RefCounted = rooms[code]
			var last_winner: int = room.winner
			room.advance()
			if room.winner != last_winner:
				broadcast_rooms()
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
	elif connected and not room_code.is_empty() and not local.is_empty() and not finished:
		predict()

func predict() -> void:
	Arena.select_map(map_id)
	if (slot_mask & (1 << weapon_slot)) == 0:
		weapon_slot = 0 if slot_mask & 1 else 1
	var keys: int = [0, Arena.SIDEARM, Arena.LAUNCHER | Arena.SIDEARM, Arena.LAUNCHER][weapon_slot]
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		block_fire_until_release = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and local.hp > 0:
		var codes := [KEY_W, KEY_S, KEY_A, KEY_D, KEY_SHIFT, KEY_CTRL, KEY_NONE, KEY_SPACE, KEY_NONE, KEY_R]
		for index in range(codes.size()):
			if codes[index] != KEY_NONE and Input.is_physical_key_pressed(codes[index]):
				keys |= 1 << index
		if Input.is_physical_key_pressed(KEY_C):
			keys |= Arena.CROUCH
		if keys & Arena.CROUCH:
			prone = false
		if prone:
			keys |= Arena.PRONE
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not block_fire_until_release:
			keys |= Arena.FIRE
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			keys |= Arena.AIM
		if Input.is_physical_key_pressed(KEY_Q):
			keys |= Arena.LEAN_LEFT
		if Input.is_physical_key_pressed(KEY_E):
			keys |= Arena.LEAN_RIGHT
		if grenade_pressed:
			keys |= Arena.GRENADE
	grenade_pressed = false
	var was_incapacitated: bool = local.down > 0 or local.recover > 0
	previous_prediction = local.p
	previous_quad = local_quad.duplicate()
	if local.hp > 0:
		simulate_input(keys, yaw)
	aim_kick = Equipment.recover_kick(aim_kick, local.weapon)
	aim_pressure = Equipment.recover_pressure(aim_pressure, local.weapon)
	command_id += 1
	var firing := bool(keys & Arena.FIRE)
	var weapon := Equipment.MG if local.mount < 0 else Equipment.selection(loadout, weapon_slot)
	var tube := weapon in Equipment.SHOTGUNS
	if weapon not in Equipment.TOOLS and firing and (weapon in Equipment.AUTOMATIC or not trigger_held) and command_id >= next_feedback \
			and not was_incapacitated and local.raise_ticks == 0 and local.equip_remaining <= 0 \
			and local.weapon == weapon and local.hp > 0 and local.down == 0 and local.recover == 0 and local.ladder == 0 \
			and local.ammo > 0 and (tube or (not local.reload and (keys & Arena.RELOAD) == 0)):
		if ((local.mount <= 0 or local.seat == 1) and not (keys & Arena.GRENADE)
				and not view.throw_gestures.has(multiplayer.get_unique_id())):
			var spread := Equipment.spread(weapon, bool(keys & Arena.AIM), local.stance, local.planar.length(),
				local.mount == 0 and not Arena.grounded_at(local.p, local.v), aim_kick)
			var pattern := Equipment.spread_offset(spread,
				hash(Vector3i(multiplayer.get_unique_id(), command_id, predicted_shot_count)))
			view.local_fire(weapon, command_id, local, yaw + aim_kick.x + pattern.x, pitch + aim_kick.y + pattern.y)
			predicted_shot_count += 1
			aim_kick = Equipment.add_kick(aim_kick, weapon, predicted_shot_count, bool(keys & Arena.AIM), local.stance, aim_pressure)
			aim_pressure = Equipment.shot_pressure(aim_pressure)
		next_feedback = command_id + Equipment.COOLDOWN[weapon]
	if local.raise_ticks == 0:
		trigger_held = firing
	pending.append([command_id, keys, yaw, pitch])
	if pending.size() > CLIENT_HISTORY:
		pending.pop_front()
	sent += 1
	if sent % 2 != 0:
		return
	var packet := StreamPeerBuffer.new()
	for index in range(maxi(0, pending.size() - 4), pending.size()):
		var cmd: Array = pending[index]
		packet.put_u32(cmd[0])
		packet.put_u16(cmd[1])
		packet.put_16(roundi(wrapf(cmd[2], -PI, PI) * 32767 / PI))
		packet.put_16(roundi(cmd[3] * 32767 / PI))
	receive_input.rpc_id(1, generation, packet.data_array)

func simulate_input(keys: int, heading: float) -> void:
	if not local_quad.is_empty():
		Vehicle.step(local_quad, keys)
		local.p = Vehicle.seat(local_quad, false)
	elif local.mount == 0:
		Arena.move(local, keys, heading)

func _process(delta: float) -> void:
	if frames.is_empty():
		return
	if view.scoreboard.visible and not Input.is_physical_key_pressed(KEY_TAB):
		view.scoreboard.hide()
	Arena.select_map(map_id)
	var newest: Dictionary = frames.back()
	var elapsed := (Time.get_ticks_usec() - int(newest.time)) / 1000000.0
	var desired := float(newest.tick) - 7.0 + minf(elapsed * 60, 3.0)
	if interpolation_tick < 0:
		interpolation_tick = desired
	var rate := clampf(60.0 + (desired - interpolation_tick) * 5.0, 40.0, 86.0)
	interpolation_tick = clampf(interpolation_tick + delta * rate, frames.front().tick, newest.tick)
	var render_tick := interpolation_tick
	var earlier: Dictionary = frames.front()
	var later: Dictionary = newest
	for frame: Dictionary in frames:
		if frame.tick >= render_tick:
			later = frame
			break
		earlier = frame
	var blend := 0.0
	if later.tick != earlier.tick:
		blend = (render_tick - earlier.tick) / float(later.tick - earlier.tick)
	correction *= exp(-delta * 14.0)
	quad_angle_error *= exp(-delta * 14.0)
	var fraction := Engine.get_physics_interpolation_fraction()
	var predicted_offset: Vector3 = (previous_prediction - local.p) * (1.0 - fraction)
	var visual_quad := local_quad.duplicate()
	if not visual_quad.is_empty():
		visual_quad.p += correction + predicted_offset
		if not previous_quad.is_empty():
			visual_quad.yaw = lerp_angle(previous_quad.yaw, local_quad.yaw, fraction)
			visual_quad.pitch = lerpf(previous_quad.pitch, local_quad.pitch, fraction)
			visual_quad.roll = lerpf(previous_quad.roll, local_quad.roll, fraction)
		visual_quad.pitch += quad_angle_error.x
		visual_quad.yaw += quad_angle_error.y
		visual_quad.roll += quad_angle_error.z
		smooth_quad(visual_quad, delta)
	else:
		rendered_quad.clear()
	if not local_quad.is_empty() and Time.get_ticks_msec() - last_look_ms > 650:
		yaw = lerp_angle(yaw, local_quad.yaw, 1.0 - exp(-delta * 2.5))
	view.render_vehicles(earlier.quads, later.quads, visual_quad, blend, delta)
	var render_offset := correction + predicted_offset
	if local.mount > 0 and view.visible_quads.has(local.mount):
		render_offset = Vehicle.seat(view.visible_quads[local.mount], local.seat == 1) - local.p
	view.render_match(local, yaw + aim_kick.x, pitch + aim_kick.y, render_offset, earlier.actors, later.actors,
		blend, multiplayer.get_unique_id(), delta)
	view.render_grenades(earlier.grenades, later.grenades, blend)

func smooth_quad(quad: Dictionary, delta: float) -> void:
	if rendered_quad.get("id", 0) != quad.id or Vector3(rendered_quad.p).distance_squared_to(quad.p) > 5.0:
		rendered_quad = quad.duplicate()
		return
	var offset: Vector3 = quad.p - rendered_quad.p
	var weight := 1.0 - exp(-delta * 23.0)
	var movement := offset * weight
	var velocity := Vector3(quad.velocity.x, 0, quad.velocity.y)
	# Small corrections can slow a moving quad briefly without visibly reversing it.
	if velocity.length_squared() > 2.25 and offset.length_squared() < 0.49 and movement.dot(velocity) < 0.0:
		movement = movement.slide(velocity.normalized())
	quad.p = Vector3(rendered_quad.p) + movement
	quad.yaw = lerp_angle(rendered_quad.yaw, quad.yaw, weight)
	quad.pitch = lerpf(rendered_quad.pitch, quad.pitch, weight)
	quad.roll = lerpf(rendered_quad.roll, quad.roll, weight)
	rendered_quad = quad.duplicate()
