extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Gear = Room.Equipment

func _initialize() -> void:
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
