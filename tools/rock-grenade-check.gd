extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Grenade = Room.Grenade
const Client = preload("res://src/client/game_client.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var room := Room.new(1, 3, 15, 1)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0, 1, 3, 2])
	room.enable_physics(root)
	var actor: Dictionary = room.actors[1]
	var tested := 0
	var fixture := Vector3.ZERO
	for box: AABB in Arena.obstacle_hulls():
		if not Arena.obstacle_hulls()[box].rock:
			continue
		var point := box.get_center()
		point.y = Arena.ground(point.x, point.z)
		var enclosing := Arena.trapping_rocks(point, 1.76)
		if enclosing.is_empty():
			continue
		actor.p = point
		Arena.move(actor, 0, 0.0)
		if not Arena.body_blocked(actor.p, 1.76):
			tested += 1
			fixture = point
		var top := Vector3(point.x, box.end.y + 0.5, point.z)
		var strike := Arena.clip_rock_descent(top, point, Arena.ACTOR_RADIUS)
		assert(strike.y > point.y + 0.1)
	assert(tested > 50)
	print("PASS recovery from inside ", tested, " forest rocks")
	actor.p = fixture
	room.damage(1, 1, 1, Vector3.ZERO, 48)
	room.body_world.step(room.actors, room.tick)
	var assembly: Node3D = room.body_world.ragdolls[1][0]
	var torso: RigidBody3D = assembly.get_child(0)
	for body in assembly.get_children():
		if body is RigidBody3D:
			body.freeze = true
	torso.global_position = fixture + Vector3.UP * 0.36
	for i in 145:
		await physics_frame
		room.advance()
		if actor.recover:
			break
	assert(actor.recover > 0 and not Arena.body_blocked(actor.p, Arena.CROUCH_HEIGHT))
	assert(actor.p.distance_to(fixture) < 4.1)
	print("PASS rescue of a ragdoll pinned inside a real forest rock")
	for height: float in [5.0, 9.0]:
		var match_room := Room.new(1)
		match_room.join(1)
		match_room.deploy(1, match_room.actors[1].life, [0, 1, 3, 2])
		var player: Dictionary = match_room.actors[1]
		player.p = Vector3(19, height, 5)
		for tick in 95:
			match_room.advance()
			if player.down:
				break
		assert(bool(player.down) == (height == 9.0))
	print("PASS 5 m drop without knockdown, 9 m drop with knockdown")
	# Fixture isolated from other walls. Its plane is at x=24.
	var saved: Dictionary = Arena.Maps.grids[0]
	Arena.Maps.grids[0] = {}
	Arena.Forest.index_box(Arena.Maps.grids[0], AABB(Vector3(24, 0, 3), Vector3(0.3, 5, 5)))
	var grenade := {p = Vector3(23.8, 2.0, 5), velocity = Vector3(26, 0, 0)}
	assert(not Grenade.step(grenade, Arena.TICK, false))
	assert(grenade.velocity.x < 0 and absf(grenade.velocity.x) < 8.5)
	var grazing := {p = Vector3(23.8, 2, 5), velocity = Vector3(10, 0, 19)}
	Grenade.step(grazing, Arena.TICK, false)
	assert(grazing.velocity.z > 5 and grazing.velocity.z < 7)
	var bottle := {p = Vector3(23.8, 2, 5), velocity = Vector3(26, 0, 0)}
	assert(Grenade.step(bottle, Arena.TICK, true))
	for i in 130:
		Grenade.step(grenade, Arena.TICK, false)
	assert(grenade.get("resting", false) and grenade.velocity == Vector3.ZERO)
	Arena.Maps.grids[0] = saved
	print("PASS wall, glancing throw, resting grenade and contact detonation")
	var client := Client.new()
	root.add_child(client)
	client.view.refresh_fps(1.0)
	assert(client.view.fps_label.text.ends_with(" FPS"))
	print("PASS visible FPS label")
	quit()
