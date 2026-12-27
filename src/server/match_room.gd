extends RefCounted

const HitRegions = preload("res://src/shared/entities/hit_regions.gd")
const Arena = preload("res://src/shared/arena.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const Layout = preload("res://src/shared/maps/construction_layout.gd")
const Forest = preload("res://src/shared/maps/forest_layout.gd")
const Knife = preload("res://src/shared/entities/knife.gd")
const Vehicle = preload("res://src/shared/entities/vehicle_sim.gd")
const Fields = preload("res://src/shared/entities/fields.gd")
const Grenade = preload("res://src/shared/entities/grenade_flight.gd")
const Navigation = preload("res://src/server/navigation.gd")
const Rules = preload("res://src/shared/match_rules.gd")
const DeathmatchSpawns = preload("res://src/server/deathmatch_spawns.gd")
const INTERMISSION_TICKS := 9 * 60
const PACK_LIFETIME := 2100
const PACK_INTERVAL := 30
const MED_BUDGET := 96
const AMMO_BUDGET := 96
const BOT_GRENADE_INTERVAL := 6 * 60
const KILL_CHAIN_TICKS := 8 * 60
const BOT_HEARD_GOAL := 29
const BOT_COVER_GOAL := 30
const BOT_SEARCH_GOAL := 31
const BOT_HUNT_GOAL := 32
const BOT_PACK_GOAL := 33
const BOT_REPAIR_GOAL := 34
const BOT_SPRAY_WEAPONS := [0, Equipment.M4, Equipment.M4A4, Equipment.VSS, Equipment.UMP, Equipment.MG3, Equipment.MG, Equipment.P90, Equipment.MAC10]
const BURN_INTERVAL := 24

var actors: Dictionary = {}
var members: Dictionary = {}
var owners := PackedInt32Array()
var progress := PackedFloat32Array()
var score := PackedInt32Array([0, 0])
var team_deaths := PackedInt32Array([0, 0])
var podium: Array = []
var winner := -1
var round_number := 1
var round_started := 0
var restart_at := 0
var tick := 0
const HitHistory = preload("res://src/server/hit_history.gd")
var hit_history := HitHistory.new()
const BodyWorld = preload("res://src/server/body_world.gd")
var body_world: BodyWorld
var player_limit: int
var mode: int
var round_ticks: int
var next_bot := -1
var shots: Array = []
var shot_id := 0
var projectiles: Array = []
var feedback: Array = []
var eliminations: Array = []
var first_blood := false
var grenades: Array = []
var grenade_id := 0
var next_callsign := 0
var slot_mask: int
var respawn_ticks: int
var zones: Array = []
var packs: Array = []
var broken := PackedByteArray()
var map_id: int
var vehicles: Dictionary = {}
var gun_seats: Dictionary = {}

func _init(capacity: int, seconds: int = 3, allowed: int = Equipment.ALL, chosen_map: int = 0,
		chosen_mode: int = Rules.CONQUEST, minutes: int = Rules.DEFAULT_MINUTES) -> void:
	player_limit = clampi(capacity, 1, Arena.MAX_ACTORS)
	mode = clampi(chosen_mode, 0, Rules.NAMES.size() - 1)
	round_ticks = clampi(minutes, 1, Rules.MAX_MINUTES) * 60 * 60
	slot_mask = allowed if allowed > 0 and allowed <= Equipment.ALL and (allowed & 3) != 0 else Equipment.ALL
	respawn_ticks = clampi(seconds, 0, 30) * 60
	map_id = clampi(chosen_map, 0, Arena.MAP_NAMES.size() - 1)
	Arena.select_map(map_id)
	if map_id == Arena.DISTRICT:
		broken.resize(ceili(Arena.District.panes.size()/8.0))
	owners.resize(Arena.flags().size())
	owners.fill(-1)
	progress.resize(owners.size())
	if map_id == 1:
		for index in range(Forest.atv_spawns.size()):
			var at: Vector2 = Forest.atv_spawns[index]
			var yaw := Forest.atv_headings[index]
			var point := Vector3(at.x, 0, at.y)
			point.y = Vehicle.ground_wheels(point, yaw)
			vehicles[index + 1] = Vehicle.make(index + 1, point, yaw)

func join(peer: int) -> void:
	Arena.select_map(map_id)
	if members.has(peer) or members.size() >= player_limit:
		return
	var team := smaller_team()
	if actors.size() >= player_limit:
		var replaced := find_bot(team)
		if replaced == 0:
			replaced = find_bot(1 - team)
		if replaced != 0:
			remove_bot(replaced)
	members[peer] = true
	var actor := spawn(peer, team)
	actor.hp = 0
	actor.waiting = true
	actor.respawn = tick
	actors[peer] = actor
	fill_bots()

func deploy(peer: int, life: int, loadout: Array, requested_team: int = -1, spawn_choice: int = Arena.SPAWN_AUTO) -> void:
	Arena.select_map(map_id)
	var actor: Dictionary = actors.get(peer, {})
	if (winner >= 0 or actor.is_empty() or actor.hp > 0 or actor.life != life
			or tick < actor.respawn or not Equipment.valid_loadout(loadout) or requested_team < -1 or requested_team > 1):
		return
	actor.loadout = loadout.duplicate()
	var team: int = actor.team if requested_team < 0 or mode == Rules.DEATHMATCH else requested_team
	actors[peer] = spawn(peer, team, actor, spawn_choice)
	if team != actor.team:
		fill_bots()

func leave(peer: int) -> void:
	Arena.select_map(map_id)
	if actors.has(peer):
		dismount(peer, actors[peer], false)
	members.erase(peer)
	actors.erase(peer)
	if not members.is_empty():
		fill_bots()

func fill_bots() -> void:
	var humans := [0, 0]
	var bots := [0, 0]
	for id: int in actors:
		var team: int = actors[id].team
		if id < 0:
			bots[team] += 1
		else:
			humans[team] += 1
	var total := player_limit
	if mode == Rules.DEATHMATCH:
		while actors.size() < total:
			actors[next_bot] = spawn(next_bot, 0)
			next_bot -= 1
		return
	var blue := clampi(total / 2 + int(total % 2 == 1 and humans[0] > humans[1]), humans[0], total - humans[1])
	var wanted := [blue - humans[0], total - blue - humans[1]]
	for team in [0, 1]:
		while bots[team] > wanted[team]:
			var bot := find_bot(team)
			if bots[1 - team] < wanted[1 - team]:
				var old: Dictionary = actors[bot]
				dismount(bot, old, false)
				actors[bot] = spawn(bot, 1 - team, old)
				bots[1 - team] += 1
			else:
				remove_bot(bot)
			bots[team] -= 1
	for team in [0, 1]:
		while bots[team] < wanted[team]:
			actors[next_bot] = spawn(next_bot, team)
			next_bot -= 1
			bots[team] += 1

func smaller_team() -> int:
	if mode == Rules.DEATHMATCH:
		return 0
	var balance := 0
	for peer: int in members:
		balance += 1 if actors[peer].team == 0 else -1
	return 0 if balance <= 0 else 1

func find_bot(team: int) -> int:
	var candidate := 0
	for id: int in actors:
		if id < 0 and actors[id].team == team:
			candidate = id
			if actors[id].hp <= 0:
				return id
	return candidate

func remove_bot(id: int) -> void:
	dismount(id, actors[id], false)
	actors.erase(id)

func spawn(id: int, team: int, old: Dictionary = {}, spawn_choice: int = Arena.SPAWN_AUTO) -> Dictionary:
	var base := spawn_position(id, team, spawn_choice)
	if old.is_empty():
		next_callsign += 1
	var kit: Array = old.get("loadout", Equipment.DEFAULT)
	if id < 0:
		var primary: Array = Equipment.SLOTS[0]
		var secondary: Array = Equipment.SLOTS[1]
		var utility: Array = Equipment.HAND_GRENADES
		kit = [primary[posmod(id + floori(tick / 90.0), primary.size())], secondary[posmod(id, secondary.size())],
			utility[posmod(-id - 1 + floori(tick / 1800.0), utility.size())], Equipment.LAUNCHER]
		match posmod(-id - 1, 7):
			0: kit[3] = Equipment.MED_PACK
			1: kit[3] = Equipment.AMMO_PACK
			2: kit[3] = Equipment.DRILL if not vehicles.is_empty() else Equipment.MED_PACK
			3: kit[2] = Equipment.AMMO_PACK
			4: kit[2] = Equipment.MED_PACK
	var enabled := []
	for slot in [2, 3]:
		if slot_mask & (1 << slot):
			enabled.append(Equipment.selection(kit, slot))
	var base_yaw := -1.0 if team == 0 else 2.1
	if not Rules.uses_flags(mode):
		base_yaw = randf_range(-PI, PI)
	elif map_id == Arena.DISTRICT:
		base_yaw = -PI/2 if team == 0 else PI/2
	elif map_id != 1:
		base_yaw = 0.0 if team == 0 else PI
	return {
		p = base, v = 0.0, stance = 0, team = team, down = 0, drift = Vector2.ZERO,
		recover = 0, quiet_ticks = 0, fall_yaw = 0.0, fall_spin = Vector3.ZERO, fall_force = 0.0, impact_segment = HitRegions.NONE, impact_offset = Vector3.ZERO, impact_dir = Vector3.ZERO, body_hit = 0, blast_tick = -1000, corpse_hit_after = 0, crouch_after = 0, high_angle_until = 0, sprint = false, raise_ticks = 0,
		planar = Vector2.ZERO, lean = 0.0, chain = 0, last_kill = -1000,
		yaw = base_yaw, pitch = 0.0, hp = 100,
		ack = old.get("ack", 0), inbox = old.get("inbox", {}), gap = 0,
		callsign = old.get("callsign", "%s %02d" % ["Бот" if id < 0 else "Боец", next_callsign]),
		number = old.get("number", next_callsign), kills = old.get("kills", 0), deaths = old.get("deaths", 0),
		assists = old.get("assists", 0), contributors = {},
		last_keys = 0, last_command_tick = -10,
		weapon = Equipment.first_weapon(kit, slot_mask), loadout = kit.duplicate(),
		magazines = Equipment.CAPACITY.duplicate(), reserve = Equipment.RESERVE.duplicate(), reload = 0, cooldown = 0,
		equip_until = 0,
		respawn = 0, waiting = false, life = old.get("life", 0) + 1, fire_held = false, hammer = 0, fan = false, shell_wait_fire = false,
		vss_auto = old.get("vss_auto", false) if id > 0 else false,
		glock_burst = old.get("glock_burst", false) if id > 0 else false, burst_left = 0, dual_left = false,
		path = PackedVector3Array(), nav_goal = -1, aim_after = 0, target = 0,
		bot_ready_at = tick + posmod(id * 17, 28),
		nav_point = Vector3.ZERO, nav_check = 0, nav_probe = base, route_epoch = -1, approach = Vector3.ZERO,
		station_flag = -1, station_defends = false, station = Vector3.ZERO, patrol_after = 0, patrol_leg = 0,
		objective = -1, objective_check = 0, flank = Vector3.ZERO, flank_until = 0, flanking = false,
		grenade_held = false, throw_buttons = 0,
		grenades_left = Equipment.MAX_GRENADES if (slot_mask & 4) and kit[2] in Equipment.HAND_GRENADES else 0,
		supplies_left = [int(Equipment.AMMO_PACK in enabled), int(Equipment.MED_PACK in enabled)],
		repair_vehicle = 0, grenade_resupply_at = 0, pack_heal_at = 0, pack_ammo_at = 0,
		throw_at = 0, throw_aim = Vector2.ZERO, throw_short = false, throw_medium = false, cycle_until = 0,
		throw_weapon = -1,
		fire_escape = Vector3.ZERO, fire_escape_until = 0, fire_escape_repath = 0,
		fire_detour = PackedVector3Array(), fire_detour_until = 0, fire_retry_at = 0,
		fire_jump_until = 0, fire_jump_yaw = 0.0,
		burn_left = 0.0, burn_speed = 0.0, in_fire_until = 0, burn_at = 0, burn_source = 0,
		bot_grenade_after = 0, flash_until = 0, flash_recover_until = 0, flash_retreat = Vector3.ZERO,
		hunt_at = 0, hunt_point = Vector3.ZERO,
		throw_target = 0, throw_target_life = 0,
		air_tuck = false, ladder = 0, ladder_down = false, mount = 0, seat = 0, drive_keys = 0, last_interact = -600,
		kick = Vector2.ZERO, pressure = 0.0, pattern_step = 0, shots_fired = 0, bot_seen = Vector3.ZERO, bot_seen_tick = -1000,
		bot_seen_id = 0, bot_seen_life = 0, saw_down = false, focus_until = 0,
		search_goal = Vector3.INF, search_stage = 0, aggression = randf_range(0.0, 1.0),
		rush_until = 0, rush_after = 0, spray_check = 0,
		reflex = randf_range(0.0, 1.0), turn_rate = 0.075, peek = {}, peek_after = 0,
		dodge = {}, flash_return = 0, gun_until = 0, gun_check = 0,
		notice_id = 0, notice_life = 0, notice_since = 0, notice_sample = -100,
		bot_aim_point = Vector3.ZERO, bot_aim_velocity = Vector2.ZERO,
		spray_until = 0, spray_after = 0, spray_switch = 0, spray_panic = false,
		support = {}, support_check = 0,
		impact_heading = 0.0, impact_after = 0, impact_until = 0,
		heard_heading = 0.0, heard_after = 0, heard_until = 0, heard_location = Vector3.ZERO, heard_check = 0,
		heard_commit_until = 0, heard_travel_after = 0,
		cover_point = Vector3.ZERO, cover_yaw = 0.0, cover_until = 0, cover_check = 0, cover_settled = false, under_fire_until = 0,
		smoke_goal = Vector3.ZERO, smoke_move_after = 0, smoke_move_until = 0,
		vehicle_goal = Vector3.ZERO, rally_after = 0, return_quad = 0,
		drive_avoid_until = 0,
	}

func spawn_position(id: int, team: int, spawn_choice: int = Arena.SPAWN_AUTO) -> Vector3:
	if mode == Rules.TEAM_DEATHMATCH and map_id == Arena.DISTRICT:
		return best_spawn(Arena.Maps.homes[map_id][team],team,32)
	if not Rules.uses_flags(mode):
		var point := best_spawn(DeathmatchSpawns.sample(18), team, 18)
		return point if point.is_finite() else Arena.base_spawn(team)
	var home: Array[Vector3] = []
	var spawns: Array = Arena.Maps.homes[map_id][team]
	for index in spawns.size():
		home.append(spawns[posmod(id+index,spawns.size())])
	if spawn_choice != Arena.SPAWN_AUTO:
		if spawn_choice >= 0 and spawn_choice < owners.size() and owners[spawn_choice] == team:
			var requested := best_spawn(flag_spawn_points(spawn_choice), team)
			if requested.is_finite():
				return requested
		var fallback := best_spawn(home, team)
		return fallback if fallback.is_finite() else home[0]
	var pool := home.duplicate()
	for index in range(owners.size()):
		if owners[index] == team:
			pool.append_array(flag_spawn_points(index))
	var best := best_spawn(pool, team, home.size())
	return best if best.is_finite() else home[0]

func flag_spawn_points(index: int) -> Array[Vector3]:
	return Arena.Maps.reinforcements[map_id][index]

func best_spawn(pool: Array[Vector3], team: int, base_count: int = 0) -> Vector3:
	var best := Vector3.INF
	var best_score := -INF
	for index in range(pool.size()):
		var point := pool[index]
		point.y = Arena.floor_height(point, point.y + 0.05)
		if Arena.body_blocked(point, Arena.body_height(0)):
			continue
		var eye := point + Vector3.UP * 1.56
		var score_here := 23.0 if index >= base_count else 0.0
		for actor: Dictionary in actors.values():
			if actor.hp <= 0:
				continue
			var distance := point.distance_to(actor.p)
			if mode != Rules.DEATHMATCH and actor.team == team:
				if distance < 1.8:
					score_here -= 9.0
				continue
			if distance < 7.0:
				score_here -= (7.0 - distance) * 13.0
			var enemy_eye: Vector3 = Arena.sight_position(actor, actor.yaw)
			if (Rules.uses_flags(mode) or distance < 52.0) and Arena.world_hit(enemy_eye, eye).is_equal_approx(eye):
				score_here -= 72.0 if index >= base_count else 50.0
		if score_here > best_score:
			best = point
			best_score = score_here
	return best

func enqueue(peer: int, packet: PackedByteArray, rtt_ms := 0) -> void:
	if not members.has(peer) or packet.is_empty() or packet.size() > Arena.INPUT_BYTES * 6 or packet.size() % Arena.INPUT_BYTES != 0:
		return
	var actor: Dictionary = actors[peer]
	var inbox: Dictionary = actor.inbox
	var latest := packet.decode_u32(packet.size() - Arena.INPUT_BYTES)
	if latest <= actor.ack:
		return
	var oldest := latest - int(float(packet.size()) / Arena.INPUT_BYTES) + 1
	for offset in range(0, packet.size(), Arena.INPUT_BYTES):
		if packet.decode_u32(offset) != oldest + int(float(offset) / Arena.INPUT_BYTES):
			return
	# After a slow room tick, discard stale input instead of locking out the new sequence.
	if latest - actor.ack > 12:
		for id: int in inbox.keys():
			if id < latest - 7:
				inbox.erase(id)
	for offset in range(0, packet.size(), Arena.INPUT_BYTES):
		var seq := packet.decode_u32(offset)
		if seq <= actor.ack or inbox.has(seq):
			continue
		var keys := packet.decode_u16(offset + 4)
		var yaw := packet.decode_s16(offset + 6) * PI / 32767.0
		var pitch := packet.decode_s16(offset + 8)
		var stamp := packet.decode_u32(offset + 10)
		if stamp & Knife.INPUT_STAMP_BIT:
			keys |= Arena.KNIFE
			stamp &= ~Knife.INPUT_STAMP_BIT
		var server_stamp := tick * HitHistory.UNITS_PER_TICK
		var budget := mini(HitHistory.MAX_REWIND, 10 + ceili(rtt_ms * 0.06)) * HitHistory.UNITS_PER_TICK
		if stamp > server_stamp or stamp < server_stamp - 120:
			stamp = 0
		elif stamp > 0:
			stamp = maxi(stamp, server_stamp - budget)
		inbox[seq] = [keys, yaw, Equipment.decode_pitch(pitch), absi(pitch) >= Equipment.FIRE_MODE_INPUT_OFFSET, stamp]

func enable_physics(parent: Node) -> void:
	body_world = BodyWorld.new()
	body_world.setup(parent,map_id)

func advance() -> void:
	Arena.select_map(map_id)
	tick += 1
	while not shots.is_empty() and tick - int(shots[0][1]) > 12:
		shots.pop_front()
	if winner >= 0:
		if tick >= restart_at and not members.is_empty():
			start_next_round()
		return
	for id: int in actors.keys():
		var actor: Dictionary = actors[id]
		var command := input_for(id, actor)
		actor.repair_vehicle = 0
		if actor.hp <= 0:
			if body_world == null and not actor.waiting and actor.down > 0 and actor.quiet_ticks < Arena.DOWN_SETTLE_TICKS + Arena.DOWN_REST_TICKS:
				Arena.move(actor, 0, actor.yaw)
			if id < 0 and tick >= actor.respawn:
				actors[id] = spawn(id, actor.team, actor)
			continue
		actor.kick = Equipment.recover_kick(actor.kick, actor.weapon)
		actor.pressure = Equipment.recover_pressure(actor.pressure, actor.weapon)
		if (id < 0 and actor.throw_at > 0 and actor.throw_weapon in Equipment.HAND_GRENADES
				and not bot_enemy_alive(actor, actor.throw_target, actor.throw_target_life)):
			actor.throw_at = 0
			event(8, id, 0, actor.p, Vector3.ZERO)
		var impact_speed: float = actor.v
		if command.is_empty():
			var held: int = actor.last_keys if tick - actor.last_command_tick <= 3 else 0
			if actor.mount == 0 and (body_world == null or not actor.down):
				walk_actor(actor, held & ~Arena.JUMP)
			else:
				actor.drive_keys = held
		else:
			step_actor(id, actor, command)
		if impact_speed < -Arena.FALL_KNOCK_SPEED and actor.v == 0 and not actor.down and not actor.mount and not actor.ladder:
			var speed: Vector2 = actor.planar
			var injury := clampi(roundi((impact_speed * impact_speed - Arena.FALL_KNOCK_SPEED * Arena.FALL_KNOCK_SPEED) * 0.39), 1, 100)
			damage(id, id, injury, Vector3(speed.x, impact_speed, speed.y), 50)
			actor.v = impact_speed
			actor.drift = speed
		if tick >= actor.get("knife_at", tick + 1):
			finish_knife(id, actor)
		if actor.throw_at > 0 and tick >= actor.throw_at:
			actor.throw_at = 0
			if (actor.down == 0 and actor.ladder == 0 and actor.hp > 0 and actor.mount >= 0
					and utility_charges(actor, actor.throw_weapon) > 0 and grenades.size() < Arena.MAX_ACTORS):
				var look := Vector2(actor.yaw, actor.pitch) if id > 0 else Vector2(actor.throw_aim)
				throw_grenade(id, actor, look)
	update_vehicles()
	update_projectiles()
	update_grenades()
	update_packs()
	update_zones()
	update_burning()
	if body_world:
		body_world.step(actors,tick)
	hit_history.record(tick, actors, body_world)

	if Rules.uses_flags(mode) and tick % 6 == 0:
		update_flags()
	if Rules.uses_flags(mode) and tick % 60 == 0:
		for owner: int in owners:
			if owner >= 0:
				score[owner] += 1
	if winner < 0 and tick - round_started >= round_ticks:
		match mode:
			Rules.DEATHMATCH:
				end_round(Rules.FREE_FOR_ALL_RESULT)
			Rules.TEAM_DEATHMATCH:
				var order := Rules.compare_kd(score[0], team_deaths[0], score[1], team_deaths[1])
				end_round(2 if order == 0 else (0 if order > 0 else 1))
			_:
				end_round(2 if score[0] == score[1] else (0 if score[0] > score[1] else 1))

func end_round(result: int) -> void:
	winner = result
	restart_at = tick + INTERMISSION_TICKS
	if mode == Rules.DEATHMATCH:
		for id: int in Rules.standings(actors, false):
			var actor: Dictionary = actors[id]
			if actor.waiting:
				continue
			podium.append([id, actor.number, actor.kills, actor.deaths])
			if podium.size() == 3:
				break

func start_next_round() -> void:
	hit_history.frames.clear()
	hit_history.sampled.clear()
	winner = -1
	round_number += 1
	round_started = tick
	owners.fill(-1)
	progress.fill(0.0)
	score.fill(0)
	team_deaths.fill(0)
	podium.clear()
	shots.clear()
	projectiles.clear()
	grenades.clear()
	broken.fill(0)
	zones.clear()
	packs.clear()
	eliminations.clear()
	feedback.clear()
	gun_seats.clear()
	first_blood = false
	for quad_id: int in vehicles:
		var quad: Dictionary = vehicles[quad_id]
		vehicles[quad_id] = Vehicle.make(quad_id, quad.spawn, quad.start_yaw)
	for id: int in actors:
		var actor: Dictionary = actors[id]
		actor.hp = 0
		actor.kills = 0
		actor.deaths = 0
		actor.assists = 0
		actor.inbox.clear()
	for id: int in actors:
		var old: Dictionary = actors[id]
		var actor := spawn(id, old.team, old)
		if id > 0:
			actor.hp = 0
			actor.waiting = true
			actor.respawn = tick
		actors[id] = actor

func input_for(id: int, actor: Dictionary) -> Array:
	if id < 0:
		if actor.hp <= 0:
			return []
		var escape := bot_escape_fire(id, actor)
		if not escape.is_empty():
			return escape
		if tick < actor.flash_recover_until:
			return bot_avoid_fire(actor, bot_flash_reaction(actor))
		if tick < actor.bot_ready_at:
			return [0, actor.yaw, actor.pitch]
		var dodge := bot_flash_turn(id, actor)
		if not dodge.is_empty():
			return bot_avoid_fire(actor, dodge)
		var detour := follow_fire_detour(actor)
		if not detour.is_empty():
			return detour
		if tick<actor.get("vault_end",0) and not actor.down and not actor.recover:
			var heading: float = actor.vault_yaw
			var target: Vector3 = actor.get("vault_target",Vector3.INF)
			var forward := not target.is_finite() or (target-Vector3(actor.p)).dot(Arena.direction(heading,0))>0.13
			return [(1 if forward else 0)|Arena.CROUCH,heading,0.0]
		var command := bot_avoid_fire(actor, bot_input(id, actor))
		return bot_hold_stance(actor, command)
	var inbox: Dictionary = actor.inbox
	if inbox.is_empty():
		return []
	var seq: int = actor.ack + 1
	if not inbox.has(seq):
		actor.gap += 1
		if actor.gap < 2:
			return []
		seq = inbox.keys().min()
	actor.gap = 0
	actor.ack = seq
	var command: Array = inbox[seq]
	inbox.erase(seq)
	return command

func bot_hold_stance(actor: Dictionary, command: Array) -> Array:
	if command.is_empty() or actor.mount or actor.ladder or actor.down or actor.recover or command[0] & Arena.PRONE:
		return command
	if map_id == Arena.DISTRICT and command[0]&Arena.JUMP:
		return command
	if not (command[0] & (15|Arena.RUN|Arena.GRENADE)) and actor.v==0 and tick>=actor.get("prone_check",0):
		actor.prone_check = tick+120
		var danger: bool = actor.hp<48 and tick<actor.impact_until
		var marksman: bool = actor.weapon in Equipment.SNIPERS or actor.weapon == Equipment.MG3
		if (danger or marksman) and randf()<0.29:
			var low: Vector3 = actor.p+Vector3.UP*Arena.eye(2)
			var forward := Arena.direction(command[1],command[2])
			var sight: Vector3 = low+forward*7.0
			if not Arena.body_blocked(actor.p,Arena.body_height(2),0.44) and (danger or Arena.world_hit(low,sight).is_equal_approx(sight)):
				actor.prone_end = tick+randi_range(65,145)
	if tick<actor.get("prone_end",0):
		if command[0] & (15|Arena.GRENADE) or (actor.target and actors.has(actor.target) and actor.p.distance_to(actors[actor.target].p)<7.0):
			actor.prone_end = 0
		else:
			command[0] = (command[0]&~Arena.CROUCH)|Arena.PRONE
			return command
	var wants_crouch: bool = bool(command[0] & Arena.CROUCH)
	var crouched: bool = actor.stance == 1
	if wants_crouch != crouched:
		var low_passage: bool = wants_crouch and tick < actor.crouch_after and (command[0] & 1) != 0 and \
			bot_needs_crouch(actor.p, Arena.direction(command[1], 0.0), false)
		if tick < actor.crouch_after and not low_passage:
			command[0] = (int(command[0]) & ~Arena.CROUCH) | (Arena.CROUCH if crouched else 0)
		else:
			actor.crouch_after = tick + (40 if wants_crouch else 26)
	if command[0] & Arena.CROUCH:
		command[0] &= ~Arena.RUN
	return command

func interact(id: int, look: Vector2) -> void:
	Arena.select_map(map_id)
	var actor: Dictionary = actors.get(id, {})
	if (map_id == 0 or actor.is_empty() or actor.hp <= 0 or actor.down > 0 or actor.recover > 0
			or tick - actor.last_interact < 15):
		return
	actor.last_interact = tick
	if actor.mount != 0:
		dismount(id, actor, true)
		return
	var eye := Arena.sight_position(actor, look.x)
	var forward := Arena.direction(look.x, look.y)
	var nearest := 4.1
	var picked := 0
	var passenger := false
	for quad: Dictionary in vehicles.values():
		var rightable := Vehicle.can_right(quad)
		if not rightable and (not Vehicle.can_board(quad) or (quad.driver != 0 and quad.passenger != 0)):
			continue
		var score := Vehicle.use_score(quad, actor.p, eye, forward)
		if score < nearest:
			nearest = score
			picked = quad.id
			passenger = quad.driver != 0
	var mounts := Arena.gun_mounts()
	for index in range(mounts.size()):
		if gun_seats.has(index + 1):
			continue
		var at: Vector3 = mounts[index] + Vector3.UP * 1.15
		var aim := at - eye
		var score := aim.length() * 0.35 + aim.cross(forward).length() * 2.9
		if (aim.length() < 3.65 and score < nearest and aim.normalized().dot(forward) > 0.55
				and Arena.world_hit(eye, at).is_equal_approx(at)):
			nearest = score
			picked = -index - 1
	if picked > 0 and Vehicle.can_right(vehicles[picked]):
		right_quad(vehicles[picked])
	elif picked != 0:
		mount_actor(id, actor, picked, 1 if passenger else 0)

func right_quad(quad: Dictionary) -> void:
	var p: Vector3 = quad.p
	var yaw: float = quad.yaw
	p.y = Vehicle.ground_wheels(p, yaw)
	for offset: Vector3 in Vehicle.WHEELS:
		var feet := p + offset.rotated(Vector3.UP, yaw)
		feet.y = Arena.ground(feet.x, feet.z)
		if Arena.body_blocked(feet, 1.40, 0.27):
			return
	var upright := Vehicle.make(quad.id, p, yaw)
	for actor: Dictionary in actors.values():
		if actor.hp > 0 and not actor.mount and Vehicle.blocks_walker(upright, actor.p, Arena.body_height(actor.stance)):
			return
	for property in [&"p", &"yaw", &"pitch", &"roll", &"velocity", &"air", &"speed", &"steer", &"turn_rate", &"pitch_rate", &"roll_rate"]:
		quad[property] = upright[property]
	quad.parked_ticks = 0

func mount_actor(id: int, actor: Dictionary, mount_id: int, seat_index: int) -> void:
	actor.mount = mount_id
	actor.seat = seat_index
	actor.drive_keys = 0
	actor.vehicle_support = false
	actor.stance = 0
	actor.sprint = false
	actor.reload = 0
	actor.lean = 0.0
	actor.air_tuck = false
	actor.ladder = 0
	actor.planar = Vector2.ZERO
	actor.drift = Vector2.ZERO
	actor.v = 0.0
	if mount_id > 0:
		var quad: Dictionary = vehicles[mount_id]
		quad["passenger" if seat_index == 1 else "driver"] = id
		actor.p = Vehicle.seat(quad, seat_index == 1)
	else:
		gun_seats[-mount_id] = id
		actor.p = Arena.gun_mounts()[-mount_id - 1]
		if map_id == Arena.TRENCH_MAP:
			actor.yaw = Arena.gun_heading(-mount_id - 1)
			actor.pitch = 0.0
		actor.weapon = Equipment.MG

func quad_exit(quad: Dictionary, forced: bool) -> Vector3:
	var center: Vector3 = quad.p
	var yaw: float = quad.yaw
	for radius: float in [1.50, 2.00, 2.65, 3.25]:
		for angle: float in [PI / 2.0, -PI / 2.0, PI, 0.0, PI * 0.25, -PI * 0.25, PI * 0.75, -PI * 0.75]:
			var at := center + Arena.direction(yaw + angle, 0.0) * radius
			at.y = maxf(center.y - 0.80, Arena.floor_height(at, center.y + 0.30))
			if Arena.body_blocked(at, Arena.STANDING_HEIGHT):
				continue
			var from := center + Vector3.UP * 0.43
			var to := at + Vector3.UP * 0.43
			if not Arena.world_hit(from, to).is_equal_approx(to):
				continue
			var occupied := false
			for other: Dictionary in vehicles.values():
				if Vehicle.blocks_walker(other, at, Arena.STANDING_HEIGHT):
					occupied = true
					break
			if not occupied:
				return at
		if not forced:
			break
	if forced:
		# An upturned quad in a narrow gap may have no side exit.
		var above := center + Vector3.UP * 1.36
		if not Vehicle.blocks_walker(quad, above, Arena.STANDING_HEIGHT) and not Arena.body_blocked(above, Arena.STANDING_HEIGHT):
			return above
	return Vector3.INF

func dismount(id: int, actor: Dictionary, find_exit: bool, forced := false) -> void:
	var mount_id: int = actor.mount
	if mount_id == 0:
		return
	if mount_id > 0:
		var quad: Dictionary = vehicles[mount_id]
		if find_exit:
			var exit := quad_exit(quad, forced)
			if not exit.is_finite() and not forced:
				return
			if exit.is_finite():
				actor.p = exit
		quad["driver" if quad.driver == id else "passenger"] = 0
	else:
		gun_seats.erase(-mount_id)
		actor.weapon = Equipment.first_weapon(actor.loadout, slot_mask)
		if find_exit:
			for offset: Vector3 in [Vector3(1.38,0,0.5), Vector3(-1.38,0,0.5), Vector3(0,0,1.8), Vector3(0,0,-1.65)]:
				var at: Vector3 = actor.p + offset.rotated(Vector3.UP, actor.yaw)
				at.y = Arena.floor_height(at, at.y + 0.30)
				if not Arena.body_blocked(at, Arena.STANDING_HEIGHT):
					actor.p = at
					break
	actor.mount = 0
	actor.seat = 0
	actor.drive_keys = 0
	actor.vehicle_support = false
	actor.planar = Vector2.ZERO

func walk_actor(actor: Dictionary, keys: int) -> void:
	var previous: Vector3 = actor.p
	Arena.move(actor, keys, actor.yaw, broken)
	if not vehicles.is_empty() and not actor.down:
		Vehicle.block_walk(actor, previous, vehicles)

func update_vehicles() -> void:
	for id: int in vehicles:
		var quad: Dictionary = vehicles[id]
		if quad.hp <= 0:
			if tick >= quad.wreck_until:
				vehicles[id] = Vehicle.make(id, quad.spawn, quad.start_yaw)
			continue
		var driver: Dictionary = actors.get(quad.driver, {})
		var unoccupied: bool = quad.driver == 0 and quad.passenger == 0
		var settled := unoccupied and Vehicle.world_velocity(quad).length_squared() < 0.0064 \
			and Vehicle.spin_velocity(quad).length_squared() < 0.01
		var quiet_ticks := int(quad.get("parked_ticks", 0)) + 1 if settled else 0
		quad.parked_ticks = quiet_ticks
		if quiet_ticks > 25:
			continue
		var control: int = driver.get("drive_keys", Arena.JUMP if absf(quad.speed) < 1.0 else 0)
		var previous: Vector3 = quad.p
		var collision := Vehicle.step(quad, control)
		if previous.distance_squared_to(quad.p) > 0.0025:
			run_over(quad, previous)
		if previous.distance_squared_to(quad.p) > 0.0004 or Vehicle.spin_velocity(quad).length_squared() > 0.25:
			var moving := {id: quad}
			for walker: Dictionary in actors.values():
				if walker.hp > 0 and not walker.down and not walker.mount and Vector3(walker.p).distance_squared_to(quad.p) < 6.25:
					Vehicle.block_walk(walker, walker.p, moving)
		if collision > 6.5:
			damage_vehicle(quad, roundi((collision - 6.0) * 2.8), quad.driver)
		if quad.hp <= 0:
			continue
		for rider: int in [quad.driver, quad.passenger]:
			if rider == 0 or not actors.has(rider):
				continue
			var actor: Dictionary = actors[rider]
			if Vehicle.rider_hits_ground(quad, quad.passenger == rider):
				dismount(rider, actor, true, true)
				actor.drive_avoid_until = tick + 390
				actor.ram_after = tick + 45
				var away := (Vector3(actor.p) - Vector3(quad.p)).slide(Vector3.UP).normalized()
				var movement := Vehicle.world_velocity(quad)
				var force := movement + away * 2.2 + Vector3.UP * 1.3
				damage(rider, rider, clampi(roundi(8.0 + movement.length() * 1.8 + collision), 8, 48), force, 45)
			else:
				actor.p = Vehicle.seat(quad, quad.passenger == rider)
				actor.planar = quad.velocity

func run_over(quad: Dictionary, previous: Vector3) -> void:
	var travel: Vector3 = (quad.p-previous).slide(Vector3.UP)
	var speed := travel.length()/Arena.TICK
	if speed < 3.5:
		return
	var direction := travel.normalized()
	var inverse := Basis(Vector3.UP,quad.yaw).transposed()
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if actor.hp <= 0 or actor.mount or tick < actor.get("ram_after",0):
			continue
		var relative: Vector3 = actor.p-quad.p
		if relative.y > 0.52 or relative.y < -Arena.body_height(actor.stance)-0.40:
			continue
		if relative.dot(direction) < -0.15:
			continue
		var local := inverse*relative
		if absf(local.x)>0.91 or absf(local.z)>1.29:
			continue
		if not Arena.world_hit(quad.p,actor.p+Vector3.UP*0.5).is_equal_approx(actor.p+Vector3.UP*0.5):
			continue
		actor.ram_after = tick+60
		var impulse := direction*speed*0.72+Vector3.UP*minf(4.5,speed*0.36)
		damage(id,quad.driver,clampi(roundi((speed-2)*7.5),10,110),impulse,64,-1,false,quad.p+direction*0.88)

func damage_vehicle(quad: Dictionary, amount: int, source: int) -> void:
	if quad.hp <= 0:
		return
	quad.hp = maxi(0, quad.hp - amount)
	if quad.hp > 0:
		return
	quad.speed = 0.0
	quad.wreck_until = tick + 60 * 19
	var p: Vector3 = quad.p
	event(3, source, 0, p, Vector3.ZERO)
	for id: int in [quad.driver, quad.passenger]:
		if id != 0 and actors.has(id):
			var actor: Dictionary = actors[id]
			dismount(id, actor, true, true)
			var escape: Vector3 = (Vector3(actor.p) - p).slide(Vector3.UP).normalized()
			damage(id, source, 78, escape * 4.0 + Vector3.UP * 1.9, 64, Equipment.LAUNCHER)

func vehicle_hit(from: Vector3, limit: Vector3, owner: int) -> Array:
	var nearest := from.distance_to(limit)
	var result: Array = [0, limit]
	for quad: Dictionary in vehicles.values():
		if quad.hp <= 0 or owner == quad.driver or owner == quad.passenger:
			continue
		var basis := Vehicle.orientation(quad)
		var inverse := basis.transposed()
		var p: Vector3 = quad.p
		var hit: Variant = Vehicle.BODY.intersects_segment(inverse * (from - p), inverse * (limit - p))
		if hit != null:
			var point: Vector3 = p + basis * Vector3(hit)
			if point.distance_to(from) < nearest:
				nearest = point.distance_to(from)
				result = [quad.id, point]
	return result

func repair_with_drill(id: int, actor: Dictionary) -> void:
	if actor.mount != 0:
		return
	var eye := Arena.sight_position(actor, actor.yaw)
	var endpoint := eye + Arena.direction(actor.yaw, actor.pitch) * Equipment.REPAIR_RANGE
	var contact := vehicle_hit(eye, Arena.world_hit(eye, endpoint), id)
	var target: int = contact[0]
	if target == 0:
		return
	var quad: Dictionary = vehicles[target]
	actor.repair_vehicle = target
	if quad.hp >= Vehicle.MAX_HEALTH or tick < quad.get("repair_after", 0):
		return
	quad.hp = mini(Vehicle.MAX_HEALTH, quad.hp + 4)
	quad.repair_after = tick + 12
	event(10, id, target, contact[1], Vector3.ZERO)

func step_actor(id: int, actor: Dictionary, cmd: Array) -> void:
	var keys: int = cmd[0]
	var raw_keys := keys
	if id > 0 and actor.mount == 0 and actor.last_keys & Arena.JUMP:
		keys &= ~Arena.JUMP
	actor.last_keys = raw_keys
	actor.last_command_tick = tick
	actor.view_stamp = int(cmd[4]) if id > 0 and cmd.size() > 4 else 0
	if actor.view_stamp > 0:
		actor.view_stamp = maxi(actor.view_stamp, int(actor.get("last_view_stamp",0)))
		actor.last_view_stamp = actor.view_stamp
	actor.yaw = cmd[1]
	actor.pitch = cmd[2]
	if actor.mount < 0 and map_id == Arena.TRENCH_MAP:
		var look := Arena.clamp_gun_look(-actor.mount - 1, actor.yaw, actor.pitch)
		actor.yaw = look.x
		actor.pitch = look.y
	if actor.weapon != Equipment.REVOLVER or actor.down or actor.recover or not keys & Arena.FIRE or keys & Arena.RELOAD:
		actor.hammer = 0
	var knocked: bool = actor.down > 0 or actor.recover > 0
	if actor.mount == 0:
		if body_world == null or not actor.down:
			walk_actor(actor, keys)
		if actor.ladder != 0:
			actor.burst_left = 0
			actor.fire_held = bool(keys & Arena.FIRE)
			return
	else:
		actor.drive_keys = keys
		if actor.mount > 0 and actor.seat == 0:
			return
	if knocked or (id < 0 and tick < actor.flash_recover_until):
		actor.burst_left = 0
		actor.fire_held = bool(keys & Arena.FIRE)
		actor.shell_wait_fire = false
		return
	var category := int(bool(keys & Arena.SIDEARM)) + 2 * int(bool(keys & Arena.LAUNCHER))
	if keys & Arena.LAUNCHER:
		category = 5 - category
	var slot: int = actor.weapon
	if actor.mount < 0:
		slot = Equipment.MG
	elif keys & Arena.KNIFE:
		slot = Equipment.KNIFE
	elif slot_mask & (1 << category):
		slot = Equipment.selection(actor.loadout, category)
	if slot != actor.weapon:
		actor.erase("knife_at")
		actor.burst_left = 0
		actor.weapon = slot
		actor.equip_until = tick + Equipment.equip_ticks(slot)
		actor.cooldown = maxi(int(actor.cooldown), int(actor.equip_until)) if actor.throw_at > 0 else actor.equip_until
		actor.reload = 0
		actor.shell_wait_fire = false
		actor.cycle_until = 0
		actor.throw_buttons = 0
	if id > 0 and cmd.size() > 3:
		if slot == Equipment.VSS:
			actor.vss_auto = cmd[3]
		elif slot == Equipment.GLOCK:
			actor.glock_burst = cmd[3]
		elif slot == Equipment.REVOLVER:
			actor.fan = cmd[3]
	var throw_pressed := bool(keys & Arena.GRENADE)
	var throwable := slot in Equipment.THROWN
	var buttons := keys & (Arena.FIRE | Arena.AIM)
	var equipped_throw: bool = (throwable and tick >= actor.equip_until and tick >= actor.cooldown
		and (buttons & ~int(actor.throw_buttons)) != 0)
	var release_buttons := buttons
	if id > 0 and slot in Equipment.HAND_GRENADES:
		# Latch both buttons until release, even if the two releases fall on different ticks.
		equipped_throw = buttons == 0 and actor.throw_buttons != 0 and tick >= actor.cooldown
		release_buttons = int(actor.throw_buttons)
		if buttons == 0:
			actor.throw_buttons = 0
		elif tick >= actor.equip_until and tick >= actor.cooldown:
			actor.throw_buttons |= buttons
	elif throwable and tick >= actor.equip_until:
		actor.throw_buttons = buttons
	var throw_weapon: int = slot if throwable else (actor.loadout[2] if slot_mask & 4 else -1)
	var can_throw: bool = id > 0 or tick >= actor.bot_grenade_after or throw_weapon not in Equipment.HAND_GRENADES
	if actor.mount >= 0 and actor.throw_at == 0 and ((throw_pressed and not actor.grenade_held) or equipped_throw) \
			and can_throw and utility_charges(actor, throw_weapon) > 0 and grenades.size() < Arena.MAX_ACTORS:
		actor.throw_at = tick + Grenade.RELEASE_TICKS
		actor.throw_aim = Vector2(actor.yaw, actor.pitch)
		actor.throw_short = release_buttons == Arena.AIM and (throwable or id < 0)
		actor.throw_medium = throwable and release_buttons == (Arena.FIRE | Arena.AIM)
		actor.throw_weapon = throw_weapon
		if id < 0:
			actor.throw_target = actor.bot_seen_id
			actor.throw_target_life = actor.bot_seen_life
		actor.cooldown = maxi(int(actor.cooldown), tick + ceili(Grenade.GESTURE_SECONDS / Arena.TICK))
		event(6, id, throw_weapon, actor.p, Vector3(float(actor.throw_short), 0, 0))
	actor.grenade_held = throw_pressed
	if throwable:
		actor.fire_held = bool(keys & Arena.FIRE)
		return
	if tick < actor.equip_until or actor.throw_at > 0:
		actor.burst_left = 0
		return
	if slot == Equipment.KNIFE:
		actor.fire_held = bool(keys & Arena.FIRE)
		if actor.mount == 0 and buttons != 0 and tick >= maxi(actor.cooldown, actor.get("knife_ready_at", 0)):
			var heavy := bool(buttons & Arena.AIM)
			actor.knife_heavy = heavy
			actor.knife_at = tick + (Knife.STAB_WINDUP if heavy else Knife.SLASH_WINDUP)
			actor.knife_repeated = not heavy and tick - int(actor.get("knife_last_slash", -1000)) < 60
			if not heavy:
				actor.knife_last_slash = tick
			actor.cooldown = tick + Knife.duration(heavy, false)
			actor.knife_ready_at = actor.cooldown
			event(Knife.SWING_EVENT, id, int(heavy), Arena.sight_position(actor, actor.yaw), Vector3.ZERO)
		return
	if slot == Equipment.DRILL:
		if keys & Arena.FIRE:
			repair_with_drill(id, actor)
		return
	var capacity: int = Equipment.CAPACITY[slot]
	var shell_reload := slot in Equipment.SHOTGUNS
	var firing := bool(keys & Arena.FIRE)
	if shell_reload:
		step_shotgun(id, actor, keys, firing)
		return
	if actor.reload > 0 and tick >= actor.reload:
		var transferred := mini(capacity - actor.magazines[slot], actor.reserve[slot])
		actor.magazines[slot] += transferred
		actor.reserve[slot] -= transferred
		actor.reload = 0
	if (actor.reload == 0 and actor.burst_left == 0 and actor.magazines[slot] < capacity and actor.reserve[slot] > 0
			and (slot not in Equipment.MANUAL_ACTIONS or tick >= actor.cycle_until)):
		if keys & Arena.RELOAD or actor.magazines[slot] == 0:
			actor.reload = tick + Equipment.RELOAD[slot]

	if actor.raise_ticks > 0:
		return
	var fire: bool = actor.burst_left > 0 or (firing and (Equipment.automatic(slot, actor.vss_auto) or not actor.fire_held))
	actor.fire_held = bool(keys & Arena.FIRE)
	if slot == Equipment.REVOLVER:
		if id < 0:
			actor.fan = true
		if not actor.fan:
			actor.hammer = actor.hammer+1 if firing and not actor.reload and tick>=actor.cooldown else 0
			fire = actor.hammer >= Equipment.HAMMER_TICKS
		if fire or actor.fan:
			actor.hammer = 0
	if fire and not actor.reload and tick >= actor.cooldown and actor.magazines[slot] > 0:
		var interval := Equipment.FAN_TICKS if slot == Equipment.REVOLVER and actor.fan else Equipment.fire_interval(slot, actor.vss_auto, actor.shots_fired)
		if slot == Equipment.GLOCK and (actor.glock_burst or actor.burst_left > 0):
			if actor.burst_left == 0:
				actor.burst_left = mini(Equipment.GLOCK_BURST_SIZE, actor.magazines[slot])
			actor.burst_left -= 1
			interval = Equipment.burst_delay(actor.burst_left)
		actor.magazines[slot] -= 1
		actor.cooldown = tick + interval
		shoot(id, actor, bool(keys & Arena.AIM))

func finish_knife(id: int, actor: Dictionary) -> void:
	actor.erase("knife_at")
	if (actor.weapon != Equipment.KNIFE or actor.hp <= 0 or actor.down or actor.recover
			or actor.mount != 0 or actor.ladder != 0 or actor.throw_at > 0):
		return
	var heavy: bool = actor.knife_heavy
	var origin := Arena.sight_position(actor, actor.yaw) - Vector3.UP * 0.13
	var forward := Arena.direction(actor.yaw, actor.pitch)
	var nearest := 1.27 if heavy else 1.64
	var hit: Array = []
	var wall := Vector3.INF
	var glass := Vector3.INF
	for angle: float in ([0.0, -0.105, 0.105] if heavy else [0.0, -0.19, 0.19, -0.36, 0.36]):
		var destination := origin + forward.rotated(Vector3.UP, angle) * nearest
		var limit := Arena.world_hit(origin, destination, 0.025)
		limit = vehicle_hit(origin, limit, id)[1]
		if map_id == Arena.DISTRICT:
			var pane := knife_glass(origin, limit)
			if pane.is_finite():
				glass = pane if not glass.is_finite() or origin.distance_squared_to(pane) < origin.distance_squared_to(glass) else glass
				limit = pane
		if not wall.is_finite() and not destination.is_equal_approx(limit):
			wall = limit
		var contact := actor_hit(id, origin, limit, 0.075 if heavy else 0.105)
		if contact[0] != 0:
			nearest = origin.distance_to(contact[1])
			hit = contact
	if not hit.is_empty():
		var victim_id: int = hit[0]
		var victim: Dictionary = actors[victim_id]
		var behind := Knife.hits_back(victim.p, victim.fall_yaw if victim.down else victim.yaw, actor.p)
		var amount := Knife.damage(heavy, behind, actor.knife_repeated)
		var direction := (Vector3(hit[1]) - origin).normalized()
		damage(victim_id, id, amount, direction * (2.8 if heavy else 1.6), 0,
			Equipment.KNIFE, false, hit[1], hit[3], hit[4], direction)
		actor.cooldown += Knife.duration(heavy, true) - Knife.duration(heavy, false)
		actor.knife_ready_at = actor.cooldown
		event(Knife.IMPACT_EVENT, id, int(heavy), hit[1], direction)
	elif glass.is_finite():
		break_glass(origin, glass + (glass - origin).normalized() * 0.014, 0.0)
	elif wall.is_finite():
		event(Knife.WALL_EVENT, id, int(heavy), wall, forward)

func knife_glass(from: Vector3, limit: Vector3) -> Vector3:
	var result := Vector3.INF
	for box: AABB in Forest.boxes_between(Arena.District.windows, from, limit, 0.0):
		var index: int = Arena.District.by_box[box]
		if (broken[index >> 3] & (1 << (index & 7))) != 0:
			continue
		var contact: Variant = Arena.District.panes[index].intersects_segment(from, limit)
		if contact != null and (not result.is_finite() or from.distance_squared_to(contact) < from.distance_squared_to(result)):
			result = contact
	return result

func step_shotgun(id: int, actor: Dictionary, keys: int, firing: bool) -> void:
	var weapon: int = actor.weapon
	var loaded: int = actor.magazines[weapon]
	var pressed: bool = firing and not actor.fire_held
	actor.fire_held = firing
	if not firing:
		actor.shell_wait_fire = false
	elif pressed and (actor.reload > 0 or loaded == 0):
		actor.shell_wait_fire = loaded > 0 or actor.reserve[weapon] > 0
	var reloading: bool = actor.reload > 0
	var inserted: bool = reloading and tick >= actor.reload
	if inserted:
		loaded += 1
		actor.magazines[weapon] = loaded
		actor.reserve[weapon] -= 1
		actor.reload = 0
		event(7, id, weapon, Arena.sight_position(actor, actor.yaw), Vector3.ZERO)
	var request: bool = firing and (pressed or actor.shell_wait_fire or weapon in Equipment.AUTOMATIC)
	if request and loaded > 0 and actor.raise_ticks == 0 and tick >= actor.cooldown:
		actor.reload = 0
		actor.shell_wait_fire = false
		actor.magazines[weapon] -= 1
		actor.cooldown = tick + Equipment.COOLDOWN[weapon]
		shoot(id, actor, bool(keys & Arena.AIM))
		return
	if (actor.reload == 0 and loaded < Equipment.CAPACITY[weapon] and actor.reserve[weapon] > 0
			and (weapon not in Equipment.MANUAL_ACTIONS or tick >= actor.cycle_until)):
		if (loaded == 0 and actor.shell_wait_fire) or (not firing and (loaded == 0 or inserted or keys & Arena.RELOAD)):
			actor.reload = tick + Equipment.RELOAD[weapon]

func shoot(id: int, actor: Dictionary, aimed: bool) -> void:
	var eye_position := Arena.sight_position(actor, actor.yaw)
	var weapon: int = actor.weapon
	actor.cycle_until = actor.cooldown
	var shells := weapon in Equipment.SHOTGUNS
	var kick: Vector2 = actor.kick
	var spread := Equipment.spread(weapon, aimed, actor.stance, actor.planar.length(),
		actor.mount == 0 and not Arena.grounded_at(actor.p, actor.v), kick,actor.pressure,actor.fan)
	var seed_value := hash(Vector3i(id, actor.ack, actor.shots_fired))
	var yaw: float = actor.yaw + kick.x
	var pitch: float = actor.pitch + kick.y
	var center := Equipment.spread_offset(spread, seed_value)
	var ray := Arena.direction(yaw + center.x, pitch + center.y)
	actor.shots_fired += 1
	if weapon == Equipment.DUAL:
		actor.dual_left = not actor.dual_left
	actor.pattern_step = 1 if actor.pressure <= 0.0 else actor.pattern_step + 1
	actor.kick = Equipment.add_kick(kick, weapon, actor.pattern_step, aimed, actor.stance, actor.pressure)
	actor.pressure = Equipment.shot_pressure(actor.pressure)
	var speed: float = Equipment.SPEED[weapon]
	var projectile_id := event(Equipment.SHOT_EVENT + weapon, id, actor.ack, eye_position, ray * speed)
	report_gunfire(id, actor.team, eye_position, weapon)
	var delay := 0
	var stamp: int = actor.get("view_stamp",0)
	if id > 0 and stamp > 0 and weapon != Equipment.LAUNCHER:
		delay = clampi(tick * HitHistory.UNITS_PER_TICK - stamp, 0, HitHistory.MAX_REWIND * HitHistory.UNITS_PER_TICK)
	var lifetime := 72
	match weapon:
		Equipment.LAUNCHER: lifetime = 116
		Equipment.NOVA: lifetime = 26
		Equipment.XM1014: lifetime = 22
	for index in range(Equipment.PELLET_COUNT if shells else 1):
		var velocity := Equipment.pellet_velocity(weapon, ray * speed, id, actor.ack, index, projectile_id)
		projectiles.append({id = projectile_id, owner = id, weapon = weapon, age = 0.0,
			p = eye_position, velocity = velocity, visible = index == 0 and not shells, distance = 0.0,
			expires = tick + lifetime, rewind = delay})

const PROJECTILE_CELL_SIZE := 6.0

func projectile_cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / PROJECTILE_CELL_SIZE), floori(point.z / PROJECTILE_CELL_SIZE))

func projectile_index(poses: Dictionary = actors) -> Dictionary:
	var cells := {}
	for id: int in poses:
		var actor: Dictionary = poses[id]
		if not actor.get("waiting",false):
			var cell := projectile_cell(actor.p)
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(id)
	return cells

func projectile_targets(cells: Dictionary, from: Vector3, to: Vector3) -> Array:
	# Leave room for prone bodies, turret offsets and a dismount during this batch.
	var margin := Vector3(4.5, 0.0, 4.5)
	var first := projectile_cell(from.min(to) - margin)
	var last := projectile_cell(from.max(to) + margin)
	var ids := []
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var cell := Vector2i(x,z)
			if cells.has(cell):
				ids.append_array(cells[cell])
	return ids

func update_projectiles() -> void:
	if projectiles.is_empty():
		return
	var cells := projectile_index()
	hit_history.sampled.clear()
	var historical_cells := {}
	var shell_hits: Dictionary = {}
	for index in range(projectiles.size() - 1, -1, -1):
		var projectile: Dictionary = projectiles[index]
		if tick >= projectile.expires:
			projectiles.remove_at(index)
			continue
		var start: Vector3 = projectile.p
		var age: float = projectile.get("age", 0.0)
		var velocity := Equipment.projectile_velocity(projectile.weapon, projectile.velocity, age, Arena.TICK)
		projectile.age = age + Arena.TICK
		var destination := start + velocity * Arena.TICK
		var limit := Arena.world_hit(start, destination)
		var vehicle := vehicle_hit(start, limit, projectile.owner)
		limit = vehicle[1]
		var candidates := projectile_targets(cells,start,limit)
		var historical := {}
		var rewind: int = projectile.get("rewind",0)
		var stamp := tick * HitHistory.UNITS_PER_TICK - rewind
		var living_candidates := candidates
		if rewind > 0:
			historical = hit_history.sample(stamp)
			if not historical.is_empty():
				if not historical_cells.has(stamp):
					historical_cells[stamp] = projectile_index(historical)
				living_candidates = projectile_targets(historical_cells[stamp],start,limit)
		var contact := actor_hit(projectile.owner, start, limit, 0.0, false, living_candidates, historical)
		var target := int(contact[0])
		var impact: Vector3 = contact[1]
		if map_id == Arena.DISTRICT:
			break_glass(start,impact,0.0)
		var vehicle_id: int = vehicle[0] if target == 0 else 0
		if projectile.weapon != Equipment.LAUNCHER:
			var corpse := actor_hit(projectile.owner, start, impact, 0.0, true, candidates)
			if corpse[0] != 0:
				var direction := velocity.normalized()
				var strength := 3.9 if projectile.weapon in Equipment.SNIPERS else (2.6 if projectile.weapon in Equipment.SHOTGUNS else 1.65)
				push_corpse(actors[corpse[0]], direction * strength + Vector3.UP * 0.42, corpse[3], corpse[4], direction)
		if target == 0 and vehicle_id == 0 and limit.is_equal_approx(destination):
			projectile.p = destination
			projectile.velocity = velocity
			projectile.distance = projectile.get("distance", 0.0) + start.distance_to(destination)
			continue
		projectiles.remove_at(index)
		if projectile.weapon == Equipment.LAUNCHER:
			if vehicle_id != 0:
				damage_vehicle(vehicles[vehicle_id], Vehicle.MAX_HEALTH, projectile.owner)
			# Keep the pressure origin on the incident side of the impact surface.
			# Clamp to the tested segment if the hit is very close to the shooter or a corner.
			var normal := Arena.surface_normal(impact, velocity)
			var safe := impact.move_toward(start, 0.06)
			if safe.is_equal_approx(impact):
				safe = impact + normal * 0.03
			var offset := safe + normal * 0.06
			projectile.p = Arena.world_hit(safe, offset).move_toward(safe, 0.008)
			projectile.blast_position = impact
			explode(projectile)
			cells = projectile_index()
		elif vehicle_id != 0:
			damage_vehicle(vehicles[vehicle_id], maxi(7, roundi(Equipment.DAMAGE[projectile.weapon] * 0.31)), projectile.owner)
		elif target != 0:
			var weapon: int = projectile.weapon
			if weapon in Equipment.SHOTGUNS:
				var key := Vector2i(projectile.id, target)
				var hit: Array = shell_hits.get(key, [projectile.owner, weapon, 0, false, impact, velocity, contact[3], contact[4]])
				var falloff := Equipment.pellet_falloff(weapon, float(projectile.get("distance", 0.0)))
				hit[2] += roundi(Equipment.DAMAGE[weapon] * falloff * (2 if contact[2] else 1))
				if contact[2] and not hit[3]:
					hit[4] = impact
					hit[6] = contact[3]
					hit[7] = contact[4]
				hit[3] = hit[3] or contact[2]
				shell_hits[key] = hit
				continue
			var scale := 1.6 if weapon in Equipment.SNIPERS else 2.0
			var dropoff := Equipment.damage_falloff(weapon, float(projectile.get("distance", 0.0)))
			var amount := roundi(Equipment.DAMAGE[weapon] * (scale if contact[2] else 1.0) * dropoff)
			projectile_damage(target, projectile.owner, weapon, amount, bool(contact[2]), velocity, impact, contact[3], contact[4])
		if projectile.get("visible", true):
			event(4, projectile.id, target, impact, velocity.normalized())
	for key: Vector2i in shell_hits:
		var hit: Array = shell_hits[key]
		projectile_damage(key.y, hit[0], hit[1], hit[2], hit[3], hit[5], hit[4], hit[6], hit[7])
		event(4, key.x, key.y, hit[4], hit[5].normalized())

func projectile_damage(target: int, owner: int, weapon: int, amount: int, headshot: bool, velocity: Vector3, impact: Vector3 = Vector3.INF, segment: int = HitRegions.NONE,
		offset: Vector3 = Vector3.ZERO) -> void:
	if segment == HitRegions.NONE and headshot:
		segment = HitRegions.HEAD
	var primary := Equipment.slot_for(weapon) == 0
	var heading := Vector3(velocity.x, 0.0, velocity.z).normalized()
	var strength := lerpf(0.82, 1.24, smoothstep(25.0, 76.0, amount))
	var push := (heading * (7.5 if primary else 4.7) + Vector3.UP * (1.72 if primary else 1.15)) * strength
	damage(target, owner, amount, push, (46 if primary else 36) if amount >= 22 else 0, weapon, headshot, impact, segment, offset, velocity.normalized())

func actor_hit(owner: int, from: Vector3, limit: Vector3, padding: float = 0.0, corpse_only: bool = false, candidates: Variant = null, historical: Dictionary = {}) -> Array:
	var distance := from.distance_to(limit)
	var result := limit
	var target_id := 0
	var region := HitRegions.NONE
	var hit_offset := Vector3.ZERO
	var ray_low := from.min(limit) - Vector3.ONE * padding
	var ray_high := from.max(limit) + Vector3.ONE * padding
	for other: int in (actors if candidates == null else candidates):
		var current: Dictionary = actors.get(other,{})
		if other == owner or current.is_empty() or current.waiting or (current.hp <= 0) != corpse_only:
			continue
		var target := current if historical.is_empty() else historical.get(other,{}) as Dictionary
		if target.is_empty() or target.life != current.life:
			continue
		if target.has("capsules"):
			if Geometry3D.get_closest_point_to_segment(target.p,from,result).distance_squared_to(target.p) < 6.25:
				var touched := BodyWorld.intersect_capsules(other,from,result,padding,target.capsules)
				if not touched.is_empty():
					result = touched[1]
					distance = from.distance_to(result)
					target_id = other
					region = touched[3]
					hit_offset = touched[4]
			continue
		if historical.is_empty() and body_world and target.down and body_world.ragdolls.has(other):
			if Geometry3D.get_closest_point_to_segment(target.p,from,result).distance_squared_to(target.p) < 6.25:
				var touched := body_world.hit(other,from,result,padding)
				if not touched.is_empty():
					result = touched[1]
					distance = from.distance_to(result)
					target_id = other
					region = touched[3]
					hit_offset = touched[4]
			continue
		var height := Arena.actor_eye(target) + 0.12
		var down_pose: bool = target.down > 0 or (target.recover > 0 and target.stance == 2)
		var origin: Vector3 = Arena.turret_operator(target.p, target.yaw) if target.mount < 0 else target.p
		# Reject distant actors before transforming the segment into their frame.
		var reach := 1.27 if down_pose or target.stance == 2 else 0.93
		if origin.x < ray_low.x - reach or origin.x > ray_high.x + reach \
				or origin.z < ray_low.z - reach or origin.z > ray_high.z + reach \
				or origin.y < ray_low.y - height - 0.12 or origin.y > ray_high.y + 0.06:
			continue
		var facing: float = target.fall_yaw if down_pose else target.yaw
		var local_from := (from - origin).rotated(Vector3.UP, -facing)
		var local_to := (limit - origin).rotated(Vector3.UP, -facing)
		var broad_depth := 1.0 if down_pose or target.stance == 2 else 0.50
		var broad := AABB(Vector3(-0.77, -0.06, -broad_depth), Vector3(1.54, height + 0.18, broad_depth * 2.0))
		if broad.grow(padding).intersects_segment(local_from, local_to) == null:
			continue
		var torso_shift: float = target.lean * 0.36
		var volumes := HitRegions.volumes(height, torso_shift, down_pose or target.stance == 2)
		for entry: Array in volumes:
			var body: AABB = entry[1]
			var contact: Variant = body.grow(padding).intersects_segment(local_from, local_to)
			if contact != null and local_from.distance_to(contact) < distance:
				distance = local_from.distance_to(contact)
				result = origin + Vector3(contact).rotated(Vector3.UP, facing)
				target_id = other
				region = entry[0]
				hit_offset = Vector3(contact) - body.get_center()
	return [target_id, result, region == HitRegions.HEAD, region, hit_offset]

func event(kind: int, subject: int, detail: int, from: Vector3, value: Vector3) -> int:
	shot_id += 1
	shots.append([shot_id, tick, subject, from, value, kind, detail])
	while shots.size() > 44:
		shots.pop_front()
	return shot_id

func push_corpse(actor: Dictionary, impulse: Vector3, segment: int, offset: Vector3, direction: Vector3) -> void:
	if actor.waiting or tick < actor.corpse_hit_after:
		return
	actor.corpse_hit_after = tick + 3
	actor.blast_tick = -1000
	actor.erase("blast_origin")
	actor.drift = (Vector2(actor.drift) + Vector2(impulse.x, impulse.z)).limit_length(9.0)
	actor.v = clampf(float(actor.v) + impulse.y, -4.0, 7.0)
	actor.quiet_ticks = 0
	actor.body_hit = (actor.body_hit + 1) & 255
	actor.impact_segment = segment
	actor.impact_offset = offset
	actor.impact_dir = direction
	actor.fall_force = clampf(impulse.length() / 7.0, 0.20, 1.0)

func damage(id: int, source: int, amount: int, impulse: Vector3, knock_ticks: int,
		weapon: int = -1, headshot: bool = false, impact: Vector3 = Vector3.INF,
		segment: int = HitRegions.NONE, offset: Vector3 = Vector3.ZERO, direction: Vector3 = Vector3.ZERO) -> void:
	var actor: Dictionary = actors[id]
	var old_hp: int = actor.hp
	if old_hp <= 0:
		return
	var wounded_at: Vector3 = actor.p + Vector3.UP * Arena.eye(actor.stance) * 0.62
	actor.hp = maxi(0, old_hp - amount)
	var attacker: Dictionary = actors.get(source, {})
	var enemy: bool = not attacker.is_empty() and source != id and (mode == Rules.DEATHMATCH or attacker.team != actor.team)
	if enemy:
		var recent: Array = actor.contributors.get(source, [0, -1000])
		var accumulated := int(recent[0]) if tick - int(recent[1]) <= 600 else 0
		actor.contributors[source] = [accumulated + old_hp - int(actor.hp), tick]
		if id < 0:
			actor.under_fire_until = tick + 125
		if id < 0 and actor.target == 0 and tick >= actor.impact_until and impulse.slide(Vector3.UP).length_squared() > 0.01:
			actor.impact_heading = atan2(impulse.x, impulse.z) + randf_range(-0.31, 0.31)
			actor.impact_after = tick + randi_range(11, 20)
			actor.impact_until = tick + 102
	var killed: bool = actor.hp == 0
	var new_knock: bool = actor.recover == 0 and knock_ticks > 0 and (actor.down == 0 or knock_ticks >= 48)
	if actor.mount != 0:
		if killed or (new_knock and (actor.mount > 0 or weapon in [Equipment.LAUNCHER, Equipment.FRAG])):
			dismount(id, actor, true, true)
		else:
			new_knock = false
	if not actor.down and (killed or new_knock or actor.recover):
		actor.fall_start = actor.p
		actor.fall_stance = actor.stance
	if killed or new_knock:
		var center: Vector3 = actor.p + Vector3.UP * (0.25 if actor.down else Arena.actor_eye(actor) * 0.63)
		var lever := (impact - center).limit_length(0.75) if impact.is_finite() else Vector3.UP * 0.28
		actor.fall_spin = (lever.cross(impulse) * 1.34).limit_length(4.2)
		actor.fall_force = clampf(impulse.length() / 9.0, 0.16, 1.0)
		actor.impact_segment = segment
		actor.impact_offset = offset
		actor.impact_dir = direction
		actor.ladder = 0
		actor.throw_buttons = 0
		actor.peek = {}
		actor.dodge = {}
		if new_knock and not killed and actor.down == 0:
			actor.p = Arena.knock_origin(actor.p, actor.stance)
		actor.recover = 0
		if new_knock and not killed and source < 0 and attacker.get("target", 0) == id and attacker.bot_seen_tick >= tick - 3:
			attacker.saw_down = true
			attacker.focus_until = tick + randi_range(300, 420)
		actor.down = maxi(knock_ticks, 40)
		actor.stance = 2
		actor.sprint = false
		actor.reload = 0
		actor.fall_yaw = actor.yaw
		if Vector2(impulse.x, impulse.z).length_squared() > 0.1:
			actor.fall_yaw = atan2(-impulse.x, -impulse.z)
		var push := Vector2(impulse.x, impulse.z)
		if killed:
			actor.planar = Vector2.ZERO
			if weapon == 2 or weapon == 3:
				actor.drift = push.limit_length(9.0)
				actor.v = clampf(impulse.y, -3.4, 6.8)
			else:
				var carry: Vector2 = actor.drift
				var hit_push := (push * 0.55).limit_length(4.0)
				actor.drift = (carry * 0.35 + hit_push).limit_length(4.4)
				actor.v = maxf(actor.v, clampf(impulse.y * 0.75, 0.0, 1.52))
		else:
			actor.drift = push
			actor.v = maxf(0.0, impulse.y)
	elif actor.down > 0:
		var nudged: Vector2 = actor.drift + Vector2(impulse.x, impulse.z) * 0.27
		actor.drift = nudged.limit_length(12.0)
	if actor.recover > 0:
		actor.recover = 0
		actor.down = maxi(1, knock_ticks)
		actor.stance = 2
		actor.drift = (Vector2(actor.drift) + Vector2(impulse.x, impulse.z) * 0.25).limit_length(7.5)
	if actor.down > 0:
		actor.blast_tick = -1000
		actor.erase("blast_origin")
		actor.quiet_ticks = 0
		actor.body_hit = (actor.body_hit + 1) & 255
	if members.has(id):
		var heading := atan2(impulse.x, impulse.z)
		feedback.append([id, 10 if weapon == Equipment.MOLOTOV else 0, heading, old_hp - actor.hp])
	if killed:
		actor.burn_left = 0
		actor.deaths += 1
		if mode == Rules.TEAM_DEATHMATCH:
			team_deaths[actor.team] += 1
			if enemy:
				score[attacker.team] += 1
		if not attacker.is_empty():
			attacker.kills += 1 if enemy else -1
		if enemy:
			for helper: int in actor.contributors:
				var credit: Array = actor.contributors[helper]
				if helper != source and credit[0] >= 20 and tick - credit[1] <= 600 and actors.has(helper):
					actors[helper].assists += 1
		actor.respawn = tick + respawn_ticks
		event(5, id, 0, wounded_at, impulse.normalized())
		var killer: Dictionary = actors.get(source, {})
		var killer_focus := Arena.sight_position(killer, killer.yaw) if not killer.is_empty() else wounded_at
		eliminations.append([source, id, killer.get("callsign", ""), actor.callsign, weapon,
			headshot, killer_focus,killer.get("team",-1),actor.team])
	if not enemy:
		return
	if members.has(source) and (weapon != Equipment.MOLOTOV or killed):
		feedback.append([source, 2 if killed else 1])
	if not killed:
		return
	if not first_blood:
		first_blood = true
		for member: int in members:
			feedback.append([member, 3])
	if attacker.hp <= 0:
		return
	attacker.chain = attacker.chain + 1 if tick - attacker.last_kill <= KILL_CHAIN_TICKS else 1
	attacker.last_kill = tick
	if members.has(source):
		match int(attacker.chain):
			2: feedback.append([source, 4])
			3: feedback.append([source, 5])
			5: feedback.append([source, 6])

func throw_grenade(id: int, actor: Dictionary, look: Vector2) -> void:
	grenade_id += 1
	var weapon: int = actor.throw_weapon
	if weapon in Equipment.HAND_GRENADES:
		actor.grenades_left -= 1
		if id < 0:
			actor.bot_grenade_after = tick + BOT_GRENADE_INTERVAL
	else:
		actor.supplies_left[weapon - Equipment.AMMO_PACK] -= 1
	var eye := Arena.sight_position(actor, look.x)
	var is_pack := weapon in Equipment.PACKS
	var fuse := 47 if is_pack else Grenade.fuse_ticks(weapon)
	var velocity := Grenade.velocity(look.x, look.y, actor.planar, weapon, actor.throw_short, actor.throw_medium, actor.v)
	if is_pack:
		velocity = Arena.direction(look.x, look.y) * 5.7 + Vector3.UP * 1.0
	grenades.append({id = grenade_id, owner = id, team = actor.team, expires = tick + fuse,
		weapon = weapon, p = Grenade.launch(eye, look.x, look.y),
		velocity = velocity})
	if map_id == Arena.DISTRICT:
		break_glass(eye,grenades.back().p,Arena.GRENADE_RADIUS)
	if id < 0 and weapon == Equipment.SMOKE:
		actor.smoke_move_after = tick + fuse + 15
		actor.smoke_move_until = actor.smoke_move_after + 175

func break_glass(start: Vector3, finish: Vector3, radius: float) -> void:
	for pane: AABB in Forest.boxes_between(Arena.District.windows,start,finish,radius):
		var original: AABB = Arena.District.panes[Arena.District.by_box[pane]]
		if original.grow(radius).intersects_segment(start,finish) != null:
			var index: int = Arena.District.by_box[pane]
			broken[index >> 3] |= 1 << (index & 7)

func update_grenades() -> void:
	for index in range(grenades.size() - 1, -1, -1):
		var grenade: Dictionary = grenades[index]
		if tick >= grenade.expires:
			detonate(grenade)
			grenades.remove_at(index)
			continue
		var before: Vector3 = grenade.p
		var bottle: bool = grenade.weapon == Equipment.MOLOTOV
		var landed := Grenade.step(grenade, Arena.TICK, bottle or grenade.weapon in Equipment.PACKS)
		if map_id == Arena.DISTRICT:
			break_glass(before,grenade.p,Arena.GRENADE_RADIUS)
		if bottle:
			var hit := actor_hit(grenade.owner, before, grenade.p, Arena.GRENADE_RADIUS)
			if hit[0] != 0:
				ignite(actors[hit[0]], grenade.owner)
				grenade.p = hit[1]
				landed = true
		if landed:
			detonate(grenade)
			grenades.remove_at(index)

func detonate(grenade: Dictionary) -> void:
	var weapon: int = grenade.weapon
	if weapon == Equipment.FRAG:
		explode(grenade)
		return
	if weapon == Equipment.FLASH:
		detonate_flash(grenade.p + Vector3.UP * 0.27)
		return
	var point: Vector3 = grenade.p
	if weapon in Equipment.PACKS:
		place_pack(grenade, point)
		return
	var smoke := weapon == Equipment.SMOKE
	var points := Fields.samples(point, smoke)
	zones.append({id = grenade.id, weapon = weapon, p = points[0], impact = point, points = points, owner = grenade.owner, team = grenade.team,
		expires = tick + (Grenade.SMOKE_TICKS if smoke else Grenade.FIRE_TICKS)})
	if zones.size() > Arena.MAX_ACTORS:
		zones.pop_front()

func utility_charges(actor: Dictionary, weapon: int) -> int:
	if weapon in Equipment.HAND_GRENADES:
		return actor.grenades_left
	if weapon in Equipment.PACKS:
		return actor.supplies_left[weapon - Equipment.AMMO_PACK]
	return 0

func place_pack(thrown: Dictionary, at: Vector3) -> void:
	at.y = Arena.floor_height(at, at.y + 0.15, 0.0) + 0.07
	if Arena.body_blocked(at, 0.30, 0.19):
		var travel: Vector3 = thrown.velocity
		var against := travel.slide(Vector3.UP).normalized() * 0.35
		at -= against
		at.y = Arena.floor_height(at, at.y + 0.22, 0.0) + 0.07
		if Arena.body_blocked(at, 0.30, 0.19):
			return
	var stock := MED_BUDGET if thrown.weapon == Equipment.MED_PACK else AMMO_BUDGET
	packs.append({id = thrown.id, weapon = thrown.weapon, team = thrown.team, owner = thrown.owner, p = at,
		stock = stock, expires = tick + PACK_LIFETIME, next = tick + PACK_INTERVAL, cursor = 0})
	if packs.size() > 16:
		packs.pop_front()

func update_packs() -> void:
	if packs.is_empty():
		return
	var recipients := actors.keys()
	for index in range(packs.size() - 1, -1, -1):
		var pack: Dictionary = packs[index]
		if pack.stock <= 0 or tick >= pack.expires:
			packs.remove_at(index)
			continue
		if tick < pack.next or recipients.is_empty():
			continue
		pack.next = tick + PACK_INTERVAL
		for offset in range(recipients.size()):
			var recipient: int = recipients[(int(pack.cursor) + offset) % recipients.size()]
			var actor: Dictionary = actors[recipient]
			var can_share: bool = recipient == pack.owner if mode == Rules.DEATHMATCH else actor.team == pack.team
			if actor.hp <= 0 or not can_share or pack.stock <= 0:
				continue
			var feet: Vector3 = actor.p + Vector3.UP * 0.23
			if feet.distance_squared_to(pack.p) > 10.24 or not Arena.world_hit(pack.p, feet).is_equal_approx(feet):
				continue
			if pack.weapon == Equipment.MED_PACK:
				if tick >= actor.pack_heal_at and actor.hp < 100:
					var healed := mini(4, mini(100 - actor.hp, pack.stock))
					actor.hp += healed
					pack.stock -= healed
					actor.pack_heal_at = tick + PACK_INTERVAL
			else:
				resupply(actor, pack)
		pack.cursor = (int(pack.cursor) + 1) % recipients.size()

func resupply(actor: Dictionary, pack: Dictionary) -> void:
	if tick < actor.pack_ammo_at:
		return
	var weapon: int = actor.weapon
	var cost := 26 if weapon == Equipment.LAUNCHER else (3 if weapon in Equipment.SNIPERS else 1)
	var batch := 1 if weapon == Equipment.LAUNCHER else clampi(ceili(float(Equipment.CAPACITY[weapon]) * 0.17), 1, 7)
	var missing: int = Equipment.RESERVE[weapon] - int(actor.reserve[weapon])
	var added := mini(batch, mini(missing, int(pack.stock) / cost))
	if added > 0 and weapon != Equipment.MG:
		actor.reserve[weapon] += added
		pack.stock -= added * cost
		actor.pack_ammo_at = tick + PACK_INTERVAL
	if ((slot_mask & 4) and actor.loadout[2] in Equipment.HAND_GRENADES and actor.grenades_left < Equipment.MAX_GRENADES
			and tick >= actor.grenade_resupply_at and pack.stock >= 20):
		actor.grenades_left += 1
		pack.stock -= 20
		actor.grenade_resupply_at = tick + 150
		actor.pack_ammo_at = tick + PACK_INTERVAL

func bot_flash_turn(id: int, actor: Dictionary) -> Array:
	if actor.mount != 0 or actor.ladder or actor.down or actor.recover:
		actor.dodge = {}
		return []
	if actor.dodge.is_empty() and (grenades.is_empty() or tick % 4 != posmod(id, 4)):
		return []
	var eye := Arena.sight_position(actor, actor.yaw)
	if actor.dodge.is_empty():
		for g: Dictionary in grenades:
			if g.weapon != Equipment.FLASH or g.expires - tick > 35 or g.expires <= tick:
				continue
			var own: bool = g.owner == id
			var offset: Vector3 = g.p - eye
			if offset.length_squared() > 729.0 or actor.get("flash_checked", -1) == g.id:
				continue
			if not own and (Arena.direction(actor.yaw, actor.pitch).dot(offset.normalized()) < 0.29 or not bot_can_see(eye, g.p)):
				continue
			actor.flash_checked = g.id
			if randf() > (0.78 if own else 0.20) + float(actor.reflex) * (0.21 if own else 0.55):
				continue
			actor.dodge = {id = g.id, end = g.expires, yaw = actor.yaw, pitch = actor.pitch,
				start = tick + (randi_range(1, 5) if own else randi_range(6, 20)),
				speed = 0.14 + actor.reflex * 0.08, away = actor.yaw + PI}
			break
	var plan: Dictionary = actor.dodge
	if plan.is_empty() or tick < plan.start:
		return []
	if tick <= plan.end:
		for g: Dictionary in grenades:
			if g.id == plan.id:
				var away: Vector3 = eye - g.p
				plan.away = atan2(-away.x, -away.z)
		return [0, rotate_toward(actor.yaw, plan.away, plan.speed), move_toward(actor.pitch, -0.3, 0.08)]
	actor.flash_return = plan.end + 48
	if tick > plan.end + 28 or absf(angle_difference(actor.yaw, plan.yaw)) < 0.12:
		actor.dodge = {}
		return []
	return [0, rotate_toward(actor.yaw, plan.yaw, plan.speed), move_toward(actor.pitch, plan.pitch, 0.08)]

func detonate_flash(center: Vector3) -> void:
	event(9, 0, 0, center, Vector3.ZERO)
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if actor.hp <= 0:
			continue
		var eye := Arena.sight_position(actor, actor.yaw)
		var offset := center - eye
		var distance := offset.length()
		if distance >= 33.0:
			continue
		var facing := Arena.direction(actor.yaw, actor.pitch).dot(offset.normalized())
		var direct := flash_visible(eye, center)
		var audible := (1.0 - smoothstep(4.0, 33.0, distance)) * (1.0 if direct else 0.51)
		var visible := 0.0
		if direct:
			var facing_weight := lerpf(0.25, 1.0, smoothstep(-0.40, 0.64, facing))
			var obscured := 0.26 if smoke_blocks(eye, center) else (0.66 if foliage_blocks(eye, center) else 1.0)
			visible = (1.0 - smoothstep(5.5, 27.0, distance)) * facing_weight * obscured
		if members.has(id) and (visible > 0.01 or audible > 0.03):
			feedback.append([id, 9, visible, roundi(audible * 100.0)])
		var intensity := maxf(visible, audible * 0.48)
		if facing < -0.40 and visible <= 0.25:
			actor.heard_check = maxi(actor.heard_check, tick + roundi(audible * 55))
			intensity *= 0.28
		if id < 0 and intensity >= 0.16:
			disorient_bot(id, actor, center, intensity)

func disorient_bot(id: int, actor: Dictionary, center: Vector3, intensity: float) -> void:
	var blind_until := tick + roundi(160.0 * intensity)
	if blind_until > actor.flash_until:
		var position: Vector3 = actor.p
		var away := (position - center).slide(Vector3.UP).normalized()
		if away.is_zero_approx():
			away = -Arena.direction(actor.yaw, 0.0)
		actor.flash_retreat = escape_destination(position, away, center) if actor.mount == 0 and actor.ladder == 0 else position
		actor.flash_until = blind_until
	actor.flash_recover_until = maxi(actor.flash_recover_until, blind_until + roundi(18.0 + intensity * 28.0))
	actor.target = 0
	actor.notice_id = 0
	actor.impact_until = 0
	actor.bot_seen_id = 0
	actor.bot_seen_tick = tick - 1000
	if actor.throw_at > 0:
		actor.throw_at = 0
		event(8, id, 0, actor.p, Vector3.ZERO)

func bot_flash_reaction(actor: Dictionary) -> Array:
	if actor.mount > 0 and actor.seat == 0:
		return [Arena.JUMP, actor.yaw, actor.pitch]
	if actor.mount != 0 or actor.ladder != 0 or actor.down > 0 or actor.recover > 0:
		return [0, actor.yaw, actor.pitch]
	if tick < actor.flash_until:
		var offset: Vector3 = (Vector3(actor.flash_retreat) - Vector3(actor.p)).slide(Vector3.UP)
		if offset.length_squared() > 0.45:
			var heading := atan2(-offset.x, -offset.z)
			return [1 | Arena.CROUCH, rotate_toward(actor.yaw, heading, 0.12), 0.0]
	return [Arena.CROUCH, actor.yaw, move_toward(actor.pitch, 0.0, 0.06)]

func flash_visible(eye: Vector3, center: Vector3) -> bool:
	for offset in [Vector3.ZERO, Vector3.UP * 0.20, Vector3.UP * 0.42]:
		var sample: Vector3 = center + offset
		if Arena.world_hit(eye, sample).is_equal_approx(sample):
			return true
	return false

func update_zones() -> void:
	for index in range(zones.size()-1,-1,-1):
		var zone: Dictionary = zones[index]
		if tick>=zone.expires:
			zones.remove_at(index)
			continue
		if zone.weapon != Equipment.MOLOTOV or tick%3:
			continue
		for actor: Dictionary in actors.values():
			if actor.hp<=0 or (Vector3(actor.p)-Vector3(zone.p)).slide(Vector3.UP).length_squared()>20:
				continue
			if zone_touches(zone,actor):
				ignite(actor,zone.owner)
				actor.in_fire_until = tick+3

func zone_touches(zone: Dictionary, actor: Dictionary) -> bool:
	if not zone.has("points"):
		zone.points = Fields.samples(zone.p,false)
	return Fields.touches(zone.points,actor.p,Arena.actor_eye(actor))

func ignite(actor: Dictionary, source: int) -> void:
	if not actor.burn_left:
		actor.burn_at = tick+BURN_INTERVAL
	actor.burn_source = source
	actor.burn_left = 12.0
	actor.burn_speed = 0.0

func update_burning() -> void:
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if actor.hp<=0 or actor.burn_left<=0:
			continue
		var inside: bool = tick < actor.in_fire_until
		if actor.in_fire_until == tick:
			actor.burn_at = tick + BURN_INTERVAL
		if not inside:
			actor.burn_speed += clampf(actor.planar.length()/Arena.SPRINT_SPEED,0.0,1.0)/BURN_INTERVAL
		if tick<actor.burn_at:
			continue
		actor.burn_at = tick+BURN_INTERVAL
		if not inside:
			actor.burn_left = maxf(0.0, actor.burn_left-1.0-0.505*minf(1,actor.burn_speed))
			actor.burn_speed = 0.0
		damage(id,actor.burn_source,7 if inside else 5,Vector3.ZERO,0,Equipment.MOLOTOV)

func fire_contains(center: Vector3, feet: Vector3) -> bool:
	return absf(feet.y - center.y) < 0.85 and feet.distance_squared_to(center) < Fields.FIRE_RADIUS*Fields.FIRE_RADIUS \
		and Arena.world_hit(center, feet).is_equal_approx(feet)

func bot_escape_fire(id: int, actor: Dictionary) -> Array:
	if actor.down > 0 or actor.recover > 0 or actor.ladder > 0:
		return []
	var position: Vector3 = actor.p
	var danger: Variant = null
	for zone: Dictionary in zones:
		if zone.weapon == Equipment.MOLOTOV and zone_touches(zone,actor):
			danger = zone.p
			break
	if danger != null and actor.mount != 0:
		if actor.mount > 0 and Vector2(vehicles[actor.mount].velocity).length() > 2.8:
			return []
		dismount(id, actor, true)
		position = actor.p
	if actor.mount != 0:
		return []
	if danger == null and tick >= actor.fire_escape_until:
		return []
	if danger != null:
		actor.fire_jump_until = 0
		actor.fire_detour.clear()
		if actor.throw_at > 0:
			actor.throw_at = 0
			event(8, id, 0, position, Vector3.ZERO)
		if tick >= actor.fire_escape_repath:
			var away := (position - Vector3(danger)).slide(Vector3.UP).normalized()
			if away.is_zero_approx():
				away = -Arena.direction(actor.yaw, 0.0)
			actor.fire_escape = escape_destination(position, away, danger)
			actor.fire_escape_repath = tick + 9
		actor.fire_escape_until = tick + 34
	var offset: Vector3 = actor.fire_escape - position
	if offset.slide(Vector3.UP).length_squared() < 0.20:
		return []
	var yaw := atan2(-offset.x, -offset.z)
	var keys := 1 | Arena.RUN
	var front := position + Arena.direction(yaw, 0.0) * 0.55
	if Arena.body_blocked(front, Arena.body_height(0)) and not Arena.body_blocked(front + Vector3.UP * 0.58, Arena.body_height(0)):
		keys |= Arena.JUMP
	return [keys, yaw, 0.0]

func escape_destination(position: Vector3, away: Vector3, fire_center: Vector3) -> Vector3:
	var best := -INF
	var chosen := position + away * 0.85
	for angle: float in [0.0, -0.62, 0.62, -1.17, 1.17, -1.75, 1.75, PI]:
		var direction := away.rotated(Vector3.UP, angle)
		var end := position
		for step in range(1, 7):
			var point := position + direction * (0.65 * step)
			if maxf(absf(point.x), absf(point.z)) > Arena.bounds() - 0.3:
				break
			point.y = Arena.floor_height(point, end.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
			if point.y > end.y + Arena.STEP_HEIGHT + 0.02 or Arena.body_blocked(point, Arena.body_height(0)):
				break
			end = point
		var score := end.distance_to(fire_center) * 1.6 + end.distance_to(position) * 0.70
		if end.distance_squared_to(position) > 0.12 and score > best:
			best = score
			chosen = end
	return chosen

func bot_avoid_fire(actor: Dictionary, command: Array) -> Array:
	if zones.is_empty() or actor.mount != 0 or actor.ladder != 0 or (command[0] & 15) == 0:
		return command
	var keys: int = command[0]
	var movement := Vector3(float(bool(keys & 8)) - float(bool(keys & 4)), 0,
		float(bool(keys & 2)) - float(bool(keys & 1))).normalized().rotated(Vector3.UP, command[1])
	var position: Vector3 = actor.p
	var next := position + movement * 1.1
	var flames := active_fire(position, 12.0)
	if flames.is_empty() or not fire_on_stride(position, next, flames):
		return command
	if tick >= actor.fire_retry_at:
		actor.fire_retry_at = tick + 38
		var goal := position + movement * 10.0
		var intended: Vector3 = actor.nav_point
		if (intended - position).dot(movement) > 5.0:
			goal = intended
		var route := Navigation.path(position, goal, flames)
		if route.size() > 1 and (route[-1] - position).dot(movement) > 2.0:
			actor.fire_detour = route
			actor.fire_detour_until = tick + 225
			var move := follow_fire_detour(actor)
			if not move.is_empty():
				return move
		var heading := atan2(-movement.x, -movement.z)
		if can_jump_fire(actor, heading, flames):
			actor.fire_jump_yaw = heading
			actor.fire_jump_until = tick + 50
			return [1 | Arena.RUN | Arena.JUMP, heading, 0.0]
		# Back away from a blocked doorway and try a separate approach.
		var retreat := escape_destination(position, -movement, flames[0])
		if retreat.distance_squared_to(position) > 0.9 and not fire_on_stride(position, retreat, flames):
			actor.fire_detour = PackedVector3Array([retreat])
			actor.fire_detour_until = tick + 65
			actor.nav_check = 0
			return follow_fire_detour(actor)
	return [keys & ~15, command[1], command[2]]

func active_fire(position: Vector3, range_limit: float) -> Array[Vector3]:
	var flames: Array[Vector3] = []
	for zone: Dictionary in zones:
		if zone.weapon == Equipment.MOLOTOV and position.distance_squared_to(zone.p) < range_limit * range_limit:
			flames.append(zone.p)
	return flames

func fire_on_stride(from: Vector3, to: Vector3, flames: Array[Vector3]) -> bool:
	var a := from + Vector3.UP * 0.17
	var b := to + Vector3.UP * 0.17
	for flame in flames:
		var nearest := Geometry3D.get_closest_point_to_segment(flame, a, b)
		if fire_contains(flame, nearest):
			return true
	return false

func follow_fire_detour(actor: Dictionary) -> Array:
	if actor.mount != 0 or actor.ladder != 0 or actor.down > 0 or actor.recover > 0:
		return []
	if tick < actor.fire_jump_until and not Arena.grounded_at(actor.p, actor.v):
		return [1 | Arena.RUN, actor.fire_jump_yaw, 0.0]
	var path: PackedVector3Array = actor.fire_detour
	if path.is_empty() or tick >= actor.fire_detour_until:
		return []
	var from: Vector3 = actor.p
	if active_fire(from, 13.0).is_empty():
		actor.fire_detour.clear()
		return []
	while not path.is_empty() and from.distance_squared_to(path[0]) < 0.66:
		path.remove_at(0)
	actor.fire_detour = path
	if path.is_empty():
		actor.nav_check = 0
		return []
	var offset := path[0] - from
	var heading := atan2(-offset.x, -offset.z)
	var next := from + Arena.direction(heading, 0.0) * minf(1.0, offset.length())
	if fire_on_stride(from, next, active_fire(from, 8.0)):
		actor.fire_detour.clear()
		return []
	return [1 | Arena.RUN, heading, 0.0]

func can_jump_fire(actor: Dictionary, yaw: float, flames: Array[Vector3]) -> bool:
	if not Arena.grounded_at(actor.p, actor.v):
		return false
	var trial := actor.duplicate()
	var origin: Vector3 = trial.p
	var crossed := false
	for step in range(55):
		Arena.move(trial, 1 | Arena.RUN | (Arena.JUMP if step == 0 else 0), yaw)
		for fire: Vector3 in flames:
			var feet: Vector3 = trial.p + Vector3.UP * 0.17
			if fire_contains(fire, feet):
				return false
			crossed = crossed or (feet - fire).slide(Vector3.UP).length_squared() < Fields.FIRE_RADIUS*Fields.FIRE_RADIUS
		if step > 5 and Arena.grounded_at(trial.p, trial.v):
			return crossed and origin.distance_squared_to(trial.p) > 7.0
	return false

func smoke_blocks(from: Vector3, to: Vector3) -> bool:
	for zone: Dictionary in zones:
		if zone.weapon == Equipment.SMOKE:
			var center: Vector3 = zone.p + Vector3.UP * 0.9
			var age: int = Grenade.SMOKE_TICKS - (zone.expires - tick)
			var density := smoothstep(0.0,27.0,age)*smoothstep(0.0,30.0,zone.expires-tick)
			var closest := Geometry3D.get_closest_point_to_segment(center,from,to)
			if closest.distance_squared_to(center)>42.25 or density<=0.0:
				continue
			if not zone.has("points"):
				zone.points = Fields.samples(zone.p,true)
			# Check the actual terrain-following plumes, including those on stairs.
			for point: Vector3 in zone.points:
				var cloud := point+Vector3.UP*1.1
				var sample := Geometry3D.get_closest_point_to_segment(cloud,from,to)
				if sample.distance_squared_to(cloud)<1.9*density*density and Arena.world_hit(cloud,sample).is_equal_approx(sample):
					return true
	return false

func foliage_blocks(from: Vector3, to: Vector3) -> bool:
	return map_id == 1 and Forest.foliage_blocks(from, to)

func bot_can_see(from: Vector3, to: Vector3) -> bool:
	return not smoke_blocks(from, to) and Arena.world_hit(from, to).is_equal_approx(to) and not foliage_blocks(from, to)

func bot_sees_target(actor: Dictionary, from: Vector3, point: Vector3, tracking: bool) -> bool:
	var offset := point - from
	var forward := Arena.direction(actor.yaw, actor.pitch)
	var distance := offset.length()
	var alignment := forward.dot(offset.normalized())
	var threshold := lerpf(-0.15, 0.54, smoothstep(2.0, 10.0, distance))
	if tracking:
		threshold = minf(threshold, 0.32)
	if distance < 1.35:
		return (alignment > -0.1 or distance < 0.62) and Arena.world_hit(from,point).is_equal_approx(point)
	return (distance < 1.9 or alignment >= threshold) and bot_can_see(from, point)

func report_gunfire(shooter: int, team: int, at: Vector3, weapon: int) -> void:
	var radius := 26.0 if weapon in Equipment.SUPPRESSED else (71.0 if weapon in Equipment.SNIPERS else 54.0)
	for id: int in actors:
		var bot: Dictionary = actors[id]
		if id >= 0 or id == shooter or bot.hp <= 0 or (mode != Rules.DEATHMATCH and bot.team == team) or bot.target != 0 or tick < bot.heard_check:
			continue
		var ear := Arena.sight_position(bot, bot.yaw)
		record_bot_sound(bot, ear, at, radius, 0.63, false)

func record_bot_sound(bot: Dictionary, ear: Vector3, at: Vector3, radius: float, through_cover: float, footsteps: bool) -> void:
	var offset := at - ear
	var distance := offset.length()
	if distance < 0.2 or distance > radius:
		return
	bot.heard_check = tick + 8
	var muffled := not Arena.world_hit(ear, at).is_equal_approx(at)
	var attention := 0.72 + float(bot.reflex) * 0.27 - (0.18 if bot.sprint else 0.0)
	if distance > radius * (through_cover if muffled else 1.0) or randf() > attention + (0.16 if distance < 4.5 else 0.0):
		return
	var uncertainty := lerpf(0.10, 0.40, distance / radius) + (0.14 if muffled else 0.0)
	var direction := offset.slide(Vector3.UP).normalized().rotated(Vector3.UP, randf_range(-uncertainty, uncertainty))
	var pursuing: bool = tick < bot.heard_commit_until and tick < bot.heard_until
	bot.heard_heading = atan2(-direction.x, -direction.z)
	var search := Vector3(bot.p) + direction * clampf(distance * randf_range(0.78, 1.04), 1.5, 16.0)
	search.y = Arena.floor_height(search, bot.p.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
	if not pursuing:
		bot.heard_location = search
		bot.heard_commit_until = tick + (82 if footsteps else 100)
		bot.heard_travel_after = tick + (12 if distance < 8.0 else 21)
	var startled: bool = distance < 8.0 and randf() < 0.28 + bot.reflex * 0.55
	bot.turn_rate = randf_range(0.145, 0.215) if startled else 0.062 + bot.reflex * 0.05
	bot.heard_after = tick + randi_range(5, 11) + roundi((1.0 - bot.reflex) * 7.0)
	bot.heard_until = tick + (85 if footsteps else randi_range(96, 160))
	bot.heard_check = tick + (43 if footsteps else 55)

func bot_target_point(opponent: Dictionary) -> Vector3:
	return Vector3(opponent.p) + Vector3.UP * Arena.actor_eye(opponent) * 0.72

func bot_visible_sample(actor: Dictionary, from: Vector3, opponent: Dictionary, tracking: bool) -> Vector3:
	var height := Arena.actor_eye(opponent)
	var base: Vector3 = opponent.p
	var eye := Arena.sight_position(opponent, opponent.yaw)
	var right := Vector3.RIGHT.rotated(Vector3.UP, opponent.yaw)
	var forward := Arena.direction(opponent.yaw, 0.0)
	var shifted := base + right * float(opponent.lean) * 0.36
	var torso := shifted + Vector3.UP * height * 0.72
	# Reject candidates outside peripheral vision before the additional obstruction rays.
	var offset := torso - from
	var distance := offset.length()
	if distance > 2.8 and Arena.direction(actor.yaw, actor.pitch).dot(offset / distance) < (0.32 if tracking else lerpf(-0.15, 0.54, smoothstep(2.0, 10.0, distance))) - 0.13:
		return Vector3.INF
	if bot_sees_target(actor, from, torso, tracking):
		return torso
	if bot_sees_target(actor, from, eye, tracking):
		return eye
	# Small silhouettes are harder to distinguish at long range.
	if distance > (36.0 if tracking else 26.0):
		return Vector3.INF
	var shoulder := shifted + Vector3.UP * height * 0.76
	var legs := base + Vector3.UP * height * 0.28
	var leading := 1.0 if opponent.lean >= 0.0 else -1.0
	# Alternate the detailed probes at range to bound visibility work in crowded matches.
	var near := distance < 9.0
	var phase := posmod(floori(tick / 6.0) + int(actor.number), 3)
	if near or phase == 0:
		for sample: Vector3 in [shoulder + right * 0.28 * leading, shoulder - right * 0.28 * leading]:
			if bot_sees_target(actor, from, sample, tracking):
				return sample
	if near or phase == 1:
		for sample: Vector3 in [legs + right * 0.19, legs - right * 0.19]:
			if bot_sees_target(actor, from, sample, tracking):
				return sample
	if (near or phase == 2) and opponent.mount == 0 and not opponent.down and not opponent.recover and not opponent.ladder:
		var hand := shoulder + right * 0.15
		var carried := Arena.direction(opponent.yaw, clampf(float(opponent.pitch) * 0.68, -0.92, 0.78))
		var tip := hand + carried * (0.36 + absf(Equipment.tip(opponent.weapon).z) * 0.68)
		if Arena.world_hit(hand, tip).is_equal_approx(tip) and bot_sees_target(actor, from, tip, tracking):
			return tip
	if opponent.stance == 2:
		var foot := legs - forward * 0.65
		if bot_sees_target(actor, from, foot, tracking):
			return foot
	return Vector3.INF

func refresh_bot_target(id: int, actor: Dictionary, from: Vector3, sniper: bool) -> Dictionary:
	var scan := tick % 6 == posmod(id, 6)
	var sight_range := (79.0 if sniper else 56.0) if map_id != 0 else (43.0 if sniper else 31.0)
	var enemy: Dictionary = actors.get(actor.target, {})
	var checked := 0
	if not enemy.is_empty() and bot_enemy_alive(actor, actor.target, actor.bot_seen_life):
		if from.distance_to(bot_target_point(enemy)) <= sight_range + 8.0:
			var point := bot_visible_sample(actor, from, enemy, true)
			if not point.is_finite():
				checked = actor.target
			if point.is_finite() and not (scan and enemy.down > 0):
				remember_bot_target(actor, enemy, point, scan)
				return enemy
	actor.target = 0
	if not scan:
		return {}
	var best := sight_range
	var candidate := 0
	var seen_point := Vector3.ZERO
	var seen_distance := INF
	for other: int in actors:
		var opponent: Dictionary = actors[other]
		if other == id or other == checked or (mode != Rules.DEATHMATCH and opponent.team == actor.team) or opponent.hp <= 0:
			continue
		var point := bot_target_point(opponent)
		var distance := from.distance_to(point)
		var familiar: bool = other == actor.bot_seen_id and opponent.life == actor.bot_seen_life and tick < actor.focus_until
		var rank := distance * (0.72 if familiar else (0.82 if other == actor.notice_id else 1.0))
		if opponent.down > 0:
			rank *= 1.58
		if opponent.down == 0 and distance < 6.0:
			rank *= 0.55
		if distance >= sight_range or (candidate != 0 and rank >= best):
			continue
		var sample := bot_visible_sample(actor, from, opponent, false)
		if sample.is_finite():
			best = rank
			candidate = other
			seen_point = sample
			seen_distance = distance
	if candidate == 0:
		if tick - actor.notice_sample > 18:
			actor.notice_id = 0
		listen_for_steps(id, actor, from)
		return {}
	enemy = actors[candidate]
	var required := 4 + posmod(id, 4) if seen_distance < 3.2 else (10 + posmod(id, 7) if seen_distance < 12.0 else 16 + posmod(id, 10))
	if candidate == actor.bot_seen_id and actor.bot_seen_life == enemy.life and tick < actor.focus_until:
		actor.target = candidate
		remember_bot_target(actor, enemy, seen_point, true)
		return enemy
	if enemy.sprint and seen_distance >= 3.2:
		required -= 4
	if actor.notice_id != candidate or actor.notice_life != enemy.life or tick - actor.notice_sample > 18:
		actor.notice_id = candidate
		actor.notice_life = enemy.life
		actor.notice_since = tick
	actor.notice_sample = tick
	if tick - actor.notice_since < required:
		return {}
	actor.target = candidate
	actor.notice_id = 0
	actor.aim_after = tick + (5 + posmod(id, 5) if seen_distance < 3.2 else 8 + posmod(id, 10))
	remember_bot_target(actor, enemy, seen_point, true)
	return enemy

func listen_for_steps(id: int, actor: Dictionary, ear: Vector3) -> void:
	if tick < actor.heard_check:
		return
	var source := Vector3.ZERO
	var nearest := INF
	var radius := 0.0
	for other: int in actors:
		var opponent: Dictionary = actors[other]
		if other == id or (mode != Rules.DEATHMATCH and opponent.team == actor.team) or opponent.hp <= 0 or opponent.mount != 0:
			continue
		if opponent.planar.length_squared() < 1.44 or absf(opponent.v) > 0.45:
			continue
		var foot: Vector3 = opponent.p + Vector3.UP * 0.35
		var distance := ear.distance_squared_to(foot)
		var audible := (16.0 if opponent.sprint else (9.5 if opponent.stance == 0 else 3.8)) * (0.68 if actor.sprint else 1.0)
		if distance < nearest and distance < audible * audible:
			radius = audible
			nearest = distance
			source = foot
	if radius > 0.0:
		record_bot_sound(actor, ear, source, radius, 0.51, true)

func remember_bot_target(actor: Dictionary, enemy: Dictionary, point: Vector3, sample: bool) -> void:
	actor.saw_down = enemy.down > 0 or enemy.recover > 0
	actor.focus_until = tick + (300 if actor.saw_down else 210) + roundi(120 * actor.reflex)
	actor.search_goal = Vector3.INF
	actor.search_stage = 0
	actor.bot_seen = enemy.p
	actor.bot_seen_tick = tick
	actor.bot_seen_id = actor.target
	actor.bot_seen_life = enemy.life
	if sample or actor.saw_down:
		actor.bot_aim_point = point
		actor.bot_aim_velocity = enemy.planar

func bot_enemy_alive(actor: Dictionary, target_id: int, life: int) -> bool:
	var enemy: Dictionary = actors.get(target_id, {})
	return not enemy.is_empty() and enemy.hp > 0 and enemy.life == life and (mode == Rules.DEATHMATCH or enemy.team != actor.team)

func blast_exposure(center: Vector3, actor: Dictionary) -> float:
	var height := Arena.actor_eye(actor)
	var base: Vector3 = actor.p
	var side := (base - center).cross(Vector3.UP).normalized() * 0.19
	var fraction := 0.0
	for sample: Vector3 in [base + Vector3.UP * height, base + Vector3.UP * height * 0.78 + side,
			base + Vector3.UP * height * 0.78 - side, base + Vector3.UP * height * 0.53, base + Vector3.UP * height * 0.25]:
		if Arena.world_hit(center, sample).is_equal_approx(sample):
			fraction += 0.2
	return fraction

func explode(grenade: Dictionary) -> void:
	var center: Vector3 = grenade.p
	var rocket: bool = grenade.get("weapon",3)==Equipment.LAUNCHER
	var radius := Fields.RPG_RADIUS if rocket else Fields.FRAG_RADIUS
	if not grenade.has("blast_position"):
		# A grenade can rest against a low ceiling. Never lift its origin through it.
		center = Arena.world_hit(center, center + Vector3.UP * 0.10).move_toward(center, 0.008)
	for quad: Dictionary in vehicles.values():
		var at: Vector3 = quad.p
		var power := 1.0 - at.distance_to(center) / radius
		if power > 0.0 and Arena.world_hit(center, at).is_equal_approx(at):
			damage_vehicle(quad, roundi(174.0 * power), grenade.owner)
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if actor.waiting:
			continue
		var torso: Vector3 = actor.p + Vector3.UP * Arena.actor_eye(actor) * 0.65
		var away := torso - center
		var power := 1.0 - away.length() / radius
		if power <= 0.0:
			continue
		var exposure := blast_exposure(center, actor)
		var amount := roundi(((164.0 if rocket else 133.0)*power + 36.0*(1.0-smoothstep(0.5,1.8,away.length()))) * exposure)
		power *= sqrt(exposure)
		if amount <= 0:
			continue
		var toppled := power >= 0.20
		var lateral := away.slide(Vector3.UP)
		var side := Arena.direction(actor.yaw + float(posmod(id * 19, 7) - 3) * 0.9, 0.0)
		var direction := (lateral + side * maxf(0.0, 0.45 - lateral.length())).normalized()
		var below := smoothstep(0.05, 0.85, away.normalized().y)
		var lift := lerpf(clampf(away.normalized().y * 5.0 + 1.1, -3.4, 3.4), 11.6, below)
		var impulse := (direction * lerpf(13.4, 7.0, below) + Vector3.UP * lift) * power
		var loaded_side := lateral.normalized() if lateral.length_squared() > 0.06 else side
		var pressure_point := torso - loaded_side * 0.30 - Vector3.UP * (0.53 * below)
		var down_ticks := roundi(44.0 + power * 40.0) if toppled else 0
		var previous_hit: int = actor.body_hit
		var feet: Vector3 = actor.p
		var before: Vector2 = actor.planar + actor.drift
		var motion := Vector3(before.x, actor.v, before.y)
		if actor.hp <= 0:
			push_corpse(actor, impulse, HitRegions.NONE, Vector3.ZERO, impulse.normalized())
		else:
			damage(id, grenade.owner, amount, impulse, down_ticks, int(grenade.get("weapon", 3)), false, pressure_point)
		if actor.body_hit != previous_hit:
			actor.blast_tick = tick
			actor.blast_origin = center
			actor.blast_feet = feet
			actor.blast_motion = motion
			actor.blast_power = power
	event(3, grenade.owner, int(grenade.get("weapon",3)), center, (center-Vector3(grenade.get("blast_position",center))).normalized())

func update_flags() -> void:
	var locations := Arena.flags()
	for index in range(locations.size()):
		var balance := 0
		var point: Vector3 = locations[index]
		for actor: Dictionary in actors.values():
			if (actor.hp > 0 and absf(actor.p.y - point.y) < 1.15
					and Vector2(actor.p.x - point.x, actor.p.z - point.z).length_squared() < 10):
				balance += 1 if actor.team == 0 else -1
		if balance == 0:
			continue
		progress[index] = clampf(progress[index] + signf(balance) * 0.08, -1, 1)
		if owners[index] == 0 and progress[index] <= 0:
			owners[index] = -1
		elif owners[index] == 1 and progress[index] >= 0:
			owners[index] = -1
		if absf(progress[index]) >= 0.999:
			owners[index] = 0 if progress[index] > 0 else 1

func bot_input(id: int, actor: Dictionary) -> Array:
	var position: Vector3 = actor.p
	var from := Arena.sight_position(actor, actor.yaw)
	var yaw: float = actor.yaw
	var pitch: float = actor.pitch
	if actor.down > 0 or actor.recover > 0:
		return [0, yaw, pitch]
	if actor.ladder > 0:
		return [2 if actor.ladder_down else 1, 0.0, 0.0]
	if actor.bot_seen_id != 0 and not bot_enemy_alive(actor, actor.bot_seen_id, actor.bot_seen_life):
		if actor.target == actor.bot_seen_id:
			actor.target = 0
		actor.bot_seen_id = 0
		actor.bot_seen_tick = tick - 1000
	var locations := Arena.flags()
	var goal_index := bot_objective(id, actor, locations) if Rules.uses_flags(mode) else BOT_HUNT_GOAL
	var point: Vector3 = locations[goal_index] if Rules.uses_flags(mode) else hunt_point(actor)
	var primary: int = actor.loadout[0] if slot_mask & 1 else actor.loadout[1]
	var sniper := primary in Equipment.SNIPERS
	var enemy := refresh_bot_target(id, actor, from, sniper)
	var focused: bool = actor.bot_seen_id != 0 and tick < actor.focus_until
	if not focused and enemy.is_empty() and actor.mount == 0 and tick >= actor.smoke_move_after and tick < actor.smoke_move_until:
		return bot_walk(actor, actor.smoke_goal, 25, true)
	if not enemy.is_empty() and actor.mount == 0:
		var elevation: Vector3 = actor.bot_aim_point - from
		if high_angle_engagement(elevation) or (tick < actor.high_angle_until and absf(elevation.y) > 1.8):
			actor.high_angle_until = tick + 20 if high_angle_engagement(elevation) else actor.high_angle_until
			actor.peek = {}
			return bot_shoot(id, actor, elevation)
	var station := bot_emplacement(id, actor, enemy, from)
	if not station.is_empty():
		return station
	var protection := bot_protect(id, actor, enemy)
	if not protection.is_empty():
		actor.peek = {}
		return protection
	var peek := bot_peek(id, actor, enemy)
	if not peek.is_empty():
		return peek
	if not enemy.is_empty():
		if actor.mount == 0:
			var hand := bot_supply_weapon(actor)
			if (bot_low_ammo(actor, hand, 0.0)
					and ((slot_mask & 2) == 0 or bot_low_ammo(actor, actor.loadout[1], 0.0))
					and ((slot_mask & 1) == 0 or bot_low_ammo(actor, actor.loadout[0], 0.0))):
				var retreat := bot_support(id, actor, true)
				if not retreat.is_empty():
					return retreat
		actor.support = {}
		actor.impact_until = 0
		actor.heard_until = 0
		if actor.mount > 0:
			var quad: Dictionary = vehicles[actor.mount]
			if actor.seat == 0 and quad.passenger != 0:
				return bot_drive(id, actor, point)
			if (actor.seat == 0 and position.distance_to(enemy.p) < 33.0 and absf(quad.speed) < 11.5
					and posmod(id, 4) != 0) or (actor.seat == 1 and quad.driver == 0 and absf(quad.speed) < 2.0):
				actor.return_quad = quad.id
				actor.rally_after = tick + 80
				actor.last_interact = tick
				dismount(id, actor, true)
			elif actor.seat == 0:
				return bot_drive(id, actor, point)
		if tick >= maxi(actor.spray_until, actor.rush_until) and from.distance_squared_to(actor.bot_aim_point) > 100.0:
			var utility := bot_utility(id, actor, from, point, true)
			if not utility.is_empty():
				return utility
		return bot_fight(id, actor, enemy, Vector3(actor.bot_aim_point) - from)

	if actor.mount <= 0 and tick >= actor.impact_after and tick < actor.impact_until:
		if absf(angle_difference(yaw, actor.impact_heading)) > 0.24:
			return [Arena.CROUCH, rotate_toward(yaw, actor.impact_heading, 0.066 + actor.reflex * 0.083), move_toward(pitch, 0.0, 0.06)]
	# A rotating group covers the courtyard from its own block. Only visible
	# enemies and close pursuit take priority over reaching the firing position.
	if Rules.uses_flags(mode) and not focused and actor.hp>35 and actor.mount==0:
		var flank := squad_flank(id,actor,goal_index,point)
		if flank.is_finite():
			return bot_walk(actor,flank,27,true)
	var overwatch := map_id == Arena.DISTRICT and posmod(id,4)==0 and posmod(tick+id*17,2800)<2100
	if overwatch and not focused and actor.hp>38 and actor.mount==0:
		var post := sniper_position(actor,point)
		if post[1]:
			var window_yaw := signf(position.x)*PI/2
			return [Arena.CROUCH,rotate_toward(yaw,window_yaw,0.07),0.0]
		return bot_walk(actor,post[0],26,true)

	# A squad assigned to an upper floor should not abandon its stairwell
	# for every distant shot. Nearby threats and recent hits still take priority.
	var assault := map_id == Arena.DISTRICT and point.y>position.y+1.0 and posmod(id,4)!=0
	if assault and not focused and actor.hp>32 and actor.mount==0 and (tick>=actor.heard_until or position.distance_to(actor.heard_location)>6.0):
		return bot_walk(actor,point,goal_index,true)
	if actor.mount <= 0 and not focused and tick >= actor.heard_after and tick < actor.heard_until:
		var heading := rotate_toward(yaw, actor.heard_heading, actor.turn_rate)
		var distance := position.distance_squared_to(actor.heard_location)
		if actor.mount < 0 or tick < actor.heard_travel_after or distance <= 1.8:
			return [Arena.CROUCH, heading, move_toward(pitch, 0.0, 0.045)]
		return bot_walk(actor, actor.heard_location, BOT_HEARD_GOAL, not sniper and distance > 7.0 and actor.aggression > 0.25)

	if actor.mount > 0:
		if actor.seat == 0:
			var quad: Dictionary = vehicles[actor.mount]
			if (slot_mask & 8) and actor.loadout[3] == Equipment.DRILL and quad.hp < Vehicle.MAX_HEALTH * 0.45:
				if absf(quad.speed) > 1.1:
					return [Arena.JUMP, yaw, pitch]
				actor.return_quad = quad.id
				actor.rally_after = tick + 80
				dismount(id, actor, true)
			else:
				return bot_drive(id, actor, point)
	if actor.mount > 0:
		var ride: Dictionary = vehicles[actor.mount]
		if ride.driver != 0 or absf(ride.speed) > 2.3:
			return [0, yaw, pitch]
		actor.return_quad = ride.id
		actor.rally_after = tick + 65
		dismount(id, actor, true)
	var lost_since: int = tick - actor.bot_seen_tick
	if focused and actor.mount == 0 and actor.hp > 27:
		if lost_since >= 22 and lost_since < 116 and not actor.saw_down and tick >= actor.rush_until:
			var utility := bot_utility(id, actor, from, point, false)
			if not utility.is_empty():
				return utility
		return bot_search(id, actor, primary, lost_since)
	if actor.mount == 0 and (lost_since >= 90 or actor.hp <= 28):
		var support := bot_support(id, actor)
		if not support.is_empty():
			return support
	if lost_since >= 12 and lost_since < 144:
		var utility := bot_utility(id, actor, from, point, false)
		if not utility.is_empty():
			return utility
	if focused and actor.mount == 0:
		var search := bot_search(id, actor, primary, lost_since)
		if not search.is_empty():
			return search
	var returning: bool = actor.return_quad > 0 and tick >= actor.rally_after and lost_since > 82
	if (not vehicles.is_empty() and actor.mount == 0 and tick >= actor.drive_avoid_until
			and (returning or tick - actor.last_interact > 145)
			and position.distance_to(point) > (16.5 if returning else 28.0) and posmod(id, 3) != 0):
		var parking: Dictionary = {}
		var best_distance := 11.0
		for quad: Dictionary in vehicles.values():
			var seat_point: Vector3 = quad.p + Vector3.UP * 0.6
			var distance := position.distance_to(quad.p)
			var rider: Dictionary = actors.get(quad.driver, {})
			var crew: bool = (mode != Rules.DEATHMATCH and quad.passenger == 0 and not rider.is_empty() and rider.team == actor.team
				and absf(quad.speed) < 3.7)
			if (Vehicle.can_board(quad) and (quad.driver == 0 or crew) and distance < best_distance
					and Arena.world_hit(from, seat_point).is_equal_approx(seat_point)):
				parking = quad
				best_distance = distance
		if not parking.is_empty():
			if best_distance < 3.05:
				var seat_index := 0 if parking.driver == 0 else 1
				mount_actor(id, actor, parking.id, seat_index)
				actor.vehicle_goal = Vector3.ZERO
				actor.erase("road")
				actor.return_quad = 0
				if seat_index == 1:
					return [0, yaw, pitch]
				return bot_drive(id, actor, point)
			return bot_walk(actor, parking.p, 21, best_distance > 5.2)
	var lookout := sniper or (map_id == 1 and posmod(id + floori(tick / 1860.0), 5) == 0)
	if lookout and posmod(tick + id * 41, 1860) < (1370 if sniper else 810):
		var post := sniper_position(actor, point)
		if map_id == Arena.DISTRICT:
			if post[1]:
				var window_yaw := signf(position.x)*PI/2
				return [Arena.CROUCH,rotate_toward(yaw,window_yaw,0.07),0.0]
			return bot_walk(actor,post[0],26,true)
		if post[1]:
			var view_point: Vector3 = point - position
			var heading := atan2(-view_point.x, -view_point.z)
			return [Arena.CROUCH, rotate_toward(yaw, heading, 0.065), 0.0]
		if post[2]:
			actor.ladder_down = false
			return bot_approach_ladder(actor, post[0], false)
		point = post[0]
		goal_index += 10
	if map_id == 1 and (goal_index < 10 or goal_index == BOT_HUNT_GOAL):
		for ladder: Array in Forest.ladders:
			var top: Vector3 = ladder[1]
			if absf(position.y - top.y) < 0.26 and absf(position.x - top.x) < 1.65 \
					and position.z >= top.z - 3.40 and position.z < top.z + 0.15:
				actor.ladder_down = true
				return bot_approach_ladder(actor, top - Vector3.BACK * Arena.LADDER_LANDING, true)
	if goal_index < locations.size() and position.distance_squared_to(point) < 121.0 and (map_id!=Arena.DISTRICT or absf(position.y-point.y)<1.15):
		return bot_hold_flag(id, actor, goal_index, point)
	if map_id in [Arena.DISTRICT,Arena.TRENCH_MAP] or not Rules.uses_flags(mode):
		return bot_walk(actor, point, goal_index, true)
	if map_id == 1 and goal_index < locations.size():
		if actor.flanking:
			if tick < actor.flank_until and position.distance_squared_to(actor.flank) > 10.0:
				return bot_walk(actor, actor.flank, goal_index, true)
			actor.flanking = false
		return bot_walk(actor, point, goal_index, true)
	var epoch := floori(float(tick + id * 67) / 490.0)
	if actor.route_epoch != epoch or actor.nav_goal != goal_index:
		actor.route_epoch = epoch
		actor.approach = tactical_point(position, point, id, epoch, sniper)
	if position.distance_to(actor.approach) > 2.0 and actor.approach.distance_to(point) > 2.0:
		return bot_walk(actor, actor.approach, goal_index, true)
	actor.approach = point
	return bot_walk(actor, point, goal_index, true)

# Teammates reserve approaches independently of their final flag.
func squad_flank(id: int, actor: Dictionary, goal: int, point: Vector3) -> Vector3:
	if map_id not in [Arena.DISTRICT,Arena.TRENCH_MAP]:
		return Vector3.INF
	var p: Vector3 = actor.p
	if actor.get("squad_goal",-1)!=goal or tick>=actor.get("squad_until",0):
		actor.squad_goal = goal
		actor.squad_until = tick+900+posmod(id*23,200)
		actor.squad_lane = -1
		actor.squad_stage = 0
		var above_ground := p.y > 2.0
		actor.squad_nav_until = tick + (900 if above_ground else 480)
		# An objective upstairs in the same building is best reached from inside.
		var indoor_goal := map_id == Arena.DISTRICT and point.y > 2.0 and signf(p.x) == signf(point.x)
		if point.distance_squared_to(p) < 100.0 or (above_ground and (map_id != Arena.DISTRICT or indoor_goal)):
			return Vector3.INF
		var occupied := [0,0,0]
		for peer: int in actors:
			var ally: Dictionary = actors[peer]
			if peer==id or peer>=0 or ally.team!=actor.team or ally.hp<=0:
				continue
			var lane: int = ally.get("squad_lane",-1)
			if lane in [0,1,2] and tick<ally.get("squad_until",0) and ally.squad_stage<3:
				occupied[lane]+=1
		var best := INF
		for lane in 3:
			var approach := squad_waypoint(actor,point,lane,0)
			var rank := p.distance_to(approach)*0.45 + approach.distance_to(point)*0.24
			rank += occupied[lane]*14.0 + sin(id*3.71+lane*2.7)*6.0
			if lane==2:
				rank -= 12.0
			if rank<best:
				best = rank
				actor.squad_lane = lane
	var lane: int = actor.squad_lane
	if lane<0 or lane==2 or actor.squad_stage>=3:
		return Vector3.INF
	var next := squad_waypoint(actor,point,lane,actor.squad_stage)
	if p.distance_squared_to(next)<12 or tick>=actor.squad_nav_until:
		actor.squad_stage += 1
		actor.squad_nav_until = tick+480
		if actor.squad_stage>=3:
			actor.squad_stage = 3
			return Vector3.INF
		next = squad_waypoint(actor,point,lane,actor.squad_stage)
	return next

func squad_waypoint(actor: Dictionary, goal: Vector3, lane: int, stage: int) -> Vector3:
	var team_side := -1.0 if actor.team==0 else 1.0
	var at := goal
	if lane==2:
		return goal
	if map_id==Arena.DISTRICT:
		var side := -1.0 if lane==0 else 1.0
		var target_side := signf(goal.x)
		var approach_x := 30.0*team_side if stage==0 else (0.0 if stage==1 else 30.0*target_side)
		at = Vector3(approach_x,0,side*27.0)
		if target_side==team_side and stage>=1:
			at = Vector3(30.0*team_side,0,goal.z*0.63+side*float(2-stage)*7.0)
	else:
		var side := -1.0 if lane==0 else 1.0
		at = Vector3(clampf(goal.x+side*(17.0-5.0*stage),-55.0,55.0),0,-team_side*(23.0-9.0*stage))
	at.y = Arena.ground(at.x,at.z)
	return at

func bot_objective(id: int, actor: Dictionary, locations: Array) -> int:
	if actor.objective >= 0 and tick < actor.objective_check:
		return actor.objective
	actor.objective_check = tick + 390 + posmod(id * 19, 180)
	var position: Vector3 = actor.p
	var polarity := 1.0 if actor.team == 0 else -1.0
	var allied_orders := PackedInt32Array()
	allied_orders.resize(locations.size())
	for ally_id: int in actors:
		var ally: Dictionary = actors[ally_id]
		if ally_id != id and ally_id < 0 and ally.hp > 0 and ally.team == actor.team and ally.objective >= 0:
			allied_orders[ally.objective] += 1
	var best := -INF
	var selected := 0
	for index in range(locations.size()):
		var point: Vector3 = locations[index]
		var distance := position.distance_to(point)
		var securing: bool = owners[index] == actor.team
		var under_attack := securing and progress[index] * polarity < 0.87
		var priority := 31.0 if not securing else (39.0 if under_attack else (-1.0 if posmod(id, 4) == 0 else -13.0))
		var rank := priority - distance * (0.32 if map_id != 0 else 0.72)
		if map_id == Arena.DISTRICT:
			if index in [4,5]:
				rank += 13.0 if posmod(id,4)==1 else 3.0
			elif index>=6:
				rank -= 8.0
			elif absf(position.x)>10 and signf(position.x)==signf(point.x):
				rank += 5.0
		rank -= allied_orders[index] * (24.0 if map_id==Arena.DISTRICT else (18.0 if map_id==Arena.TRENCH_MAP else 13.0))
		rank += 6.0 * sin(id * 2.17 + index * 2.43)
		if not securing and distance < 3.2:
			rank += 45.0
		if actor.objective == index:
			rank += 6.0
		if rank > best:
			best = rank
			selected = index
	if map_id == Arena.DISTRICT and selected<6 and owners[selected]!=actor.team:
		actor.objective_check = tick+900+roundi(absf(position.y-locations[selected].y)*100)
	if actor.objective != selected:
		actor.objective = selected
		actor.flanking = false
		var point: Vector3 = locations[selected]
		var defending: bool = owners[selected] == actor.team and progress[selected] * polarity < 0.87
		var needs_flank := posmod(id, 3) == 1 or (actors.size() >= 7 and posmod(id, 3) != 0)
		if map_id == 1 and actor.mount == 0 and needs_flank and not defending and position.distance_to(point) > 23.0:
			actor.flank = forest_flank(id, actor, point)
			actor.flanking = not Vector3(actor.flank).is_equal_approx(point)
			actor.flank_until = tick + maxi(600, roundi(position.distance_to(actor.flank) * 23.0))
	return selected

func hunt_point(actor: Dictionary) -> Vector3:
	var position: Vector3 = actor.p
	var current_area := DeathmatchSpawns.area_for(position)
	if tick < actor.hunt_at and position.distance_squared_to(actor.hunt_point) > 3.2:
		return actor.hunt_point
	var visit := int(actor.get("hunt_visit", 0)) + 1
	actor.hunt_visit = visit
	var preferred := -1
	if map_id == 0:
		preferred = posmod(current_area + 1 + posmod(int(actor.number) + visit, 2), 3)
	elif map_id == Arena.TRENCH_MAP:
		preferred = posmod(int(actor.number) + visit, 2)
	var candidates := DeathmatchSpawns.sample(14, preferred)
	if candidates.is_empty():
		candidates = DeathmatchSpawns.sample(14)
	var distance_ideal := 16.0 if map_id == 0 else (27.0 if map_id == Arena.TRENCH_MAP else 36.0)
	if map_id == 1 and posmod(int(actor.number) + visit, 3) == 0:
		distance_ideal = 51.0
	actor.hunt_at = tick + (randi_range(1050, 1470) if map_id == 0 else randi_range(650, 950))
	var best := -INF
	actor.hunt_point = position
	for point in candidates:
		var distance := position.distance_to(point)
		var rank := -absf(distance - distance_ideal)
		if map_id == 1 and posmod(int(actor.number) + visit, 3) != 0:
			rank -= Vector2(point.x, point.z).length() * 0.14
		if rank > best:
			best = rank
			actor.hunt_point = point
	return actor.hunt_point

func forest_flank(id: int, actor: Dictionary, goal: Vector3) -> Vector3:
	var position: Vector3 = actor.p
	var direct := (goal - position).slide(Vector3.UP)
	var side := direct.normalized().cross(Vector3.UP)
	var bias := -1.0 if posmod(id + actor.life, 2) == 0 else 1.0
	var candidates: Array = []
	for key in range(Forest.flank_waypoints.size()):
		var at: Vector2 = Forest.flank_waypoints[key]
		var point := Vector3(at.x, Arena.ground(at.x, at.y), at.y)
		var first := (point - position).slide(Vector3.UP)
		var remaining := (goal - point).slide(Vector3.UP).length()
		var extra := first.length() + remaining - direct.length()
		var offset := first.dot(side)
		if first.length() < 12.0 or remaining < 9.0 or extra > 18.0 + direct.length() * 0.28 or absf(offset) < 7.0:
			continue
		if Arena.body_blocked(point, Arena.body_height(0), 0.54):
			continue
		var edge := maxf(absf(at.x), absf(at.y))
		var score := 9.0 * signf(offset) * bias + minf(absf(offset), 32.0) * 0.35 - extra * 0.5
		score += 9.5 * smoothstep(67.0, 94.0, edge) + 6.0 * sin(id * 1.5 + key * 1.71)
		if not bot_can_see(goal + Vector3.UP * 1.55, point + Vector3.UP * 1.3):
			score += 6.0
		for ally_id: int in actors:
			var ally: Dictionary = actors[ally_id]
			if ally_id != id and ally.hp > 0 and ally.team == actor.team and ally.flanking:
				if point.distance_squared_to(ally.flank) < 225.0:
					score -= 14.0
		candidates.append([score, point])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for index in range(mini(3, candidates.size())):
		var point: Vector3 = candidates[index][1]
		var approach := Navigation.path(position, point)
		if approach.is_empty() or approach[-1].distance_squared_to(point) > 9.0:
			continue
		var exit := Navigation.path(point, goal)
		if not exit.is_empty() and exit[-1].distance_squared_to(goal) <= 9.0:
			return point
	return goal

func bot_hold_flag(id: int, actor: Dictionary, flag: int, point: Vector3) -> Array:
	var position: Vector3 = actor.p
	actor.flanking = false
	var polarity := 1.0 if actor.team == 0 else -1.0
	var defending: bool = owners[flag] == actor.team and progress[flag] * polarity >= 0.87
	var patrol: bool = defending and posmod(id, 4) != 0 and tick >= actor.patrol_after
	if actor.station_flag != flag or actor.station_defends != defending or patrol:
		actor.station_flag = flag
		actor.station_defends = defending
		actor.patrol_after = tick + 560 + posmod(id * 41, 365)
		actor.patrol_leg += int(patrol)
		var radius := 5.2 + posmod(id, 4) * 0.75 if defending else 1.45 + posmod(id, 4) * 0.24
		if map_id == Arena.DISTRICT:
			radius = 2.2+posmod(id,3)*0.36 if defending else 1.1+posmod(id,5)*0.36
		var best := INF
		actor.station = point
		for slot in range(10):
			var heading := TAU * posmod(slot + id * 3 + actor.patrol_leg * 3, 10) / 10.0
			var spot := point + Arena.direction(heading, 0.0) * radius
			spot.y = Arena.floor_height(spot, point.y + 0.12)
			if absf(spot.y - point.y) > 0.85 or Arena.body_blocked(spot, Arena.body_height(0), 0.45):
				continue
			var eye := point + Vector3.UP
			if not Arena.world_hit(spot + Vector3.UP, eye).is_equal_approx(eye) and (not defending or map_id!=Arena.DISTRICT):
				continue
			var rank := float(slot) * 0.9 + position.distance_to(spot) * 0.28
			if patrol and spot.distance_squared_to(position) < 9.0:
				rank += 12.0
			for ally_id: int in actors:
				var ally: Dictionary = actors[ally_id]
				if ally_id != id and ally_id < 0 and ally.hp > 0 and ally.team == actor.team and ally.objective == flag and ally.station_flag == flag:
					if spot.distance_squared_to(ally.station) < 3.0:
						rank += 13.0
			if rank < best:
				best = rank
				actor.station = spot
	var station: Vector3 = actor.station
	if position.distance_squared_to(station) > 0.85:
		return bot_walk(actor, station, flag, not defending and position.distance_squared_to(station) > 19.0)
	var outward := (station - point).slide(Vector3.UP)
	var heading := atan2(-outward.x, -outward.z) if not outward.is_zero_approx() else id * 2.4
	heading += sin(float(tick) * 0.016 + id) * 0.17
	return [0, rotate_toward(actor.yaw, heading, 0.039), move_toward(actor.pitch, 0.0, 0.05)]

func window_step(actor: Dictionary, goal: Vector3) -> Array:
	var p: Vector3 = actor.p
	if p.y>0.8 or absf(goal.y)>0.1 or absf(goal.x-p.x)>4.65 or absf(goal.z-p.z)>0.82:
		return []
	for box: AABB in Forest.boxes_between(Arena.District.windows,p,goal,0.0):
		var mid := box.get_center()
		if mid.y>2 or absf(mid.z-goal.z)>0.1 or (mid.x-p.x)*(mid.x-goal.x)>=0:
			continue
		var idx: int = Arena.District.by_box[box]
		var heading := -signf(goal.x-p.x)*PI/2
		var yaw := rotate_toward(actor.yaw,heading,0.14)
		if absf(angle_difference(yaw,heading))>0.06:
			return [0,yaw,0.0]
		if not (broken[idx>>3]&(1<<(idx&7))):
			var button := Arena.SIDEARM if not (slot_mask&1) or ((slot_mask&2) and actor.magazines[actor.loadout[0]]<=0) else 0
			return [button|(0 if actor.fire_held else Arena.FIRE),heading,-0.06]
		if absf(mid.x-p.x)>1.25:
			return [1,heading,0.0]
		actor.vault_yaw = heading
		actor.erase("vault_target")
		actor.vault_end = tick+37
		return [1|Arena.JUMP|Arena.CROUCH,heading,0.0]
	return []

func stair_load_for(actor: Dictionary, goal_index: int) -> Dictionary:
	var load_by_stair := {}
	if map_id != Arena.DISTRICT or mode == Rules.DEATHMATCH:
		return load_by_stair
	# Keep committed bots on their staircase until they clear it. A route
	# interrupted by combat stops counting after a short grace period.
	var current: Vector3i = actor.get("nav_stair", Vector3i.ZERO)
	var position: Vector3 = actor.p
	if (current != Vector3i.ZERO and absf(position.z - current.z * 12.0) < 1.9
			and absf(position.x) > 19.0 and absf(position.x) < 25.2):
		return load_by_stair
	# During an active capture, the pressure of a concentrated push pays off.
	var contested := (goal_index >= 0 and goal_index < owners.size()
		and absf(progress[goal_index]) > 0.1 and absf(progress[goal_index]) < 0.92)
	for ally: Dictionary in actors.values():
		if ally.number == actor.number or ally.team != actor.team or ally.hp <= 0 or ally.down or ally.waiting:
			continue
		var entrance: Vector3i = ally.get("nav_stair", Vector3i.ZERO)
		if entrance == Vector3i.ZERO or tick >= ally.get("nav_stair_until", 0):
			continue
		var weight := 0.45 if contested and ally.nav_goal == goal_index else 1.0
		load_by_stair[entrance] = load_by_stair.get(entrance, 0.0) + weight
	return load_by_stair

func bot_walk(actor: Dictionary, point: Vector3, goal_index: int, sprint: bool) -> Array:
	var position: Vector3 = actor.p
	var delta := point - position
	var direct_range := 49.0 if goal_index == BOT_COVER_GOAL else 8.0
	var close := delta.length_squared() <= direct_range and absf(delta.y) <= 0.30
	if close:
		close = Navigation.short_walk(position, point, Arena.CROUCH_HEIGHT) if delta.length_squared() <= 12.25 \
			else Navigation.clear_walk(position, point, Arena.CROUCH_HEIGHT)
	var moved_goal: bool = Vector3(actor.nav_point).distance_squared_to(point) > (0.50 if goal_index < 10 else 7.0)
	var new_path := false
	var stalled := false
	if tick >= actor.nav_check:
		stalled = position.distance_squared_to(actor.nav_probe) < 1.44 or actor.path.is_empty()
		actor.nav_probe = position
		actor.nav_check = tick + 76
	if actor.nav_goal != goal_index or moved_goal or (stalled and not close):
		actor.nav_goal = goal_index
		actor.nav_check = tick + 76
		actor.nav_probe = position
		actor.nav_point = point
		var overground := map_id == Arena.TRENCH_MAP and ((goal_index >= 10 and goal_index != BOT_HUNT_GOAL)
			or posmod(int(actor.number) + int(actor.get("hunt_visit", 0)), 3) == 1)
		actor.path = PackedVector3Array() if close else Navigation.path(position, point, [], overground, stair_load_for(actor, goal_index))
		new_path = true
	var path: PackedVector3Array = actor.path
	while not path.is_empty() and (position - path[0]).slide(Vector3.UP).length_squared() < 0.26 and absf(position.y - path[0].y) < 0.48:
		path.remove_at(0)
		new_path = true
	if new_path:
		for index in range(mini(4, path.size() - 1), 0, -1):
			if Navigation.short_walk(position, path[index], Arena.CROUCH_HEIGHT):
				path = path.slice(index)
				break
	actor.path = path
	if map_id == Arena.DISTRICT:
		if new_path or close:
			actor.nav_stair = Navigation.first_district_stair(path)
		if actor.get("nav_stair", Vector3i.ZERO) != Vector3i.ZERO:
			actor.nav_stair_until = tick + 75
	if not close and not path.is_empty():
		delta = path[0] - position
		if map_id == Arena.DISTRICT:
			var entry := window_step(actor,path[0])
			if not entry.is_empty():
				return entry
		for link: Array in Navigation.jump_links.get(map_id,{}).get(path[0],[]):
			if position.distance_squared_to(link[0])>0.68 and position.distance_squared_to(link[1])>0.42:
				continue
			var jump: Array = actor.get("nav_jump_plan",[])
			if jump.is_empty() or jump[0]!=path[0] or jump[1]!=actor.weapon:
				var plan := Navigation.find_jump(link[0],path[0],actor.weapon)
				if plan.is_empty():
					continue
				jump = [path[0],actor.weapon,plan[0],plan[1]]
				actor.nav_jump_plan = jump
			var launch: Vector3 = jump[2]
			if position.distance_squared_to(launch)>0.0016:
				var approach := launch-position
				return [1|Arena.CROUCH,atan2(-approach.x,-approach.z),0.0]
			var heading := atan2(launch.x-path[0].x,launch.z-path[0].z)
			actor.vault_yaw = heading
			actor.vault_target = path[0]
			actor.vault_end = tick+int(jump[3])+3
			return [1|Arena.JUMP|Arena.CROUCH,heading,0.0]
	if map_id == Arena.DISTRICT and position.y<0.25 and (absf(position.x)<10 or absf(position.x)>26):
		sprint = true
	var yaw: float = actor.yaw
	if delta.slide(Vector3.UP).length_squared() < 0.08:
		return [0, yaw, move_toward(float(actor.pitch), 0.0, 0.05)]
	var heading := atan2(-delta.x, -delta.z)
	yaw = rotate_toward(yaw, heading, 0.09)
	var keys := 0
	if absf(angle_difference(yaw, heading)) < (0.24 if delta.length_squared() < 4.0 else 0.49):
		var crouch := bot_needs_crouch(position, Arena.direction(yaw, 0.0), actor.stance == 1)
		keys = 1 | (Arena.CROUCH if crouch else (Arena.RUN if sprint else 0))
		if not crouch and (map_id!=Arena.DISTRICT or absf(position.x)<9.7 or absf(position.x)>26.3) and absf(delta.y) < 0.23 and absf(float(actor.v)) < 0.12 and (map_id != 0 or position.y < 0.3 or path.is_empty()):
			var front := position + Arena.direction(yaw, 0.0) * 0.55
			if (Arena.horizontal_step(position, front, true, Arena.body_height(0)).is_equal_approx(position)
					and not Arena.body_blocked(front + Vector3.UP * 0.58, Arena.body_height(0))):
				keys |= Arena.JUMP
	return [keys, yaw, move_toward(float(actor.pitch), 0.0, 0.05)]

func bot_needs_crouch(position: Vector3, direction: Vector3, crouched: bool) -> bool:
	var probe := position + direction * 0.25
	if Arena.obstacles(position, probe).is_empty():
		return false
	if crouched and Arena.body_blocked(position, Arena.STANDING_HEIGHT):
		return true
	return Arena.horizontal_step(position, probe, true, Arena.STANDING_HEIGHT).is_equal_approx(position) and \
		not Arena.horizontal_step(position, probe, true, Arena.CROUCH_HEIGHT).is_equal_approx(position)

func tactical_point(position: Vector3, goal: Vector3, id: int, epoch: int, sniper: bool) -> Vector3:
	var direction := (goal - position).slide(Vector3.UP)
	if direction.length_squared() < 78.0 or absf(goal.y - position.y) > 2.0:
		return goal
	var side := direction.normalized().cross(Vector3.UP)
	var bias := -1.0 if posmod(id + epoch, 2) == 0 else 1.0
	for index in range(4):
		var radius := minf(direction.length() * 0.28, 12.0 if sniper else 7.5)
		var probe := position.lerp(goal, 0.53 + 0.08 * posmod(id + index, 3))
		probe += side * radius * (bias if index < 2 else -bias) * (1.0 if index % 2 == 0 else 0.46)
		if maxf(absf(probe.x), absf(probe.z)) >= Arena.bounds() - 0.8:
			continue
		probe.y = Arena.ground(probe.x, probe.z)
		if not Arena.body_blocked(probe, Arena.body_height(0), 0.45):
			return probe
	return goal

func sniper_position(actor: Dictionary, flag: Vector3) -> Array:
	var position: Vector3 = actor.p
	if map_id == Arena.DISTRICT:
		var posts := Arena.District.window_posts
		if posts.is_empty():
			return [flag,false,false]
		var post: Vector3 = actor.get("district_post",Vector3.INF)
		if not post.is_finite() or tick>=actor.get("district_post_until",0):
			var best := INF
			for candidate: Vector3 in posts:
				if signf(candidate.x) != (-1.0 if actor.team==0 else 1.0):
					continue
				var rank := position.distance_to(candidate)*0.32 + sin(candidate.z*0.91+candidate.y*0.68+actor.number*2.7)*12
				rank += absf(candidate.y-(3.0+posmod(int(actor.number)/4,3)*3.0))*1.65
				for ally: Dictionary in actors.values():
					if ally.hp>0 and ally.team==actor.team and ally.number!=actor.number and candidate.distance_squared_to(ally.get("district_post",Vector3.INF))<9.0:
						rank += 28
				if rank<best:
					best = rank
					post = candidate
			actor.district_post = post
			actor.district_post_until = tick+1000+posmod(int(actor.number)*53,450)
		return [post,position.distance_to(post)<0.85,false]
	if map_id == 0:
		if not actor.has("post_flag") or actor.post_flag != flag or tick >= int(actor.get("post_check", 0)):
			actor.post_flag = flag
			actor.post_check = tick + 285
			var at := Vector3(-29.5 if flag.x < 0.0 else 29.5, 0.0, 8.0 if actor.team == 0 else -8.0)
			at.y = Arena.ground(at.x, at.z)
			var best := INF
			for deck: AABB in Arena.Layout.decks:
				var perch := deck.get_center()
				perch.y = deck.end.y
				var distance := perch.distance_to(flag)
				if distance < 8.0 or Arena.body_blocked(perch, Arena.body_height(1), 0.42):
					continue
				var watch := flag + Vector3.UP * 0.92
				if not Arena.world_hit(perch + Vector3.UP * 1.15, watch).is_equal_approx(watch):
					continue
				var rank := absf(distance - 23.0) + position.distance_to(perch) * 0.37
				rank += sin(float(actor.number) * 2.43 + perch.z * 1.47) * 5.0
				if rank < best:
					at = perch
					best = rank
			actor.post_point = at
		var at: Vector3 = actor.post_point
		return [at, position.distance_to(at) < 1.65, false]
	if map_id == Arena.TRENCH_MAP:
		var side := -1.0 if flag.x < 0.0 or (is_zero_approx(flag.x) and posmod(int(actor.number), 2) == 0) else 1.0
		var post := Vector3(51.0 * side, 0.0, 43.4 if actor.team == 0 else -43.4)
		post.y = Arena.ground(post.x, post.z)
		return [post, position.distance_to(post) < 1.65, false]
	if actor.get("post_flag") != flag:
		var best := INF
		for ladder: Array in Forest.ladders:
			var top_point: Vector3 = ladder[1]
			var distance := top_point.distance_to(flag)
			var score: float = position.distance_to(ladder[0]) * 0.55 + absf(distance - 25.0)
			var lookout := top_point + Vector3(0, 1.25, -0.8)
			if not bot_can_see(lookout, flag + Vector3.UP * 1.1):
				score += 29.0
			score += 8.0 * sin(float(actor.number) * 1.17 + top_point.x)
			if score < best:
				best = score
				actor.post_ladder = ladder
		actor.post_flag = flag
	var selected: Array = actor.post_ladder
	var foot: Vector3 = selected[0]
	var top: Vector3 = selected[1]
	if absf(position.x - top.x) < 1.8 and absf(position.y - top.y) < 0.20 \
			and position.z < top.z + 0.24 and position.z > top.z - 3.5:
		return [top, true, false]
	var lane := foot + Vector3.BACK * Arena.LADDER_HANG
	if absf(position.y - foot.y) < 1.15 and position.distance_squared_to(lane) < 6.0 and position.z > top.z:
		return [lane, false, true]
	return [lane + Vector3.BACK * 0.55, false, false]

func bot_approach_ladder(actor: Dictionary, point: Vector3, down: bool) -> Array:
	var position: Vector3 = actor.p
	var yaw: float = actor.yaw
	if Arena.ladder_at(position, down) != 0:
		return [(2 if down else 1) if absf(angle_difference(yaw, 0.0)) < 0.78 else 0,
			rotate_toward(yaw, 0.0, 0.22), 0.0]
	var offset := point - position
	var heading := atan2(-offset.x, -offset.z)
	yaw = rotate_toward(yaw, heading, 0.22)
	return [1 if absf(angle_difference(yaw, heading)) < 0.40 else 0, yaw, 0.0]

# Start from a confirmed firing position, find a reachable lateral point hidden by geometry.
func bot_peek(id: int, actor: Dictionary, enemy: Dictionary) -> Array:
	var p: Vector3 = actor.p
	if actor.mount or actor.reload or actor.throw_at or actor.hp < 32 or actor.bot_seen_id == 0:
		actor.peek = {}
		return []
	var plan: Dictionary = actor.peek
	if plan.is_empty():
		if enemy.is_empty() or tick < actor.peek_after or actor.cycle_until <= tick or tick < actor.spray_until or tick < actor.rush_until:
			return []
		actor.peek_after = tick + randi_range(38, 84)
		var aim: Vector3 = actor.bot_aim_point - p
		if aim.length() < 4.5 or randf() > (0.72 if actor.weapon in Equipment.SHOTGUNS else 0.34 + actor.reflex * 0.33):
			return []
		var side := aim.cross(Vector3.UP).normalized() * (1.0 if id % 2 == 0 else -1.0)
		for distance: float in [1.25, -1.25, 2.15, -2.15]:
			var spot := p + side * distance
			spot.y = Arena.floor_height(spot, p.y + 0.24)
			var eye := spot + Vector3.UP * 1.55
			if absf(spot.y - p.y) > 0.22 or Arena.world_hit(actor.bot_aim_point, eye).is_equal_approx(eye):
				continue
			if Arena.body_blocked(spot, 1.8) or not Navigation.short_walk(p, spot):
				continue
			actor.peek = {target = actor.target, origin = p, hide = spot, returning = false,
				wait = 0, expires = tick + 110, yaw = atan2(-aim.x, -aim.z)}
			break
		return []
	if plan.target != actor.bot_seen_id or tick > plan.expires or p.distance_squared_to(plan.origin) > 8.0:
		actor.peek = {}
		return []
	var destination: Vector3 = plan.origin if plan.returning else plan.hide
	var yaw := rotate_toward(actor.yaw, plan.yaw, 0.095)
	var offset := (destination - p).slide(Vector3.UP)
	if offset.length_squared() < 0.041:
		if plan.returning:
			actor.peek = {}
			actor.peek_after = tick + randi_range(14, 46)
			return []
		if plan.wait == 0:
			plan.wait = maxi(tick + randi_range(6, 18), actor.cooldown - 12)
		plan.returning = tick >= plan.wait
		return [0, yaw, actor.pitch]
	var right := Arena.direction(yaw, 0).cross(Vector3.UP)
	return [8 if offset.dot(right) > 0 else 4, yaw, actor.pitch]

func bot_emplacement(id: int, actor: Dictionary, enemy: Dictionary, eye: Vector3) -> Array:
	if actor.mount < 0:
		var outside_arc := false
		if map_id == Arena.TRENCH_MAP and not enemy.is_empty():
			var offset: Vector3 = actor.bot_aim_point - eye
			outside_arc = absf(angle_difference(atan2(-offset.x, -offset.z), Arena.gun_heading(-actor.mount - 1))) > 0.60
		if outside_arc or tick >= actor.gun_until or actor.magazines[Equipment.MG] == 0 or actor.hp < 30:
			dismount(id, actor, true)
			actor.gun_check = tick + 480
		elif enemy.is_empty():
			var base := Arena.gun_heading(-actor.mount - 1) if map_id == Arena.TRENCH_MAP else float(actor.gun_yaw)
			return [0, rotate_toward(actor.yaw, base + sin(tick * 0.028) * 0.49, 0.055), 0.0]
		return []
	if actor.mount or tick < actor.gun_check or map_id == 0 or actor.throw_at or actor.reload or actor.magazines[Equipment.MG] == 0:
		return []
	actor.gun_check = tick + 30
	if randf() > 0.42:
		return []
	var mounts := Arena.gun_mounts()
	for index in mounts.size():
		var at: Vector3 = mounts[index] + Vector3.UP * 1.15
		if gun_seats.has(index + 1) or at.distance_squared_to(eye) > 10.0 or absf(at.y - eye.y) > 1.15:
			continue
		if not Arena.world_hit(eye, at).is_equal_approx(at):
			continue
		if map_id == Arena.TRENCH_MAP and not enemy.is_empty() and absf(angle_difference(actor.yaw, Arena.gun_heading(index))) > 0.65:
			continue
		actor.gun_yaw = actor.yaw
		actor.gun_until = tick + randi_range(190, 450)
		mount_actor(id, actor, -index - 1, 0)
		return [0, actor.yaw, 0.0]
	return []

func bot_protect(id: int, actor: Dictionary, enemy: Dictionary) -> Array:
	if actor.mount != 0 or actor.throw_at > 0:
		return []
	var position: Vector3 = actor.p
	if not enemy.is_empty() and position.distance_squared_to(enemy.p) < 30.0:
		actor.cover_until = 0
		return []
	var slot: int = actor.weapon
	var needs_reload: bool = actor.reload > 0 or (actor.magazines[slot] < 2 and actor.reserve[slot] > 0)
	var pressure: bool = tick < actor.under_fire_until and (actor.hp <= 68 or posmod(id, 4) == 0)
	if tick >= actor.cover_until and tick >= actor.cover_check and (needs_reload or pressure):
		actor.cover_check = tick + 59 + posmod(id, 19)
		var threat: Vector3 = actor.bot_seen if tick - actor.bot_seen_tick < 145 else Vector3.INF
		if not threat.is_finite() and tick < actor.impact_until:
			threat = position + Arena.direction(actor.impact_heading, 0.0) * 13.0
		if threat.is_finite():
			var spot := bot_cover_point(id, actor, threat)
			if spot.is_finite():
				actor.cover_point = spot
				actor.cover_yaw = atan2(spot.x - threat.x, spot.z - threat.z)
				actor.cover_until = tick + 113
				actor.cover_settled = false
	if tick >= actor.cover_until:
		return []
	if position.distance_squared_to(actor.cover_point) > 1.18:
		return bot_walk(actor, actor.cover_point, BOT_COVER_GOAL, true)
	if not actor.cover_settled:
		actor.cover_settled = true
		actor.cover_until = tick + (56 if needs_reload else 37)
	var keys := Arena.CROUCH | (Arena.RELOAD if needs_reload else 0)
	return [keys, rotate_toward(float(actor.yaw), float(actor.cover_yaw), 0.065), move_toward(float(actor.pitch), 0.0, 0.04)]

func bot_cover_point(id: int, actor: Dictionary, threat: Vector3) -> Vector3:
	var position: Vector3 = actor.p
	var away := (position - threat).slide(Vector3.UP).normalized()
	if away.is_zero_approx():
		return Vector3.INF
	var origin := threat + Vector3.UP * 1.25
	var current_eye := position + Vector3.UP * 1.40
	if not Arena.world_hit(origin, current_eye).is_equal_approx(current_eye):
		return Vector3.INF
	var fires := active_fire(position, 12.0)
	var side := 1.0 if posmod(id, 2) == 0 else -1.0
	var best := INF
	var cover := Vector3.INF
	for angle: float in [0.0, 0.68, -0.68, 1.32, -1.32, 1.85, -1.85]:
		var heading := away.rotated(Vector3.UP, angle * side)
		for distance: float in [3.4, 6.2]:
			var spot := position + heading * distance
			if maxf(absf(spot.x), absf(spot.z)) > Arena.bounds() - 0.5:
				continue
			spot.y = Arena.floor_height(spot, position.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
			if Arena.body_blocked(spot, Arena.body_height(0), 0.37) or not Navigation.clear_walk(position, spot):
				continue
			var eye := spot + Vector3.UP * 1.02
			var wall := Arena.world_hit(origin, eye)
			if wall.is_equal_approx(eye) or wall.distance_squared_to(eye) < 0.22:
				continue
			if not fires.is_empty() and fire_on_stride(position, spot, fires):
				continue
			var rank := distance * 0.7 + absf(angle) - minf(wall.distance_to(eye), 5.0) * 0.2
			for ally: Dictionary in actors.values():
				if ally.number==actor.number or ally.hp<=0 or ally.team!=actor.team or mode==Rules.DEATHMATCH:
					continue
				var claimed: bool = tick<ally.cover_until and spot.distance_squared_to(ally.cover_point)<4.0
				if spot.distance_squared_to(ally.p)<4.0 or claimed:
					rank += 6.0
			if rank < best:
				best = rank
				cover = spot
	return cover

func bot_search(id: int, actor: Dictionary, primary: int, lost_since: int) -> Array:
	# Frozen observation only. Never read a hidden opponent's current transform.
	var position: Vector3 = actor.p
	var last: Vector3 = actor.bot_seen
	var offset := last - position
	var closing: bool = actor.saw_down or primary in Equipment.SHOTGUNS or primary in Equipment.SMGS or actor.aggression > 0.48
	var wait := 10 if closing else 35 + posmod(id, 28)
	var hold: bool = primary in Equipment.SNIPERS and offset.length() > 13.0 and not actor.saw_down
	var motion: Vector2 = actor.bot_aim_velocity
	var prediction := Vector3(motion.x, 0, motion.y).limit_length(4.5) * 0.46
	if not actor.saw_down and motion.length() < 0.65:
		prediction = offset.slide(Vector3.UP).normalized().cross(Vector3.UP) * (1.7 if id % 2 else -1.7)
	var watch := offset + prediction * 0.45
	if not hold and lost_since >= wait and actor.hp > 27:
		if not Vector3(actor.search_goal).is_finite():
			actor.search_goal = last
			for displacement: Vector3 in [prediction, prediction * 0.5]:
				var probe := last + displacement
				probe.y = Arena.floor_height(probe, last.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
				if absf(probe.y - last.y) < 0.45 and Navigation.short_walk(last, probe) and not Arena.body_blocked(probe, Arena.body_height(0)):
					actor.search_goal = probe
					break
		var goal: Vector3 = actor.search_goal
		if position.distance_squared_to(goal) > 1.8:
			return bot_walk(actor, goal, BOT_SEARCH_GOAL, position.distance_squared_to(goal) > (5.0 if closing else 55.0))
		if actor.search_stage == 0:
			actor.search_stage = 1
			var side := Arena.direction(actor.yaw, 0.0).cross(Vector3.UP)
			for sign_x: float in [1.0, -1.0]:
				var flank := position + side * sign_x * 2.45
				flank.y = Arena.floor_height(flank, position.y + 0.25)
				if absf(flank.y - position.y) < 0.4 and Navigation.short_walk(position, flank) and not Arena.body_blocked(flank, Arena.body_height(0)):
					actor.search_goal = flank
					break
		watch = last - position
	var scan := sin(lost_since * 0.055 + id) * (0.075 if hold or lost_since < wait else 0.88)
	var heading := atan2(-watch.x, -watch.z) + scan
	var pitch := atan2(watch.y - (1.2 if actor.saw_down else 0.3), maxf(1.0, watch.slide(Vector3.UP).length()))
	var keys := Arena.CROUCH | (Arena.AIM if hold else 0)
	return [keys, rotate_toward(actor.yaw, heading, 0.105), move_toward(actor.pitch, pitch, 0.055)]

func bot_fight(id: int, actor: Dictionary, enemy: Dictionary, aim: Vector3) -> Array:
	var primary: int = actor.loadout[0] if (slot_mask & 1) != 0 else actor.loadout[1]
	var shotgun := primary in Equipment.SHOTGUNS
	var range_to_enemy := aim.length()
	var engage := (9.0 if primary == Equipment.NOVA else 6.5) if shotgun else (10.0 if primary in Equipment.SMGS else 13.0)
	var can_push: bool = actor.mount == 0 and actor.hp > 35 and not actor.reload and actor.throw_at == 0 and primary not in Equipment.SNIPERS
	if can_push and tick >= maxi(actor.rush_after, actor.spray_until) and range_to_enemy > engage:
		actor.rush_after = tick + randi_range(65, 110)
		if shotgun or primary in Equipment.SMGS or enemy.down or enemy.reload or randf() < 0.18 + actor.aggression * 0.56:
			actor.rush_until = tick + randi_range(45, 80)
			actor.rush_after = actor.rush_until + randi_range(30, 70)
	if can_push and range_to_enemy > engage and (tick < actor.rush_until or shotgun):
		var position: Vector3 = actor.p
		var direct: Vector3 = enemy.p
		var side := aim.slide(Vector3.UP).normalized().cross(Vector3.UP)
		var flank := direct - aim.slide(Vector3.UP).normalized() * 3.2 + side * (3.7 if posmod(id, 2) == 0 else -3.7)
		flank.y = Arena.floor_height(flank, direct.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
		if aim.length() > 15.0 and absf(position.y - direct.y) < 1.3 and not Arena.body_blocked(flank, Arena.body_height(0)):
			direct = flank
		return bot_walk(actor, direct, 23, range_to_enemy > engage + 1.0)
	return bot_shoot(id, actor, aim)

func high_angle_engagement(aim: Vector3) -> bool:
	return absf(aim.y) > 2.4 and absf(aim.y) > aim.slide(Vector3.UP).length() * 0.59 and aim.length() < 33.0

func bot_shoot(id: int, actor: Dictionary, aim: Vector3) -> Array:
	var style := posmod(id, 4)
	var keys := 0
	var range_to_enemy := aim.length()
	var primary: int = actor.loadout[0]
	if (slot_mask & 1) == 0 or ((slot_mask & 2) != 0 and range_to_enemy < 9 and primary in Equipment.SNIPERS):
		keys |= Arena.SIDEARM
	var weapon: int = actor.loadout[1] if keys & Arena.SIDEARM else primary
	if actor.mount < 0:
		weapon = Equipment.MG
		keys = 0
	elif actor.magazines[weapon] + actor.reserve[weapon] == 0 and (slot_mask & 2) != 0:
		weapon = actor.loadout[1]
		keys |= Arena.SIDEARM
	var firing_range := 15.0 if weapon == Equipment.NOVA else (11.0 if weapon == Equipment.XM1014
		else (76.0 if weapon in Equipment.SNIPERS else 42.0))
	match weapon:
		Equipment.VSS: firing_range = 54.0
		Equipment.UMP, Equipment.P90: firing_range = 29.0
		Equipment.MAC10, Equipment.TEC9: firing_range = 23.0
		Equipment.MG3: firing_range = 51.0
	if Equipment.slot_for(weapon) == 1:
		firing_range = 31.0 if weapon in [Equipment.DEAGLE, Equipment.REVOLVER, Equipment.USP] else 21.0
	if weapon == Equipment.GLOCK:
		actor.glock_burst = range_to_enemy < (9.0 if style == 1 or style == 3 else 4.5)
	var spray := bot_spray(id, actor, weapon, range_to_enemy)
	if spray and not actor.spray_panic and tick >= actor.spray_switch:
		actor.spray_switch = actor.spray_until
		var alternate := bot_spray_target(id, actor, 21.0)
		if alternate[0] != 0:
			actor.target = alternate[0]
			remember_bot_target(actor, actors[actor.target], alternate[1], true)
			aim = Vector3(alternate[1]) - Arena.sight_position(actor, actor.yaw)
			range_to_enemy = aim.length()
	var velocity: Vector2 = actor.bot_aim_velocity
	var travel: float = range_to_enemy / Equipment.SPEED[weapon]
	aim += Vector3(velocity.x, 0, velocity.y) * travel * (0.83 if style != 3 else 0.55)
	aim.y += Equipment.gravity(weapon) * travel * travel * 0.5
	var control: float = [0.90, 0.79, 0.94, 0.62][style]
	if spray and actor.spray_panic:
		control *= 0.65
	var kick: Vector2 = actor.kick * control
	var sway: float = sin(tick * 0.11 + id * 1.9) * [0.012, 0.021, 0.008, 0.032][style]
	var horizontal_sway: float = cos(tick * 0.075 + id * 1.3) * [0.016, 0.026, 0.012, 0.036][style]
	var goal := atan2(-aim.x, -aim.z) + horizontal_sway - kick.x
	var turn_speed: float = [0.041, 0.057, 0.036, 0.049][style]
	if range_to_enemy < 5.0 or tick < actor.flash_return:
		turn_speed += (0.045 + 0.12 * actor.reflex) * smoothstep(0.05, 0.85, absf(angle_difference(actor.yaw, goal)))
	var yaw := rotate_toward(float(actor.yaw), goal, turn_speed)
	var aim_pitch := atan2(aim.y, Vector2(aim.x, aim.z).length()) + sway - kick.y
	var pitch := move_toward(float(actor.pitch), aim_pitch, 0.045)
	var window := posmod(tick + id * 11, [65, 77, 92, 61][style])
	var fire_window: int = [17, 34, 13, 26][style]
	if weapon == Equipment.MG3:
		fire_window += 6
	elif weapon == Equipment.VSS:
		actor.vss_auto = spray or range_to_enemy < (24.0 if style == 1 or style == 3 else 11.0)
		fire_window = mini(22 if actor.vss_auto else 16, fire_window)
	if range_to_enemy < 5.0:
		fire_window = maxi(fire_window, 46)
	var precision := weapon in Equipment.SNIPERS or weapon in [Equipment.DEAGLE, Equipment.REVOLVER, Equipment.VSS, Equipment.USP]
	var tolerance := 0.034 if precision else (0.105 if weapon in Equipment.SHOTGUNS else 0.067)
	var vertical_error := absf(aim_pitch - pitch)
	if (range_to_enemy <= firing_range and tick >= actor.aim_after and (spray or window < fire_window)
			and absf(angle_difference(yaw, goal)) < tolerance and vertical_error < tolerance * 1.65):
		if Equipment.automatic(weapon, actor.vss_auto) or tick >= actor.cooldown and not actor.fire_held:
			var eye := Arena.sight_position(actor, yaw)
			var line := eye + Arena.direction(yaw + actor.kick.x, pitch + actor.kick.y) * range_to_enemy
			var contact := actor_hit(id, eye, line)
			var blocker: int = contact[0]
			if not spray or not actor.spray_panic or range_to_enemy > 5.0:
				keys |= Arena.AIM
			if (blocker == 0 or mode == Rules.DEATHMATCH or actors[blocker].team != actor.team) and bot_can_see(eye, contact[1]):
				keys |= Arena.FIRE
	if (style == 0 or style == 2) and range_to_enemy > 11.0:
		keys |= Arena.CROUCH
	elif style == 1 or style == 3:
		if window < 16:
			keys |= 4 if posmod(id + floori(tick / 180.0), 2) == 0 else 8
		if ((primary in Equipment.SHOTGUNS or style == 1) and range_to_enemy > 9.0
				and actor.mount == 0 and absf(angle_difference(yaw, goal)) < 0.23):
			keys |= 1
	if weapon == Equipment.MG3 and range_to_enemy > 14.0:
		keys = (keys & ~15) | Arena.CROUCH
	if actor.mount == 0 and (high_angle_engagement(aim) or tick < actor.high_angle_until):
		return [keys & ~31, yaw, pitch]
	if actor.mount == 0 and range_to_enemy > firing_range:
		return bot_walk(actor, actor.bot_seen, 24, true)
	if actor.mount == 0 and range_to_enemy < 12.0 and style % 2 == 0 and window < 10 + posmod(id, 11):
		keys = (keys & ~Arena.CROUCH) | (4 if posmod(id + floori(tick / 90.0), 2) == 0 else 8)
	if actor.mount == 0 and weapon in Equipment.SNIPERS and range_to_enemy < 18.0:
		var back := Vector3(actor.p) - Arena.direction(yaw, 0.0) * 0.75
		if not Arena.body_blocked(back, Arena.body_height(0)):
			keys = (keys & ~Arena.CROUCH) | 2
	elif actor.mount == 0 and Equipment.slot_for(weapon) == 1 and not precision:
		if range_to_enemy > 13.0:
			keys = (keys & ~Arena.CROUCH) | 1
		elif range_to_enemy < 8.0 and window < 22:
			keys |= 4 if posmod(id + floori(tick / 130.0), 2) == 0 else 8
	return [keys, yaw, pitch]

func bot_spray(id: int, actor: Dictionary, weapon: int, distance: float) -> bool:
	if weapon not in BOT_SPRAY_WEAPONS or distance > 25.0 or actor.reload > 0 or actor.magazines[weapon] < 2:
		actor.spray_until = 0
		return false
	if tick < actor.spray_until:
		return true
	if tick < maxi(actor.spray_after, actor.aim_after) or tick < actor.spray_check or actor.raise_ticks or tick < actor.equip_until or actor.throw_at:
		return false
	var style := posmod(id, 4)
	actor.spray_check = tick + randi_range(10, 19)
	var surprised: bool = style == 3 and distance < 7.0 and (actor.under_fire_until > tick or distance < 4.0)
	var close: bool = distance < (14.0 if weapon in Equipment.SMGS else 9.5) and (style != 2 or distance < 6.0)
	var covering: bool = weapon in [Equipment.MG, Equipment.MG3] and distance < 22.0 and actor.under_fire_until > tick
	var multiple: bool = distance < 20.0 and bot_spray_target(id, actor, 21.0)[0] != 0
	var push: bool = tick < actor.rush_until + 22 and actor.rush_until > 0 and distance < 16.0
	var sustained: bool = distance < 19.0 and randf() < 0.16 + actor.aggression * 0.42
	if not (surprised or close or covering or multiple or push or sustained):
		return false
	actor.spray_panic = surprised
	actor.spray_until = tick + (36 if surprised else (78 if covering else (66 if multiple else randi_range(44, 58))))
	actor.spray_after = actor.spray_until + 19 + posmod(id, 17)
	actor.spray_switch = tick + 17
	return true

func bot_spray_target(id: int, actor: Dictionary, reach: float) -> Array:
	var eye := Arena.sight_position(actor, actor.yaw)
	var forward := Arena.direction(actor.yaw, 0.0)
	var best := reach * reach
	var result := [0, Vector3.ZERO]
	for other: int in actors:
		var enemy: Dictionary = actors[other]
		if other == id or other == actor.target or enemy.hp <= 0 or (mode != Rules.DEATHMATCH and enemy.team == actor.team):
			continue
		var offset := bot_target_point(enemy) - eye
		var distance := offset.length_squared()
		if distance >= best or forward.dot(offset.slide(Vector3.UP).normalized()) < 0.87:
			continue
		var point := bot_visible_sample(actor, eye, enemy, false)
		if point.is_finite():
			best = distance
			result = [other, point]
	return result

func bot_support(id: int, actor: Dictionary, collect_only: bool = false) -> Array:
	var task: Dictionary = actor.support
	var position: Vector3 = actor.p
	if not task.is_empty() and (tick >= task.until or (collect_only and task.kind != "collect")):
		actor.support = {}
		task = {}
	if task.is_empty():
		if tick < actor.support_check:
			return []
		actor.support_check = tick + 38 + posmod(id, 17)
		task = find_bot_support(id, actor, collect_only)
		if task.is_empty():
			return []
		task.until = tick + (420 if task.kind == "repair" else 260)
		actor.support = task
	match task.kind:
		"collect":
			for pack: Dictionary in packs:
				if pack.id != task.id or pack.stock <= 0 or tick >= pack.expires:
					continue
				var hand: int = task.hand
				var needs: bool = actor.hp < 89 if pack.weapon == Equipment.MED_PACK else bot_low_ammo(actor, hand, 0.62)
				if not needs:
					break
				var feet := position + Vector3.UP * 0.23
				if feet.distance_squared_to(pack.p) > 8.0 or not Arena.world_hit(pack.p, feet).is_equal_approx(feet):
					return bot_walk(actor, pack.p, BOT_PACK_GOAL, actor.hp > 30)
				var keys := Arena.SIDEARM if hand == actor.loadout[1] else 0
				if pack.weapon == Equipment.AMMO_PACK:
					keys |= Arena.RELOAD
				return [keys | Arena.CROUCH, actor.yaw, actor.pitch]
		"drop":
			if utility_charges(actor, task.weapon) > 0 and actor.throw_at == 0:
				var look := position.direction_to(task.p)
				var yaw: float = actor.yaw if look.length_squared() < 0.01 else atan2(-look.x, -look.z)
				var heading := rotate_toward(float(actor.yaw), yaw, 0.18)
				var keys := Arena.CROUCH
				if absf(angle_difference(heading, yaw)) < 0.06:
					keys |= Arena.AIM | Arena.GRENADE
				if task.slot == 3:
					keys |= Arena.LAUNCHER
				return [keys, heading, -0.85]
			if actor.throw_at > 0:
				return [Arena.CROUCH, actor.yaw, actor.pitch]
		"repair":
			var quad: Dictionary = vehicles.get(task.id, {})
			if bot_vehicle_serviceable(actor, quad, 1.0):
				var center := Vector3(quad.p) + Vehicle.orientation(quad) * Vehicle.BODY.get_center()
				var eye := Arena.sight_position(actor, actor.yaw)
				var offset := center - eye
				var heading := atan2(-offset.x, -offset.z)
				if (offset.length() > Equipment.REPAIR_RANGE - 0.45
						or not Arena.world_hit(eye, center).is_equal_approx(center)):
					var approach := Vector3(quad.p) + (position - Vector3(quad.p)).slide(Vector3.UP).normalized() * 1.5
					approach.y = Arena.floor_height(approach, center.y + 0.65)
					return bot_walk(actor, approach, BOT_REPAIR_GOAL, false)
				var yaw := rotate_toward(float(actor.yaw), heading, 0.10)
				var pitch := atan2(offset.y, offset.slide(Vector3.UP).length())
				var keys := Arena.LAUNCHER
				if absf(angle_difference(yaw, heading)) < 0.05:
					keys |= Arena.FIRE
				return [keys, yaw, pitch]
	actor.support = {}
	return []

func find_bot_support(id: int, actor: Dictionary, collect_only: bool) -> Dictionary:
	var position: Vector3 = actor.p
	var hand := bot_supply_weapon(actor)
	var best := INF
	var result := {}
	for pack: Dictionary in packs:
		if (pack.stock <= 0 or tick + 45 >= pack.expires or (pack.owner != id if mode == Rules.DEATHMATCH else pack.team != actor.team)):
			continue
		var med: bool = pack.weapon == Equipment.MED_PACK
		if not (actor.hp <= 62 if med else bot_low_ammo(actor, hand, 0.28)):
			continue
		var delta: Vector3 = pack.p - position
		var rank := delta.length_squared() * (0.6 if med and actor.hp <= 35 else 1.0)
		var callers := 0
		for ally: Dictionary in actors.values():
			if ally.hp>0 and ally.number!=actor.number and ally.support.get("kind","")=="collect" and ally.support.get("id",0)==pack.id:
				callers += 1
		if callers >= (2 if med else 3):
			continue
		rank += callers*32.0
		if delta.length_squared() <= 144.0 and absf(delta.y) < 2.2 and rank < best:
			best = rank
			result = {kind = "collect", id = pack.id, hand = hand}
	if not result.is_empty() or collect_only:
		return result
	for slot in [2, 3]:
		if (slot_mask & (1 << slot)) == 0:
			continue
		var weapon: int = actor.loadout[slot]
		if weapon not in Equipment.PACKS or utility_charges(actor, weapon) == 0 or bot_pack_near(id, actor, weapon):
			continue
		for other: int in actors:
			var ally: Dictionary = actors[other]
			if ally.hp <= 0 or ally.waiting or ally.mount != 0 or (other != id and (mode == Rules.DEATHMATCH or ally.team != actor.team)):
				continue
			var at: Vector3 = ally.p
			var distance := position.distance_squared_to(at)
			if distance > 18.0 or absf(position.y - at.y) > 0.85:
				continue
			var delta := Vector3.UP * 0.36
			if other != id and not Arena.world_hit(position + delta, at + delta).is_equal_approx(at + delta):
				continue
			var needy: bool = ally.hp <= 69 if weapon == Equipment.MED_PACK else bot_low_ammo(ally, bot_supply_weapon(ally), 0.35)
			if needy:
				return {kind = "drop", slot = slot, weapon = weapon, p = at}
	if (slot_mask & 8) and actor.loadout[3] == Equipment.DRILL:
		best = 100.0
		for quad: Dictionary in vehicles.values():
			var distance := position.distance_squared_to(quad.p)
			if distance < best and absf(position.y - quad.p.y) < 2.0 and bot_vehicle_serviceable(actor, quad, 0.68):
				best = distance
				result = {kind = "repair", id = quad.id}
	return result

func bot_supply_weapon(actor: Dictionary) -> int:
	if (slot_mask & 1) and ((slot_mask & 2) == 0 or bot_low_ammo(actor, actor.loadout[0], 0.35)):
		return actor.loadout[0]
	return actor.loadout[1] if (slot_mask & 2) else actor.loadout[0]

func bot_low_ammo(actor: Dictionary, weapon: int, fraction: float) -> bool:
	if (slot_mask & (1 << Equipment.slot_for(weapon))) == 0:
		return false
	var rounds: int = actor.magazines[weapon] + actor.reserve[weapon]
	return rounds <= (Equipment.CAPACITY[weapon] + Equipment.RESERVE[weapon]) * fraction

func bot_pack_near(id: int, actor: Dictionary, weapon: int) -> bool:
	for other: int in actors:
		var ally: Dictionary = actors[other]
		if (ally.throw_at > 0 and ally.throw_weapon == weapon and (id == other or (mode != Rules.DEATHMATCH and ally.team == actor.team))
				and Vector3(ally.p).distance_squared_to(actor.p) < 36.0):
			return true
	for supplies: Array in [packs, grenades]:
		for pack: Dictionary in supplies:
			var friendly: bool = pack.owner == id if mode == Rules.DEATHMATCH else pack.team == actor.team
			if (friendly and pack.weapon == weapon and pack.get("stock", 1) > 0
					and Vector3(pack.p).distance_squared_to(actor.p) < 36.0):
				return true
	return false

func bot_vehicle_serviceable(actor: Dictionary, quad: Dictionary, health_limit: float) -> bool:
	if quad.is_empty() or quad.hp <= 0 or quad.hp >= Vehicle.MAX_HEALTH * health_limit or absf(quad.speed) > 1.0:
		return false
	for rider_id: int in [quad.driver, quad.passenger]:
		var rider: Dictionary = actors.get(rider_id, {})
		if not rider.is_empty() and (mode == Rules.DEATHMATCH or rider.team != actor.team):
			return false
	return true

func bot_utility(id: int, actor: Dictionary, from: Vector3, objective: Vector3, visible: bool) -> Array:
	if (actor.grenades_left == 0 or actor.throw_at > 0 or actor.mount != 0 or tick < actor.bot_grenade_after
			or not bot_enemy_alive(actor, actor.bot_seen_id, actor.bot_seen_life)):
		return []
	var last: Vector3 = actor.bot_seen
	var position: Vector3 = actor.p
	var toward := (last - position).slide(Vector3.UP)
	var distance := toward.length()
	var weapon: int = actor.loadout[2]
	match weapon:
		Equipment.FRAG:
			if not visible:
				return bot_throw_at(id, actor, from, last, weapon)
		Equipment.SMOKE:
			var retreat: bool = actor.hp <= 48
			if distance < 10.0 or distance > 43.0 or (not visible and not retreat):
				return []
			var goal_delta := (objective - position).slide(Vector3.UP)
			if not retreat and (goal_delta.length() < 7.0 or toward.normalized().dot(goal_delta.normalized()) < 0.25):
				return []
			var screen := position + toward.normalized() * clampf(distance * 0.50, 5.0, 14.0)
			screen.y = Arena.floor_height(screen, from.y + 0.4, 0.0)
			if smoke_blocks(from, last + Vector3.UP):
				return []
			var command := bot_throw_at(id, actor, from, screen, weapon)
			if not command.is_empty() and (command[0] & Arena.GRENADE) != 0:
				actor.smoke_goal = smoke_retreat(position, -toward.normalized()) if retreat else objective
			return command
		Equipment.MOLOTOV:
			var on_objective := last.distance_to(objective) <= 7.5
			var enemy: Dictionary = actors[actor.bot_seen_id]
			if distance < 5.5 or distance > 24.0:
				return []
			if on_objective or (visible and (enemy.planar.length() < 1.8 or enemy.down > 0)):
				return bot_throw_at(id, actor, from, last, weapon)
		Equipment.FLASH:
			if visible and distance >= 9.0 and distance <= 25.0:
				var point := position + toward.normalized() * (distance - 2.0)
				point.y = Arena.floor_height(point, last.y + 0.3, 0.0)
				return bot_throw_at(id, actor, from, point, weapon)
	return []

func smoke_retreat(position: Vector3, away: Vector3) -> Vector3:
	var best := 0.0
	var result := position
	var edge := Arena.bounds() - 1.0
	for angle: float in [0.0, -0.65, 0.65, -1.20, 1.20]:
		var point := position + away.rotated(Vector3.UP, angle) * 8.0
		point.x = clampf(point.x, -edge, edge)
		point.z = clampf(point.z, -edge, edge)
		point.y = Arena.floor_height(point, position.y + 1.15, 0.0)
		if Arena.body_blocked(point, Arena.body_height(0)):
			continue
		var delta := (point - position).slide(Vector3.UP)
		var score := delta.length() + delta.dot(away) * 0.70
		if score > best:
			best = score
			result = point
	return result

func bot_throw_at(id: int, actor: Dictionary, from: Vector3, target: Vector3, weapon: int) -> Array:
	var delta := target - from
	var distance := Vector2(delta.x, delta.z).length()
	if distance < 4.5 or distance > 39.0:
		return []
	var safety := 5.2 if weapon == Equipment.FRAG or weapon == Equipment.FLASH else 2.85
	if weapon != Equipment.SMOKE and allies_near(id, actor.team, target, safety):
		return []
	var goal := atan2(-delta.x, -delta.z)
	var yaw := rotate_toward(float(actor.yaw), goal, 0.13)
	if absf(angle_difference(yaw, goal)) > 0.12:
		return [0, yaw, 0.43]
	if tick % 8 != posmod(id, 8):
		return []
	var interval := Arena.TICK * 3.0
	var fuses := int(Grenade.fuse_ticks(weapon) / 3.0)
	var margin := 4.7 if weapon in [Equipment.FRAG, Equipment.FLASH] else (2.65 if weapon == Equipment.SMOKE else 2.1)
	var best := margin
	var result: Array = []
	var modes := [true, false] if distance < 15.0 else [false]
	for short: bool in modes:
		for pitch: float in [-1.12, -0.89, -0.67, -0.46, -0.25, -0.05, 0.13, 0.31, 0.56, 0.74]:
			var sample := {p = Grenade.launch(from, yaw, pitch), velocity = Grenade.velocity(yaw, pitch, actor.planar, weapon, short, false, actor.v)}
			for step in range(fuses):
				if Grenade.step(sample, interval, weapon == Equipment.MOLOTOV):
					break
			var impact: Vector3 = sample.p
			var error := impact.distance_to(target)
			if error < best and (weapon == Equipment.SMOKE or not allies_near(id, actor.team, impact, safety)):
				best = error
				result = [Arena.GRENADE | (Arena.AIM if short else 0), yaw, pitch]
	return result

func allies_near(source: int, team: int, at: Vector3, distance: float) -> bool:
	for id: int in actors:
		var ally: Dictionary = actors[id]
		if (ally.hp > 0 and (id == source or (mode != Rules.DEATHMATCH and ally.team == team))
				and Vector3(ally.p).distance_squared_to(at) < distance * distance):
			return true
	return false

func bot_drive(id: int, actor: Dictionary, goal: Vector3) -> Array:
	var quad: Dictionary = vehicles[actor.mount]
	var p: Vector3 = quad.p
	var distance := (p - goal).slide(Vector3.UP).length()
	var parking_distance := 11.5 if posmod(id, 4) == 0 else 15.0
	if distance < parking_distance:
		return bot_park(id, actor, quad)
	if actor.vehicle_goal != goal or not actor.has("road"):
		actor.vehicle_goal = goal
		actor.road = Navigation.driving_path(p, goal)
		actor.drive_mark = p
		actor.drive_check = tick + 90
		actor.drive_reverse = 0
		actor.drive_attempts = 0
		actor.drive_escape_steer = 4
	var path: PackedVector3Array = actor.road
	while path.size() > 1 and p.distance_squared_to(path[0]) < 5.5:
		path.remove_at(0)
	if path.size() > 1 and p.distance_squared_to(path[1]) < 66.0 and Vehicle.route_clear(p, path[1]):
		path.remove_at(0)
	actor.road = path
	if path.is_empty() or (path.size() == 1 and p.distance_squared_to(path[0]) < 4.0):
		return bot_park(id, actor, quad)
	if tick >= actor.drive_check:
		var gained: float = (p - Vector3(actor.drive_mark)).slide(Vector3.UP).length()
		actor.drive_mark = p
		actor.drive_check = tick + 90
		if gained < 1.15:
			actor.drive_attempts += 1
			if actor.drive_attempts >= 3:
				return bot_park(id, actor, quad)
			var reverse := Arena.direction(quad.yaw + PI, 0.0) * 2.4
			var left := Vehicle.sweep(p, reverse.rotated(Vector3.UP, 0.42), quad.yaw)
			var right := Vehicle.sweep(p, reverse.rotated(Vector3.UP, -0.42), quad.yaw)
			actor.drive_escape_steer = 4 if float(right[0]) >= float(left[0]) else 8
			actor.drive_reverse = tick + 51
		elif tick >= actor.drive_reverse:
			actor.drive_attempts = 0
	if tick < actor.drive_reverse:
		return [2 | int(actor.drive_escape_steer), quad.yaw, 0.0]
	if tick == actor.drive_reverse:
		var updated := Navigation.driving_path(p, goal)
		if not updated.is_empty():
			actor.road = updated

	var offset := path[0] - p
	var desired := atan2(-offset.x, -offset.z)
	var speed := absf(quad.speed)
	var lookahead := clampf(1.7 + speed * 0.39, 2.0, 7.4)
	var heading := float(quad.yaw)
	var clearance := 0.0
	var best := -INF
	for steer in [0.0, -0.38, 0.38, -0.75, 0.75]:
		var next := wrapf(float(quad.yaw) + steer, -PI, PI)
		var clip := Vehicle.sweep(p, Arena.direction(next, 0.0) * lookahead, quad.yaw)
		var open: float = clip[0] * lookahead
		var ahead := p + Arena.direction(next, 0.0) * minf(open, 3.1)
		if not Vehicle.route_clear(p, ahead):
			open = minf(open, 1.1)
		var score: float = minf(open, 3.4) * 1.7 - absf(angle_difference(next, desired)) * 1.85 - absf(steer) * 0.35
		if score > best:
			best = score
			heading = next
			clearance = open
	var turn := angle_difference(float(quad.yaw), heading)
	var heading_error := absf(angle_difference(float(quad.yaw), desired))
	var upright := Vehicle.orientation(quad).y.y
	var target_speed := minf(11.2 - heading_error * 3.5, 1.7 + clearance * 1.8)
	target_speed = minf(target_speed, lerpf(3.2, 11.2, smoothstep(0.65, 0.97, upright)))
	var keys := 4 if turn > 0.07 else (8 if turn < -0.07 else 0)
	if keys == 0 and heading_error > 0.18:
		keys = 4 if angle_difference(float(quad.yaw), desired) > 0.0 else 8
	if speed > target_speed + 0.65:
		keys |= Arena.JUMP
	elif speed < target_speed - 0.45:
		keys |= 1
	if clearance < 0.55 and speed < 1.1:
		keys = 2 | (4 if turn < 0 else 8)
	return [keys, heading, 0.0]

func bot_park(id: int, actor: Dictionary, quad: Dictionary) -> Array:
	if Vector2(quad.velocity).length() > 2.7:
		return [Arena.JUMP, actor.yaw, 0.0]
	actor.last_interact = tick
	actor.drive_avoid_until = tick + 370
	actor.return_quad = quad.id
	actor.rally_after = tick + 145
	dismount(id, actor, true)
	return [1, actor.yaw, 0.0]

func snapshot() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u32(tick)
	out.put_u8(winner + 1)
	out.put_u16(round_number & 65535)
	out.put_u16(ceili(float((restart_at - tick) if winner >= 0 else (round_ticks - tick + round_started)) / 60.0))
	out.put_u16(score[0])
	out.put_u16(score[1])
	for index in range(owners.size()):
		out.put_u8(owners[index] + 1)
		out.put_16(roundi(progress[index] * 1000))
	out.put_u8(actors.size())
	for id: int in actors:
		var actor: Dictionary = actors[id]
		out.put_32(id)
		for axis: float in [actor.p.x, actor.p.y, actor.p.z, actor.v]:
			out.put_16(roundi(axis * 100))
		out.put_16(roundi(wrapf(actor.yaw, -PI, PI) * 10000))
		out.put_16(roundi(actor.pitch * 10000))
		out.put_u8(actor.stance | (actor.team << 2) | (actor.weapon << 3))
		out.put_u8(actor.hp)
		out.put_u16(actor.life)
		var throwable: bool = actor.weapon in Equipment.THROWN
		out.put_u8(utility_charges(actor, actor.weapon) if throwable else actor.magazines[actor.weapon])
		out.put_u8(0 if throwable else actor.reserve[actor.weapon])
		out.put_u8(int(actor.reload != 0) | (int(actor.grenades_left > 0) << 1) | (int(actor.sprint) << 2)
			| (int(actor.waiting) << 3) | (int(actor.air_tuck) << 4) | (int(actor.burn_left > 0) << 5)
			| (int(actor.vss_auto) << 6) | (int(actor.glock_burst) << 7))
		out.put_u8(clampi(int(actor.reload) - tick, 0, 255))
		out.put_u8(clampi(int(actor.equip_until) - tick, 0, 255))
		out.put_u8(actor.down)
		out.put_u8(actor.recover)
		out.put_u8(actor.quiet_ticks)
		out.put_u8(actor.raise_ticks)
		out.put_16(roundi(wrapf(actor.fall_yaw, -PI, PI) * 10000.0))
		out.put_16(roundi(actor.drift.x * 100))
		out.put_16(roundi(actor.drift.y * 100))
		out.put_16(roundi(actor.planar.x * 100))
		out.put_16(roundi(actor.planar.y * 100))
		out.put_8(roundi(actor.lean * 100))
		out.put_8(actor.mount)
		out.put_u8(actor.seat | (actor.ladder << 1))
		out.put_16(roundi(actor.kick.x * 10000))
		out.put_16(roundi(actor.kick.y * 10000))
		out.put_u16(actor.shots_fired & 65535)
		out.put_u16(actor.number & 65535)
		out.put_16(clampi(actor.kills, -32768, 32767))
		out.put_u16(actor.deaths & 65535)
		out.put_u16(actor.assists & 65535)
	out.put_u8(vehicles.size())
	for quad: Dictionary in vehicles.values():
		out.put_u8(quad.id)
		for value: float in [quad.p.x, quad.p.y, quad.p.z, quad.speed, quad.air]:
			out.put_16(roundi(value * 100))
		for angle: float in [quad.yaw, quad.pitch, quad.roll]:
			out.put_16(roundi(angle * 10000))
		out.put_u16(quad.hp)
		out.put_32(quad.driver)
		out.put_32(quad.passenger)
	out.put_u8(grenades.size())
	for grenade: Dictionary in grenades:
		out.put_u16(grenade.id & 65535)
		out.put_u8(grenade.weapon)
		for value: float in [grenade.p.x, grenade.p.y, grenade.p.z]:
			out.put_16(roundi(value * 100))
	out.put_u8(zones.size())
	for zone: Dictionary in zones:
		out.put_u16(zone.id & 65535)
		out.put_u8(zone.weapon)
		out.put_u16(zone.expires - tick)
		var origin: Vector3 = zone.get("impact",zone.p)
		for value: float in [origin.x,origin.y,origin.z]:
			out.put_16(roundi(value * 100))
	var relevant := shots.slice(maxi(0, shots.size() - 40))
	out.put_u8(relevant.size())
	for shot: Array in relevant:
		out.put_u32(shot[0])
		out.put_u8(tick - int(shot[1]))
		out.put_32(shot[2])
		out.put_32(shot[6])
		out.put_u8(shot[5])
		for p: Vector3 in [shot[3], shot[4]]:
			for value: float in [p.x, p.y, p.z]:
				out.put_16(roundi(value * 100))
	# Optional trailing state supports replay of a quad from each authoritative snapshot.
	for quad: Dictionary in vehicles.values():
		for value: float in [quad.velocity.x, quad.velocity.y, quad.turn_rate, quad.pitch_rate, quad.roll_rate, quad.steer]:
			out.put_16(roundi(value * 1000))
	for actor: Dictionary in actors.values():
		out.put_u8(roundi(actor.pressure * 255.0))
		out.put_u8(actor.pattern_step % 256)
	for actor: Dictionary in actors.values():
		out.put_u8(clampi(int(actor.cycle_until) - tick, 0, 255))
	for actor: Dictionary in actors.values():
		out.put_u8(int(actor.grenades_left) | (int(actor.supplies_left[0]) << 2) | (int(actor.supplies_left[1]) << 3)
			| (int(actor.dual_left) << 4))
		out.put_u8(actor.repair_vehicle)
	out.put_u8(packs.size())
	for pack: Dictionary in packs:
		out.put_u16(pack.id & 65535)
		out.put_u8(pack.weapon | (pack.team << 5))
		out.put_u8(pack.stock)
		for value: float in [pack.p.x, pack.p.y, pack.p.z]:
			out.put_16(roundi(value * 100))
	out.put_u8(mode)
	out.put_u16(team_deaths[0])
	out.put_u16(team_deaths[1])
	out.put_u8(podium.size())
	for result: Array in podium:
		out.put_32(result[0])
		out.put_u16(result[1])
		out.put_16(result[2])
		out.put_u16(result[3])
	if mode == Rules.DEATHMATCH:
		for pack: Dictionary in packs:
			out.put_32(pack.owner)
	for actor: Dictionary in actors.values():
		for component: float in [actor.fall_spin.x, actor.fall_spin.y, actor.fall_spin.z]:
			out.put_8(roundi(component * 27.0))
		out.put_u8(roundi(actor.fall_force * 255.0))
	# Keep the original fall data intact so older clients can ignore this extension.
	for actor: Dictionary in actors.values():
		out.put_u8(actor.impact_segment)
		for value: Vector3 in [actor.impact_offset, actor.impact_dir]:
			for component: float in [value.x, value.y, value.z]:
				out.put_8(roundi(clampf(component, -1.0, 1.0) * 120.0))
	for actor: Dictionary in actors.values():
		out.put_u8(actor.body_hit)
	var wave_ids := PackedInt32Array()
	for id: int in actors:
		if tick - int(actors[id].blast_tick) <= 16:
			wave_ids.append(id)
	out.put_u8(wave_ids.size())
	for id: int in wave_ids:
		var actor: Dictionary = actors[id]
		out.put_32(id)
		for point: Vector3 in [actor.blast_origin, actor.blast_feet, actor.blast_motion]:
			for component: float in [point.x, point.y, point.z]:
				out.put_16(roundi(component * 100.0))
		out.put_u8(roundi(clampf(actor.blast_power, 0.0, 1.0) * 255.0))
	if map_id == Arena.DISTRICT:
		out.put_data(broken)
	if body_world:
		body_world.write_poses(out,actors)
	return out.data_array
