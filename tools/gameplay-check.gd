extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Gear = Room.Equipment

func test_partial_visibility() -> void:
	var room := Room.new(2)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0, Gear.DUAL, Gear.FRAG, Gear.LAUNCHER])
	var player: Dictionary = room.actors[1]
	var observer: Dictionary = room.actors[room.find_bot(1 - player.team)]
	var saved: Dictionary = Arena.Maps.grids[0]
	for side: int in [-1, 1]:
		Arena.Maps.grids[0] = {}
		Arena.Forest.index_box(Arena.Maps.grids[0],
			AABB(Vector3(-3.0 if side > 0 else 0.0, 17.0, -0.06), Vector3(3.0, 4.0, 0.12)))
		player.p = Vector3(-0.31 * side, 18.0, 0.8)
		player.yaw = 0.0
		player.ladder = 0
		observer.yaw = PI
		var eye := Vector3(0.03 * side, 19.65, -1.0)
		player.lean = 0.0
		assert(not room.bot_visible_sample(observer, eye, player, false).is_finite())
		var lean_key := Arena.LEAN_RIGHT if side > 0 else Arena.LEAN_LEFT
		for step in 8:
			room.step_actor(1, player, [lean_key, 0.0, 0.0])
		assert(absf(player.lean) > 0.95 and signf(player.lean) == float(side))
		var peek := room.bot_visible_sample(observer, eye, player, false)
		assert(peek.is_finite())
		assert(not room.bot_can_see(eye, room.bot_target_point(player)))
		player.lean = 0.0
		player.p.x = -0.22 * side
		player.p.y = 18.0
		assert(room.bot_visible_sample(observer, eye, player, false).is_finite())
	Arena.Maps.grids[0] = {}
	Arena.Forest.index_box(Arena.Maps.grids[0], AABB(Vector3(-3, 18.65, -0.06), Vector3(6, 3, 0.12)))
	player.p = Vector3(0, 18, 1)
	var low_eye := Vector3(0, 18.42, -1)
	assert(not room.bot_can_see(low_eye, room.bot_target_point(player)))
	var legs := room.bot_visible_sample(observer, low_eye, player, false)
	assert(legs.is_finite() and legs.y < 18.65)

	Arena.Maps.grids[0] = {}
	Arena.Forest.index_box(Arena.Maps.grids[0], AABB(Vector3(-0.06, 17, 0.22), Vector3(0.12, 4, 3)))
	player.ladder = 1 # Check the body first, then allow the weapon probe.
	player.p = Vector3(-0.7, 18, 0.72)
	player.weapon = Gear.M4
	observer.yaw = PI * 0.5
	var side_eye := Vector3(1, 19.65, -0.08)
	assert(not room.bot_visible_sample(observer, side_eye, player, false).is_finite())
	player.ladder = 0
	assert(room.bot_visible_sample(observer, side_eye, player, false).is_finite())
	Arena.Maps.grids[0] = saved
	print("PASS Q/E, shoulders, legs and exposed weapon")

func test_rocket_ceiling() -> void:
	for pitch: float in [75.0, 80.0, 83.0]:
		var room := Room.new(2)
		room.join(1)
		room.deploy(1, room.actors[1].life, [0, Gear.DUAL, Gear.FRAG, Gear.LAUNCHER])
		var player: Dictionary = room.actors[1]
		var upstairs: Dictionary = room.actors[room.find_bot(1 - player.team)]
		player.p = Vector3(0, 0, 4)
		upstairs.p = player.p + Vector3.UP * 3.0
		player.weapon = Gear.LAUNCHER
		player.pitch = deg_to_rad(pitch)
		player.yaw = 0.0
		room.shoot(1, player, true)
		for step in 12:
			room.update_projectiles()
		assert(room.projectiles.is_empty() and player.hp < 100 and upstairs.hp == 100)
		assert(player.v <= 0.0)
	print("PASS RPG below solid deck, 75–83 degrees")

func test_crouch_navigation() -> void:
	var room := Room.new(2)
	room.join(1)
	var id := room.find_bot(1 - room.actors[1].team)
	var bot: Dictionary = room.actors[id]
	var saved: Dictionary = Arena.Maps.grids[0]
	Arena.Maps.grids[0] = {}
	var floor_y := Arena.ground(0.0, 0.0)
	var opening := AABB(Vector3(-2, floor_y + 1.38, -1.05), Vector3(4, 0.35, 2.10))
	Arena.Forest.index_box(Arena.Maps.grids[0], opening)
	var start := Vector3(0, floor_y, 3.0)
	var destination := Vector3(0, floor_y, -3.0)
	var graph := Room.Navigation.build()
	var route := graph.get_point_path(graph.get_closest_point(start), graph.get_closest_point(destination))
	var uses_low_passage := false
	for at: Vector3 in route:
		uses_low_passage = uses_low_passage or Arena.body_blocked(at, Arena.STANDING_HEIGHT)
	assert(uses_low_passage)
	bot.p = start
	bot.yaw = 0.0
	bot.path = route
	bot.nav_goal = 23
	bot.nav_point = destination
	bot.nav_check = 300
	var crouched := false
	for step in 230:
		room.tick += 1
		var command := room.bot_walk(bot, destination, 23, true)
		room.step_actor(id, bot, command)
		if bot.p.z < 0.8 and bot.p.z > -0.8:
			assert(bot.stance == 1 and not bot.sprint and not (command[0] & Arena.JUMP))
			crouched = true
		if bot.p.z < -2.4:
			break
	assert(crouched and bot.p.z < -2.4 and bot.stance == 0)
	Arena.Maps.grids[0] = saved
	print("PASS bot follows a route through crouch-only clearance")

func test_located_impact_and_blast() -> void:
	var room := Room.new(2)
	room.join(1)
	var id := room.find_bot(1 - room.actors[1].team)
	var target: Dictionary = room.actors[id]
	var base := Vector3(19, Arena.ground(19, 5), 5)
	target.p = base
	room.projectile_damage(id, 1, 0, 32, false, Vector3.FORWARD, base + Vector3.UP * 1.52)
	var high: Vector3 = target.fall_spin
	target = room.spawn(id, 1)
	target.p = base
	room.actors[id] = target
	room.projectile_damage(id, 1, 0, 32, false, Vector3.FORWARD, base + Vector3.UP * 0.41)
	assert(high.x * target.fall_spin.x < 0 and high.length() > 0.5)
	target = room.spawn(id, 1)
	target.p = base
	room.actors[id] = target
	room.explode({p = base, owner = 1, weapon = Gear.FRAG})
	assert(target.down > 0 and target.v > 5.0 and target.drift.length() > 3.0 and target.fall_force > 0.6)
	print("PASS high and low hits generate opposite torque; grenade underneath launches upward")

func test_rest_and_corpses() -> void:
	var room := Room.new(2)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0, Gear.DUAL, Gear.FRAG, Gear.LAUNCHER])
	var id := room.find_bot(1 - room.actors[1].team)
	var actor: Dictionary = room.actors[id]
	var saved: Dictionary = Arena.Maps.grids[0]
	Arena.Maps.grids[0] = {}
	Arena.Forest.index_box(Arena.Maps.grids[0], AABB(Vector3(-2, 5.7, -2), Vector3(4, 0.3, 4)))
	actor.p = Vector3(2.12, 6, 0)
	actor.v = 0.0
	actor.down = 1
	actor.stance = 2
	var rested_at := Vector3.ZERO
	var waited := 0
	for step in 230:
		Arena.move(actor, 0, 0.0)
		if actor.quiet_ticks == 1:
			rested_at = actor.p
		if actor.quiet_ticks > 0:
			assert(actor.p == rested_at and actor.p.y < 1.0 and actor.v == 0.0)
			waited += 1
		if actor.recover > 0:
			break
	assert(waited == Arena.DOWN_SETTLE_TICKS + Arena.DOWN_REST_TICKS)
	var stopped: Vector3 = actor.p
	assert(stopped.y < 1.0 and actor.recover == Arena.GET_UP_TICKS)
	room.damage(id, 1, 5, Vector3.ZERO, 0)
	assert(actor.recover == 0 and actor.down > 0 and actor.quiet_ticks == 0)
	for step in Arena.DOWN_SETTLE_TICKS + Arena.DOWN_REST_TICKS - 1:
		Arena.move(actor, 0, 0.0)
		assert(actor.recover == 0 and actor.p == stopped)
	Arena.move(actor, 0, 0.0)
	assert(actor.recover == Arena.GET_UP_TICKS)

	room.damage(id, 1, 100, Vector3.ZERO, 0)
	actor.p = Vector3(6, Arena.ground(6, 0), 0)
	actor.drift = Vector2.ZERO
	actor.v = 0.0
	var deaths: int = actor.deaths
	var kills: int = room.actors[1].kills
	var bullet_from := Vector3(actor.p) + Vector3(2, 0.24, 0)
	var bullet_to := bullet_from - Vector3.RIGHT * 4
	assert(room.actor_hit(1, bullet_from, bullet_to)[0] == 0)
	var corpse_hit := room.actor_hit(1, bullet_from, bullet_to, 0.0, true)
	assert(corpse_hit[0] == id)
	room.projectiles.append({id = 777, owner = 1, weapon = 0, age = 0.0, p = bullet_from,
		velocity = Vector3.LEFT * 240.0, expires = 70})
	room.update_projectiles()
	assert(actor.drift.x < -0.5 and actor.deaths == deaths and room.actors[1].kills == kills)
	var sequence: int = actor.body_hit
	room.tick += 4
	room.explode({p = actor.p, owner = 1, weapon = Gear.FRAG})
	assert(actor.v > 3.0 and actor.body_hit != sequence and actor.deaths == deaths)
	Arena.Maps.grids[0] = saved
	print("PASS edge fall, stationary timer, interruption, corpse projectile and explosion")

func test_bot_commitment_and_marker() -> void:
	var room := Room.new(2)
	room.join(1)
	var id := room.find_bot(1 - room.actors[1].team)
	var bot: Dictionary = room.actors[id]
	bot.p = Vector3(0, 0, 4)
	var cmd := room.bot_hold_stance(bot, [Arena.CROUCH, 0.0, 0.0])
	assert(cmd[0] & Arena.CROUCH)
	bot.stance = 1
	for tick in range(1, 30):
		room.tick = tick
		assert(room.bot_hold_stance(bot, [0, 0.0, 0.0])[0] & Arena.CROUCH)
	var target := Vector3(0, 5.1, -3.0)
	bot.pitch = 0.0
	var first := room.bot_shoot(id, bot, target)
	assert((first[0] & 15) == 0 and first[2] > 0.0)
	var saved: Dictionary = Arena.Maps.grids[0]
	Arena.Maps.grids[0] = {Vector2i(-200, -200): []}
	var player: Dictionary = room.actors[1]
	player.hp = 100
	player.waiting = false
	player.p = Vector3(0, 5.1, 0)
	bot.p = Vector3(0, Arena.ground(0, 4), 4)
	bot.yaw = 0.0
	bot.pitch = 0.0
	bot.loadout[0] = 0
	bot.target = 1
	room.remember_bot_target(bot, player, room.bot_target_point(player), true)
	var fired := false
	for step in 100:
		room.tick += 1
		var attack := room.bot_input(id, bot)
		assert((attack[0] & 15) == 0)
		bot.yaw = attack[1]
		bot.pitch = attack[2]
		fired = fired or bool(attack[0] & Arena.FIRE)
	assert(fired)
	Arena.Maps.grids[0] = saved
	var marker_map := preload("res://src/client/ui/tactical_map.gd").new()
	var border := Rect2(0, 0, 190, 190)
	for map_id in 3:
		Arena.select_map(map_id)
		var points := PackedVector2Array()
		var panned := PackedVector2Array()
		for flag: Vector3 in Arena.flags():
			points.append(Vector2(flag.x, flag.z) * 4.0)
			panned.append(points[-1] + Vector2(17, 83))
		var anchored: PackedVector2Array = marker_map.anchor_minimap_flags(points)
		var shifted: PackedVector2Array = marker_map.anchor_minimap_flags(panned)
		for index in points.size():
			assert((anchored[index] + Vector2(17, 83)).is_equal_approx(shifted[index]))
			var previous := Vector2(26.0 + index * 6.0, 35)
			var marker: Vector2 = marker_map.slide_minimap_marker(previous, Vector2(165.0, 168.0), border, Arena.TICK)
			assert(marker.distance_to(previous) < 3.0 and marker.distance_to(Vector2(165, 168)) < previous.distance_to(Vector2(165, 168)))
	marker_map.free()
	print("PASS bot holds crouch, aims uphill, and limits minimap marker movement")

func _initialize() -> void:
	test_rest_and_corpses()
	test_bot_commitment_and_marker()
	test_located_impact_and_blast()
	test_crouch_navigation()
	test_partial_visibility()
	test_rocket_ceiling()
	seed(27)
	var room := Room.new(2)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0, Gear.DUAL, Gear.FRAG, Gear.LAUNCHER])
	var player: Dictionary = room.actors[1]
	var jumps := 0
	for i in 145:
		var old: float = player.v
		room.step_actor(1, player, [Arena.JUMP, 0.0, 0.0])
		if player.v > 4 and old <= 0:
			jumps += 1
	assert(jumps == 1)
	player.weapon = Gear.DUAL
	for i in 100:
		room.tick += 1
		room.step_actor(1, player, [Arena.SIDEARM | Arena.FIRE, 0.0, 0.0])
	assert(player.shots_fired == 1 and player.dual_left)
	room.step_actor(1, player, [Arena.SIDEARM, 0.0, 0.0])
	room.step_actor(1, player, [Arena.SIDEARM | Arena.FIRE, 0.0, 0.0])
	assert(player.shots_fired == 2 and not player.dual_left)
	var duration := 0
	for i in 5:
		duration += Gear.fire_interval(Gear.DUAL, false, i)
	assert(duration == 36)
	for weapon: int in Gear.SLOTS[0] + Gear.SLOTS[1] + [Gear.MG, Gear.LAUNCHER]:
		var radius := Gear.spread(weapon, false, 0, 0.0, false, Vector2.ZERO)
		assert(radius < Gear.spread(weapon, false, 0, 4.25, false, Vector2.ZERO))
		assert(Gear.spread_offset(radius, 42).length() <= radius)
		assert(Gear.fire_interval(weapon, false, 0) > 0)
		assert(Gear.add_kick(Vector2.ZERO, weapon, 1, false, 0, 0.0).y > 0)
	assert(Gear.RECOIL[Gear.M4] < Gear.RECOIL[Gear.M4A4] and Gear.RECOIL[Gear.M4A4] < Gear.RECOIL[0])
	var slot := Arena.SIDEARM | Arena.LAUNCHER
	player.weapon = Gear.FRAG
	room.tick += 90
	for buttons: int in [Arena.FIRE, Arena.FIRE | Arena.AIM, Arena.AIM]:
		room.step_actor(1, player, [slot | buttons, 0.0, 0.0])
		assert(player.throw_at == 0)
	room.step_actor(1, player, [slot, 0.0, 0.0])
	assert(player.throw_medium and player.throw_at > room.tick)
	var partial := false
	var blocked := false
	var wall_eye := Vector3.ZERO
	var hidden := Vector3.ZERO
	for box: AABB in Arena.Layout.solids:
		if box.position.y > 0.1 or box.end.y < 0.4:
			continue
		var axis := Vector3.RIGHT if box.size.x < box.size.z else Vector3.BACK
		var half := box.size.dot(axis) * 0.5
		if half > 0.95:
			continue
		var base := box.get_center().slide(Vector3.UP)
		var center := base - axis * (half + 1.65) + Vector3.UP * 0.20
		player.p = base + axis * (half + 0.44)
		if Arena.body_blocked(player.p, 1.75) or Arena.body_blocked(center, 0.25):
			continue
		var exposure := room.blast_exposure(center, player)
		if box.end.y > 2.0 and exposure == 0:
			blocked = true
			wall_eye = center + Vector3.UP * 1.45
			hidden = player.p
		if box.end.y < 1.1 and exposure > 0 and exposure < 1.0:
			partial = true
	assert(partial and blocked)
	var bot: Dictionary = room.actors[room.find_bot(1 - player.team)]
	# A known target disappears behind a real map wall and moves elsewhere.
	var observer := bot.duplicate(true)
	observer.target = 1
	observer.p = wall_eye - Vector3.UP * 1.65
	var toward := hidden - wall_eye
	observer.yaw = atan2(-toward.x, -toward.z)
	var last := Vector3(observer.p) + toward.slide(Vector3.UP).normalized() * 0.8
	player.p = last
	room.remember_bot_target(observer, player, last + Vector3.UP, true)
	player.p = hidden
	room.tick += 120
	room.tick += posmod(-1 - room.tick, 6)
	assert(room.refresh_bot_target(-1, observer, wall_eye, false).is_empty())
	assert(observer.target == 0 and observer.bot_seen == last and observer.focus_until > room.tick)
	var search := room.bot_search(-1, observer, Gear.M4, 120)
	assert(not (search[0] & Arena.FIRE) and observer.bot_seen == last)
	player.p = last
	assert(room.refresh_bot_target(-1, observer, wall_eye, false) == player)
	assert(observer.target == 1)
	observer.aggression = 1.0
	observer.weapon = Gear.UMP
	observer.loadout[0] = Gear.UMP
	var rush := room.bot_fight(-1, observer, {p = observer.p + Vector3.FORWARD * 18, down = 0, reload = 0}, Vector3.FORWARD * 18)
	assert(observer.rush_until > room.tick and observer.nav_goal == 23 and not rush.is_empty())
	assert(room.bot_spray(-1, observer, Gear.UMP, 8.0))
	assert(room.bot_peek(-1, observer, player).is_empty())
	for pistol: int in Gear.SLOTS[1]:
		var kick := Gear.add_kick(Vector2.ZERO, pistol, 2, false, 0, 0.4)
		assert(absf(kick.x) > 0.001)
		assert(Gear.spread(pistol, false, 0, 0, false, kick) > Gear.ACCURACY[pistol] * 1.38)
	bot.p = Vector3(0, 18, 0)
	bot.yaw = 0.0
	bot.reflex = 1.0
	player.p = bot.p + Vector3.BACK * 3.0
	player.planar = Vector2(0, 3)
	room.listen_for_steps(-1, bot, bot.p + Vector3.UP)
	assert(bot.heard_after > room.tick and absf(bot.heard_heading) > 2.5)
	var heard_goal: Vector3 = bot.heard_location
	var heard_departure: int = bot.heard_travel_after
	room.tick += 44
	room.record_bot_sound(bot, bot.p + Vector3.UP, bot.p + Vector3.RIGHT * 3.0, 9.5, 0.51, true)
	assert(bot.heard_location == heard_goal and bot.heard_travel_after == heard_departure)
	bot.target = 1
	player.down = 50
	room.remember_bot_target(bot, player, player.p, true)
	assert(bot.saw_down and bot.focus_until > room.tick + 100)
	var own := 0
	var other := 0
	for i in 200:
		room.tick = i * 4 + 3
		bot.dodge = {}
		room.grenades.clear()
		room.grenades.append({id = i, expires = room.tick + 32, owner = -1 if i < 100 else 1,
			weapon = Gear.FLASH, p = bot.p + Vector3.FORWARD * 5})
		room.bot_flash_turn(-1, bot)
		if not bot.dodge.is_empty():
			if i < 100:
				own += 1
			else:
				other += 1
	assert(own > other and other > 0)
	Arena.select_map(1)
	for ladder: Array in Arena.Forest.ladders:
		bot.p = ladder[0] + Vector3.BACK * Arena.LADDER_HANG
		bot.yaw = 0.0
		bot.ladder_down = false
		room.step_actor(-1, bot, room.bot_approach_ladder(bot, bot.p, false))
		assert(bot.ladder > 0)
		for step in 480:
			if not bot.ladder:
				break
			room.step_actor(-1, bot, room.bot_input(-1, bot))
		assert(bot.ladder == 0 and absf(bot.p.y - ladder[1].y) < 0.04)
		bot.ladder_down = true
		room.step_actor(-1, bot, room.bot_approach_ladder(bot, bot.p, true))
		assert(bot.ladder > 0)
		for step in 480:
			if not bot.ladder:
				break
			room.step_actor(-1, bot, room.bot_input(-1, bot))
		assert(bot.ladder == 0 and absf(bot.p.y - ladder[0].y) < 0.4)
	print("PASS ladders ", Arena.Forest.ladders.size())
	print("PASS input, cadence, spread, grenade, cover, hearing, memory, flash choices ", own, "/", other)
	quit()
