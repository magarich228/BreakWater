extends "res://src/shared/net_endpoint.gd"

const Preferences = preload("res://src/client/ui/preferences.gd")
const Arena = preload("res://src/shared/arena.gd")
const Rules = preload("res://src/shared/match_rules.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const Knife = preload("res://src/shared/entities/knife.gd")
const Vehicle = preload("res://src/shared/entities/vehicle_sim.gd")
const Presentation = preload("res://src/client/world.tscn")
const UpdateClient = preload("res://src/client/update_client.gd")
const CLIENT_HISTORY := 120
const LOOK_SENSITIVITY := 0.0039
const ADS_SENSITIVITY := 0.00325
const CONNECTION_TIMEOUT_MS := 10000

var connected := false
var room_code := ""
var generation := 0
var view: Node3D
var updates := UpdateClient.new()
var server_address := ""
var server_port := 0
var connection_deadline := 0
var vss_auto_selected := false
var glock_burst_selected := false
var predicted_burst_left := 0
var supports_fire_mode := false
var ping_refresh := 0.0

var command_id := 0
var acknowledged_command := 0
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
var jump_pressed := false
var grenade_pressed := false
var finished := false
var next_feedback := 0
var trigger_held := false
var knife_buttons := 0
var knife_prediction_after := 0
var hammer := 0
var fan := false
var dual_click_until := -1
var correction := Vector3.ZERO
var previous_prediction := Vector3.ZERO
var interpolation_tick := -1.0
var buffer_ticks := 7.0

# Respond quickly to late snapshots, decay the extra delay slowly.
static func adapt_buffer(previous: float, gap_ms: float) -> float:
	var requested := clampf(3.0 + gap_ms * 0.06,5.0,10.0)
	return lerpf(previous,requested,0.55 if requested > previous else 0.035)
var slot_mask := Equipment.ALL
var loadout: Array = Equipment.DEFAULT.duplicate()
var block_fire_until_release := false
var map_id := 0
var local_quad: Dictionary = {}
var previous_quad: Dictionary = {}
var quad_angle_error := Quaternion.IDENTITY
var rendered_quad: Dictionary = {}
var aim_kick := Vector2.ZERO
var pattern_step := 0
var aim_pressure := 0.0
var predicted_shot_count := 0
var last_look_ms := 0
var round_number := 0

func _ready() -> void:
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_lost)
	view = Presentation.instantiate()
	add_child(view)
	updates.name = "Updates"
	add_child(updates)
	updates.progress_changed.connect(func(message: String) -> void: view.set_status(message, false, true))
	updates.check_finished.connect(finish_connection)
	var reconnect := updates.reconnect_after_update()
	if not reconnect.is_empty():
		server_address = str(reconnect.get("address", ""))
		server_port = int(reconnect.get("port", 0))
		if not server_address.is_empty() and server_port >= 1024 and server_port <= 65535:
			view.address.text = server_address
			view.port.value = server_port
			view.set_status("Переподключение после обновления…", false, true)
			connect_to_server.call_deferred(server_address, server_port)
	else:
		var error := updates.launch_message()
		if not error.is_empty():
			view.set_status(error, false)

func _physics_process(_delta: float) -> void:
	if connected and not room_code.is_empty() and not local.is_empty() and not finished:
		predict()

func connect_to_server(address: String, port: int) -> void:
	updates.cancel()
	connected = false
	connection_deadline = 0
	ping_refresh = 0.0
	view.set_ping()
	server_address = address
	server_port = port
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_client(address, port, UpdateClient.NETWORK_CHANNELS)
	if result == OK:
		connection_deadline = Time.get_ticks_msec() + CONNECTION_TIMEOUT_MS
		multiplayer.multiplayer_peer = peer
	else:
		push_warning("Connection to %s:%d failed: %s" % [address, port, error_string(result)])
		view.set_status("Не удалось подключиться: %s" % error_string(result), false)

func _connected() -> void:
	connection_deadline = 0
	updates.check_server(server_address, server_port)

func finish_connection(message: String) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	connected = true
	view.set_status(message, true)
	directory_request.rpc_id(1)

func _connection_failed() -> void:
	push_warning("No ENet response from %s:%d" % [server_address, server_port])
	_lost("Сервер не ответил. Проверьте адрес и UDP-порт.")

func _lost(message: String = "Соединение с сервером потеряно") -> void:
	updates.cancel()
	connected = false
	connection_deadline = 0
	view.set_ping()
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	reset_match()
	view.show_rooms([])
	view.set_status(message, false)

func _on_room_reply(code: String, token: int, message: String, allowed: int, selected_map: int) -> void:
	reset_match()
	if code.is_empty():
		view.set_status(message, connected)
		return
	if selected_map < 0 or selected_map >= Arena.MAP_NAMES.size():
		room_request.rpc_id(1, 0, "", 0, 0, 0, 0)
		view.set_status("Обновите клиент, чтобы играть на этой карте", connected)
		return
	room_code = code
	generation = token
	slot_mask = allowed
	map_id = selected_map
	view.enter_room(code, allowed, loadout, selected_map)

func _on_receive_rooms(listings: Array) -> void:
	view.show_rooms(listings)

func _on_receive_snapshot_part(token: int, header: PackedInt32Array, part: PackedByteArray) -> void:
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
			air_tuck = bool(equipment & 16), burning = bool(equipment & 32), pressure = 0.0, cycle_remaining = 0,
			vss_auto = bool(equipment & 64),
			glock_burst = bool(equipment & 128),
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
					3: view.show_blast(from,detail,hit)
					4: view.projectile_impact(subject, detail, from, hit)
					5: view.show_death(subject, from, hit)
					6: view.begin_throw(subject, detail, age, hit.x > 0.5)
					7: view.shell_inserted(from, subject == own_id)
					8: view.throw_gestures.erase(subject)
					9: view.flash_burst(from)
					10: view.repair_sparks(from)
					Knife.SWING_EVENT: view.begin_knife(subject, detail != 0, age, from, subject == own_id)
					Knife.IMPACT_EVENT: view.knife_impact(from, hit, detail != 0)
					Knife.WALL_EVENT: view.knife_wall(from, hit)

	if read.get_available_bytes() >= quads.size() * 12:
		for quad: Dictionary in quads.values():
			quad.velocity = Vector2(read.get_16(), read.get_16()) * 0.001
			quad.turn_rate = read.get_16() * 0.001
			quad.pitch_rate = read.get_16() * 0.001
			quad.roll_rate = read.get_16() * 0.001
			quad.steer = read.get_16() * 0.001
	if read.get_available_bytes() >= actors.size() * 2:
		for actor: Dictionary in actors.values():
			actor.pressure = read.get_u8() / 255.0
			actor.pattern_step = read.get_u8()
	if read.get_available_bytes() >= actors.size():
		for actor: Dictionary in actors.values():
			actor.cycle_remaining = read.get_u8()
	for actor: Dictionary in actors.values():
		var supplies := read.get_u8()
		actor.grenades_left = supplies & 3
		actor.dual_left = bool(supplies & 16)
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

	var mode := Rules.CONQUEST
	var team_deaths := Vector2i.ZERO
	var podium := []
	supports_fire_mode = read.get_available_bytes() >= 6
	if supports_fire_mode:
		mode = clampi(read.get_u8(), 0, Rules.NAMES.size() - 1)
		team_deaths = Vector2i(read.get_u16(), read.get_u16())
		var count_places := mini(read.get_u8(), 3)
		for _place in range(mini(count_places, floori(read.get_available_bytes() / 10.0))):
			podium.append([read.get_32(), read.get_u16(), read.get_16(), read.get_u16()])
		if mode == Rules.DEATHMATCH and read.get_available_bytes() >= packs.size() * 4:
			for supply: Dictionary in packs.values():
				supply.owner = read.get_32()
	if read.get_available_bytes() >= actors.size() * 4:
		for actor: Dictionary in actors.values():
			actor.fall_spin = Vector3(read.get_8(), read.get_8(), read.get_8()) / 27.0
			actor.fall_force = read.get_u8() / 255.0
	if read.get_available_bytes() >= actors.size() * 7:
		for actor: Dictionary in actors.values():
			actor.impact_segment = read.get_u8()
			actor.impact_offset = Vector3(read.get_8(), read.get_8(), read.get_8()) / 120.0
			actor.impact_dir = Vector3(read.get_8(), read.get_8(), read.get_8()) / 120.0
	if read.get_available_bytes() >= actors.size():
		for actor: Dictionary in actors.values():
			actor.body_hit = read.get_u8()
	if read.get_available_bytes() > 0:
		var waves := mini(read.get_u8(), floori(read.get_available_bytes() / 23.0))
		for _wave in waves:
			var id := read.get_32()
			var origin := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
			var feet := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
			var motion := Vector3(read.get_16(), read.get_16(), read.get_16()) * 0.01
			var power := read.get_u8() / 255.0
			if actors.has(id):
				actors[id].blast_origin = origin
				actors[id].blast_feet = feet
				actors[id].blast_motion = motion
				actors[id].blast_power = power
	if map_id == Arena.DISTRICT:
		var size := ceili(Arena.District.panes.size()/8.0)
		if read.get_available_bytes() < size:
			return
		view.sync_glass(read.get_data(size)[1])
		view.district_time(tick)
	if read.get_available_bytes()>0:
		var bodies := mini(read.get_u8(),floori(read.get_available_bytes()/74.0))
		for _body in bodies:
			var id := read.get_32()
			if not actors.has(id):
				return
			var bones: Array[Transform3D] = []
			for _segment in 10:
				var offset := Vector3(read.get_8(),read.get_8(),read.get_8())/60.0
				var rotation := Quaternion(read.get_8(),read.get_8(),read.get_8(),read.get_8())
				if rotation.length_squared()<1:
					return
				bones.append(Transform3D(Basis(rotation.normalized()),actors[id].p+offset))
			actors[id].bones = bones
	finished = winner >= 0
	if frames.is_empty():
		buffer_ticks = 7.0
	else:
		buffer_ticks = adapt_buffer(buffer_ticks,(Time.get_ticks_usec()-int(frames.back().time))/1000.0)
	frames.append({tick = tick, actors = actors, grenades = grenades, quads = quads, time = Time.get_ticks_usec()})
	while frames.size() > 10:
		frames.pop_front()
	reconcile(actors[own_id], ack, quads)
	if local.cycle_remaining > 0:
		next_feedback = maxi(next_feedback, ack + local.cycle_remaining)
	view.sync_weapon_cycle(local.weapon, local.cycle_remaining, ack, local.shots_fired, local.dual_left)
	local.respawn_left = respawn_left
	view.set_match_mode(mode)
	view.update_hud(local, score, flags, winner, seconds_left, team_deaths, podium)
	if view.scoreboard.visible:
		view.update_scoreboard(actors, own_id)
	view.sync_zones(zones)
	view.sync_packs(packs, local.team)

func _on_combat_feedback(token: int, kind: int, heading: float, damages: int) -> void:
	if token == generation and not room_code.is_empty():
		view.combat_feedback(kind, heading, damages)

func _on_elimination(token: int, entry: Array) -> void:
	if token == generation and not room_code.is_empty():
		view.show_elimination(entry, multiplayer.get_unique_id())

func reconcile(authority: Dictionary, ack: int, quads: Dictionary) -> void:
	acknowledged_command = ack
	var fresh: bool = local.is_empty() or local.life != authority.life
	var old_position: Vector3 = authority.p if fresh else local.p
	var old_quad := local_quad
	while not pending.is_empty() and pending.front()[0] <= ack:
		pending.pop_front()
	if fresh:
		dual_click_until = -1
		vss_auto_selected = authority.vss_auto
		glock_burst_selected = authority.glock_burst
		predicted_burst_left = 0
		yaw = authority.yaw
		pitch = authority.pitch
		weapon_slot = Equipment.slot_for(authority.weapon)
		prone = false
		correction = Vector3.ZERO
		previous_prediction = authority.p
		predicted_shot_count = authority.shots_fired
		aim_kick = authority.kick
		aim_pressure = authority.pressure
		pattern_step = authority.pattern_step
	else:
		if map_id == Arena.TRENCH_MAP and authority.mount < 0 and authority.mount != local.mount:
			yaw = authority.yaw
			pitch = authority.pitch
		var replay_kick: Vector2 = authority.kick
		var replay_pressure: float = authority.pressure
		var replay_step: int = authority.pattern_step
		predicted_shot_count = authority.shots_fired
		for command: Array in pending:
			replay_kick = Equipment.recover_kick(replay_kick,authority.weapon)
			replay_pressure = Equipment.recover_pressure(replay_pressure,authority.weapon)
			if command.size() < 7 or command[6].is_empty():
				continue
			var shot: Array = command[6]
			if shot[0] != authority.weapon:
				continue
			replay_step = 1 if replay_pressure <= 0.0 else replay_step + 1
			replay_kick = Equipment.add_kick(replay_kick,shot[0],replay_step,shot[1],shot[2],replay_pressure)
			replay_pressure = Equipment.shot_pressure(replay_pressure)
			predicted_shot_count += 1
		aim_kick = replay_kick
		aim_pressure = replay_pressure
		pattern_step = replay_step
	local = authority.duplicate()
	local.vss_auto = vss_auto_selected
	local.glock_burst = glock_burst_selected
	local.fan = fan
	local_quad = {}
	if local.mount > 0 and local.seat == 0 and quads.has(local.mount):
		local_quad = quads[local.mount].duplicate()
	if local.down or local.hp<=0:
		correction = Vector3.ZERO
		previous_prediction = local.p
	elif local.hp > 0 and not fresh and not finished:
		for cmd: Array in pending:
			simulate_input(cmd[1], cmd[2])
		var error: Vector3 = old_position - local.p
		correction = (correction + error).limit_length(1.0) if error.length() < 1.8 else Vector3.ZERO
		previous_prediction -= error
	else:
		previous_prediction = local.p
	if not local_quad.is_empty() and local_quad.id == old_quad.get("id", 0) and not fresh:
		var before := Vehicle.orientation(old_quad).get_rotation_quaternion()
		var predicted := Vehicle.orientation(local_quad).get_rotation_quaternion()
		var error := (before * predicted.inverse()).normalized()
		var total := (quad_angle_error * error).normalized()
		var angle := Quaternion.IDENTITY.angle_to(total)
		quad_angle_error = Quaternion.IDENTITY.slerp(total, minf(1.0, 0.7 / maxf(angle, 0.001)))
		if not previous_quad.is_empty():
			Vehicle.set_orientation(previous_quad, Basis(error.inverse()) * Vehicle.orientation(previous_quad))
	else:
		previous_quad = local_quad.duplicate()
		quad_angle_error = Quaternion.IDENTITY

func reset_match() -> void:
	knife_buttons = 0
	knife_prediction_after = 0
	room_code = ""
	generation = 0
	vss_auto_selected = false
	glock_burst_selected = false
	predicted_burst_left = 0
	supports_fire_mode = false
	command_id = 0
	acknowledged_command = 0
	sent = 0
	last_shot = 0
	jump_pressed = false
	grenade_pressed = false
	finished = false
	next_feedback = 0
	trigger_held = false
	hammer = 0
	fan = false
	dual_click_until = -1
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
	quad_angle_error = Quaternion.IDENTITY
	rendered_quad.clear()
	aim_kick = Vector2.ZERO
	aim_pressure = 0.0
	predicted_shot_count = 0
	round_number = 0
	if is_instance_valid(view):
		view.leave_room()

func _input(event: InputEvent) -> void:
	if view.settings_panel.visible:
		if view.settings_panel.handle_event(event):
			get_viewport().set_input_as_handled()
		return
	if event.is_pressed() and not event.is_echo() and Preferences.event_for(event,"fullscreen"):
		Preferences.values.fullscreen = not Preferences.values.fullscreen
		Preferences.save()
		view.apply_preferences()
		get_viewport().set_input_as_handled()
		return
	if room_code.is_empty():
		return
	if event.is_pressed() and not event.is_echo() and not view.pause_panel.visible \
			and (Preferences.event_for(event,"map") or (view.tactical_open and Preferences.event_for(event,"pause"))):
		view.toggle_tactical(not view.tactical_open)
		get_viewport().set_input_as_handled()
		return
	if Preferences.event_for(event,"scores") and not view.pause_panel.visible:
		view.scoreboard.visible = event.is_pressed()
		if event.is_pressed() and not frames.is_empty():
			view.update_scoreboard(frames.back().actors, multiplayer.get_unique_id())
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if room_code.is_empty() or local.is_empty() or view.settings_panel.visible:
		return
	if event.is_pressed() and not event.is_echo() and Preferences.event_for(event,"pause"):
		view.toggle_pause()
		return
	if local.hp <= 0:
		if not view.tactical_open and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			request_deploy()
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if (event.is_pressed() and not event.is_echo() and Preferences.event_for(event,"fire")
			and local.weapon == Equipment.DUAL and not block_fire_until_release):
		dual_click_until = command_id + 3 + int(local.raise_ticks)
	if event is InputEventMouseMotion:
		last_look_ms = Time.get_ticks_msec()
		var sensitivity := ADS_SENSITIVITY if Preferences.pressed("aim") else LOOK_SENSITIVITY
		if Preferences.pressed("aim") and local.weapon in Equipment.SNIPERS:
			sensitivity = 0.00088 if local.weapon == Equipment.AWP else 0.00121
		elif Preferences.pressed("aim") and local.weapon == Equipment.VSS:
			sensitivity = 0.00175
		sensitivity *= float(Preferences.values.sensitivity)
		if Preferences.pressed("aim") and local.weapon != Equipment.KNIFE:
			sensitivity *= float(Preferences.values.ads)
		var vertical_sign := -1.0 if Preferences.values.invert_y else 1.0
		yaw = wrapf(yaw - event.screen_relative.x * sensitivity, -PI, PI)
		pitch = clampf(pitch - event.screen_relative.y * sensitivity * vertical_sign, -1.45, 1.45)
		if local.ladder != 0:
			yaw = clampf(yaw, -0.92, 0.92)
			pitch = clampf(pitch, -1.05, 0.95)
		elif local.mount < 0 and map_id == Arena.TRENCH_MAP:
			var look := Arena.clamp_gun_look(-local.mount - 1, yaw, pitch)
			yaw = look.x
			pitch = look.y
	elif event.is_pressed() and not event.is_echo():
		for index in 5:
			if Preferences.event_for(event,["primary","sidearm","utility","special","knife"][index]):
				weapon_slot = index
				return
		if Preferences.event_for(event,"prone"):
			prone = not prone
		elif Preferences.event_for(event,"crouch") or Preferences.event_for(event,"crouch_alt"):
			prone = false
		elif Preferences.event_for(event,"jump"):
			jump_pressed = true
		elif Preferences.event_for(event,"throw"):
			grenade_pressed = true
		elif Preferences.event_for(event,"fire_mode"):
			if supports_fire_mode and local.weapon == Equipment.VSS:
				vss_auto_selected = not vss_auto_selected
				local.vss_auto = vss_auto_selected
				view.update_weapon_label(local)
			elif supports_fire_mode and local.weapon == Equipment.GLOCK:
				glock_burst_selected = not glock_burst_selected
				local.glock_burst = glock_burst_selected
				view.update_weapon_label(local)
			elif local.weapon == Equipment.REVOLVER:
				fan = not fan
				local.fan = fan
				view.update_weapon_label(local)
		elif Preferences.event_for(event,"use"):
			interact_request.rpc_id(1, generation, Vector2(yaw, pitch))

func request_deploy() -> void:
	if not connected or room_code.is_empty() or local.is_empty() or local.hp > 0 or finished:
		return
	if view.pause_panel.visible or local.get("respawn_left", 1) > 0:
		return
	loadout = view.selected_loadout()
	block_fire_until_release = true
	deploy_request.rpc_id(1, generation, local.life, loadout, view.selected_team(), view.selected_spawn())

func predict() -> void:
	Arena.select_map(map_id)
	if weapon_slot != Equipment.KNIFE_SLOT and (slot_mask & (1 << weapon_slot)) == 0:
		weapon_slot = 0 if slot_mask & 1 else 1
	var keys: int = [0, Arena.SIDEARM, Arena.LAUNCHER | Arena.SIDEARM, Arena.LAUNCHER, Arena.KNIFE][weapon_slot]
	if not Preferences.pressed("fire"):
		block_fire_until_release = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and local.hp > 0:
		var movement := ["forward","back","left","right","sprint","crouch"]
		for index in movement.size():
			if Preferences.pressed(movement[index]):
				keys |= 1 << index
		if Preferences.pressed("reload"):
			keys |= Arena.RELOAD
		if Preferences.pressed("crouch_alt"):
			keys |= Arena.CROUCH
		if keys & Arena.CROUCH:
			prone = false
		if prone:
			keys |= Arena.PRONE
		if local.weapon == Equipment.DUAL:
			if weapon_slot != 1 or local.reload or local.equip_remaining > 0 or local.down or local.recover:
				dual_click_until = -1
			if command_id + 1 <= dual_click_until:
				keys &= ~Arena.RUN
			if command_id + 1 <= dual_click_until and command_id + 1 >= next_feedback and not trigger_held and local.raise_ticks <= 1:
				keys |= Arena.FIRE
				dual_click_until = -1
		elif Preferences.pressed("fire") and not block_fire_until_release:
			keys |= Arena.FIRE
		if Preferences.pressed("aim"):
			keys |= Arena.AIM
		if Preferences.pressed("lean_left"):
			keys |= Arena.LEAN_LEFT
		if Preferences.pressed("lean_right"):
			keys |= Arena.LEAN_RIGHT
		if jump_pressed or (local.mount > 0 and Preferences.pressed("jump")):
			keys |= Arena.JUMP
		if grenade_pressed:
			keys |= Arena.GRENADE
	jump_pressed = false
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
	predict_knife(weapon, keys)
	var tube := weapon in Equipment.SHOTGUNS
	if (weapon != Equipment.GLOCK or local.weapon != weapon or was_incapacitated or local.hp <= 0 or local.ladder != 0
			or local.reload or keys & Arena.GRENADE or (local.mount > 0 and local.seat == 0)):
		predicted_burst_left = 0
	var predicted_shot: Array = []
	var available := int(local.ammo) - maxi(0, predicted_shot_count - int(local.shots_fired))
	var wants_shot := predicted_burst_left > 0 or (firing and (Equipment.automatic(weapon, vss_auto_selected) or not trigger_held))
	if weapon == Equipment.REVOLVER and not fan:
		hammer = hammer+1 if firing and command_id>=next_feedback and local.weapon==weapon and not local.reload and local.equip_remaining<=0 and not was_incapacitated and local.raise_ticks==0 and not local.ladder else 0
		wants_shot = hammer>=Equipment.HAMMER_TICKS
	else:
		hammer = 0
	if weapon not in Equipment.TOOLS and wants_shot and command_id >= next_feedback \
			and not was_incapacitated and local.raise_ticks == 0 and local.equip_remaining <= 0 \
			and local.weapon == weapon and local.hp > 0 and local.down == 0 and local.recover == 0 and local.ladder == 0 \
			and command_id - acknowledged_command <= 20 \
			and available > 0 \
			and (tube or (not local.reload and ((keys & Arena.RELOAD) == 0 or predicted_burst_left > 0))):
		var interval := Equipment.FAN_TICKS if weapon == Equipment.REVOLVER and fan else Equipment.fire_interval(weapon, vss_auto_selected, predicted_shot_count)
		if ((local.mount <= 0 or local.seat == 1) and not (keys & Arena.GRENADE)
				and not view.throw_gestures.has(multiplayer.get_unique_id())):
			if weapon == Equipment.GLOCK and (glock_burst_selected or predicted_burst_left > 0):
				if predicted_burst_left == 0:
					predicted_burst_left = mini(Equipment.GLOCK_BURST_SIZE, available)
				predicted_burst_left -= 1
				interval = Equipment.burst_delay(predicted_burst_left)
			var spread := Equipment.spread(weapon, bool(keys & Arena.AIM), local.stance, local.planar.length(),
				local.mount == 0 and not Arena.grounded_at(local.p, local.v), aim_kick,aim_pressure,fan)
			var pattern := Equipment.spread_offset(spread,
				hash(Vector3i(multiplayer.get_unique_id(), command_id, predicted_shot_count)))
			view.local_fire(weapon, command_id, local, yaw + aim_kick.x + pattern.x, pitch + aim_kick.y + pattern.y, yaw)
			predicted_shot = [weapon, bool(keys & Arena.AIM), local.stance]
			predicted_shot_count += 1
			pattern_step = 1 if aim_pressure <= 0.0 else pattern_step + 1
			aim_kick = Equipment.add_kick(aim_kick, weapon, pattern_step, bool(keys & Arena.AIM), local.stance, aim_pressure)
			aim_pressure = Equipment.shot_pressure(aim_pressure)
		next_feedback = command_id + interval
	if local.raise_ticks == 0:
		trigger_held = firing
	var alternate_fire := fan if weapon == Equipment.REVOLVER else glock_burst_selected if weapon == Equipment.GLOCK else (weapon == Equipment.VSS and vss_auto_selected)
	pending.append([command_id, keys, yaw, pitch, supports_fire_mode and alternate_fire, maxi(0, roundi(interpolation_tick * 4.0)), predicted_shot])
	if pending.size() > CLIENT_HISTORY:
		pending.pop_front()
	sent += 1
	if sent % 2 != 0 and not wants_shot:
		return
	var packet := StreamPeerBuffer.new()
	for index in range(maxi(0, pending.size() - 6), pending.size()):
		var cmd: Array = pending[index]
		packet.put_u32(cmd[0])
		packet.put_u16(cmd[1] & 0xFFFF)
		packet.put_16(roundi(wrapf(cmd[2], -PI, PI) * 32767 / PI))
		packet.put_16(Equipment.encode_pitch(cmd[3], cmd[4]))
		packet.put_u32(cmd[5] | (Knife.INPUT_STAMP_BIT if cmd[1] & Arena.KNIFE else 0))
	receive_input.rpc_id(1, generation, packet.data_array)

func predict_knife(weapon: int, keys: int) -> void:
	var buttons := keys & (Arena.FIRE | Arena.AIM) if weapon == Equipment.KNIFE else 0
	if (buttons != 0 and buttons != knife_buttons and command_id >= knife_prediction_after
			and local.weapon == Equipment.KNIFE and local.hp > 0 and not local.down and not local.recover
			and local.mount == 0 and local.ladder == 0 and local.equip_remaining <= 0):
		var heavy := bool(buttons & Arena.AIM)
		knife_prediction_after = command_id + Knife.duration(heavy, true)
		view.begin_knife(multiplayer.get_unique_id(), heavy, 0.0, Arena.sight_position(local, yaw), true, true)
	knife_buttons = buttons

func simulate_input(keys: int, heading: float) -> void:
	if local.down > 0:
		return
	if not local_quad.is_empty():
		Vehicle.step(local_quad, keys)
		local.p = Vehicle.seat(local_quad, false)
	elif local.mount == 0:
		var previous: Vector3 = local.p
		Arena.move(local, keys, heading, view.glass_bits)
		if not frames.is_empty() and not frames.back().quads.is_empty():
			Vehicle.block_walk(local, previous, frames.back().quads)

func _process(delta: float) -> void:
	view.refresh_fps(delta)
	if connection_deadline > 0 and Time.get_ticks_msec() >= connection_deadline:
		_connection_failed()
	if connected:
		ping_refresh -= delta
		if ping_refresh <= 0.0:
			ping_refresh = 1.0
			var network := multiplayer.multiplayer_peer as ENetMultiplayerPeer
			if network != null and network.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
				var server := network.get_peer(1)
				if server != null:
					view.set_ping(roundi(server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
	if frames.is_empty():
		return
	if view.scoreboard.visible and not Preferences.pressed("scores"):
		view.scoreboard.hide()
	Arena.select_map(map_id)
	var newest: Dictionary = frames.back()
	var elapsed := (Time.get_ticks_usec() - int(newest.time)) / 1000000.0
	var desired := float(newest.tick) - buffer_ticks + minf(elapsed * 60, 3.0)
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
	correction *= exp(-delta * lerpf(10.0,18.0,smoothstep(0.08,0.60,correction.length())))
	quad_angle_error = quad_angle_error.slerp(Quaternion.IDENTITY, 1.0 - exp(-delta * 14.0))
	var fraction := Engine.get_physics_interpolation_fraction()
	var predicted_offset: Vector3 = (previous_prediction - local.p) * (1.0 - fraction)
	var visual_quad := local_quad.duplicate()
	if not visual_quad.is_empty():
		visual_quad.p += correction + predicted_offset
		var basis := Vehicle.orientation(local_quad)
		if not previous_quad.is_empty():
			basis = Vehicle.orientation(previous_quad).slerp(basis, fraction)
		Vehicle.set_orientation(visual_quad, Basis(quad_angle_error) * basis)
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
	Vehicle.set_orientation(quad, Vehicle.orientation(rendered_quad).slerp(Vehicle.orientation(quad), weight))
	rendered_quad = quad.duplicate()
