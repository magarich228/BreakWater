extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Client = preload("res://src/client/game_client.gd")
const Knife = Room.Knife
const A = Room.Arena
const Gear = Room.Equipment

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var room := Room.new(2)
	for id in [1, 2]:
		room.join(id)
		room.deploy(id, room.actors[id].life, [0, Gear.GLOCK, Gear.SMOKE, Gear.MED_PACK])
	var blade: Dictionary = room.actors[1]
	var target: Dictionary = room.actors[2]
	var packet := StreamPeerBuffer.new()
	packet.put_u32(blade.ack + 1)
	packet.put_u16(0)
	packet.put_16(0)
	packet.put_16(0)
	packet.put_u32(Knife.INPUT_STAMP_BIT)
	room.enqueue(1, packet.data_array)
	room.step_actor(1, blade, room.input_for(1, blade))
	assert(blade.weapon == Gear.KNIFE)
	room.step_actor(1, blade, [A.SIDEARM | A.LAUNCHER, 0.0, 0.0])
	assert(blade.weapon == Gear.SMOKE)
	room.step_actor(1, blade, [A.LAUNCHER, 0.0, 0.0])
	assert(blade.weapon == Gear.MED_PACK)
	room.step_actor(1, blade, [A.KNIFE, 0.0, 0.0])
	assert(blade.weapon == Gear.KNIFE and blade.equip_until > room.tick)
	room.step_actor(1, blade, [A.KNIFE | A.FIRE, 0.0, 0.0])
	assert(not blade.has("knife_at"), "Can swing before equip")
	blade.equip_until = 0
	blade.cooldown = 0

	for trial in [[PI, false, 40], [PI, true, 65], [PI * 0.5, false, 40], [0.0, false, 90], [0.0, true, 100]]:
		setup_positions(blade, target, trial[0], 1.35)
		strike(room, blade, trial[1])
		assert(target.hp == 100 - trial[2], "Incorrect knife damage for %s, HP %d" % [trial, target.hp])
	setup_positions(blade, target, 0.0, 1.35)
	strike(room, blade, false)
	assert(target.hp == 10)
	strike(room, blade, false)
	assert(target.hp == 0)
	setup_positions(blade, target, PI, 1.35)
	strike(room, blade, false)
	strike(room, blade, false)
	assert(target.hp == 35, "Rapid follow-up should do 25 damage")
	strike(room, blade, true)
	assert(target.hp == 0)

	setup_positions(blade, target, PI, 1.75)
	strike(room, blade, true)
	assert(target.hp == 100)
	strike(room, blade, false)
	assert(target.hp == 60, "Slash should reach farther than stab")
	setup_positions(blade, target, PI, 2.45)
	strike(room, blade, false)
	assert(target.hp == 100)
	var wall := AABB(Vector3(18, 0, 7.90), Vector3(2.0, 2.3, 0.45))
	var index: Dictionary = A.Maps.grids[0]
	var before := index.duplicate(true)
	A.Forest.index_box(index, wall)
	setup_positions(blade, target, PI, 1.35)
	strike(room, blade, false)
	assert(target.hp == 100, "Knife hit through a wall")
	assert(room.shots.back()[5] == Knife.WALL_EVENT)
	index.assign(before)

	setup_positions(blade, target, PI, 1.35)
	room.step_actor(1, blade, [A.KNIFE | A.AIM, 0.0, 0.0])
	assert(blade.has("knife_at"))
	room.step_actor(1, blade, [0, 0.0, 0.0])
	assert(not blade.has("knife_at"))
	blade.p = Vector3(19, 0, 9)
	blade.weapon = 0
	A.move(blade, A.RUN | 1, 0.0)
	var rifle_speed: float = blade.planar.length()
	blade.weapon = Gear.KNIFE
	A.move(blade, A.RUN | 1, 0.0)
	assert(blade.planar.length() > rifle_speed * 1.15)

	var player := Client.new()
	root.add_child(player)
	player.set_process(false)
	player.set_physics_process(false)
	var knife: Node3D = player.view.weapons[Gear.KNIFE]
	var animation: AnimationPlayer = knife.get_node("AnimationPlayer")
	var swing: Node3D = knife.get_node("Swing")
	for clip in ["slash", "stab"]:
		assert(animation.has_animation(clip))
		player.view.Armory.sample(knife, clip, 0.2)
		assert(swing.position.length() > 0.08)
		player.view.Armory.sample(knife, clip, 1.0)
		assert(swing.position.is_zero_approx())
	check_first_person_slash(player)
	var blood = player.view.blood
	blood.knife_spray(Vector3(19,1,7.65), Vector3.FORWARD, true)
	assert(blood.drops.size() == 29)
	player.queue_free()
	print("PASS knife selection, melee timing, damage, obstruction, speed, animation and blood")
	quit()

func check_first_person_slash(player: Node) -> void:
	var view = player.view
	var knife: Node3D = view.weapons[Gear.KNIFE]
	var glove: Node3D = knife.get_node("SupportHand").get_child(1)
	var camera: Camera3D = view.camera
	var own: int = player.multiplayer.get_unique_id()
	var actor := {p = Vector3(19, 0, 9), planar = Vector2.ZERO, v = 0.0, mount = 0,
		weapon = Gear.KNIFE, equip_remaining = 0, sprint = false, reload = false,
		reload_remaining = 0, ammo = 0, repair_vehicle = 0, grenades_left = 2, supplies_left = [2, 2]}
	view.weapon_transition.reset(Gear.KNIFE)
	for fps in [30, 60, 144]:
		var delta := 1.0 / float(fps)
		for frame in int(float(fps) * 0.5):
			view.animate_first_person(actor, true, [], delta)
		var guard := camera.to_local(glove.global_position)
		for frame in ceili(0.5 * fps) + 1:
			view.knife_gestures[own] = [false, frame * delta, false]
			view.animate_first_person(actor, true, [], delta)
			var tip := camera.to_local(knife.to_global(Vector3(-0.011, -0.087, -0.282)))
			var grip := camera.to_local(knife.to_global(Vector3(0, -0.087, 0.06)))
			assert(tip.z < grip.z - 0.05, "Slash turns the blade back toward the camera")
			var guard_move := camera.to_local(glove.global_position) - guard
			assert(guard_move.x < 0.015 and guard_move.y < 0.015 and guard_move.length() < 0.14,
				"Slash pulls the free hand across the view")
		view.knife_gestures.erase(own)
	print("PASS first-person slash guard and blade path at 30, 60 and 144 FPS")

func setup_positions(blade: Dictionary, target: Dictionary, facing: float, distance: float) -> void:
	blade.p = Vector3(19, 0, 9)
	blade.weapon = Gear.KNIFE
	blade.cooldown = 0
	blade.equip_until = 0
	blade.erase("knife_last_slash")
	blade.erase("knife_ready_at")
	target.p = Vector3(19, 0, 9 - distance)
	target.yaw = facing
	target.down = 0
	target.stance = 0
	target.recover = 0
	target.hp = 100

func strike(room: Room, blade: Dictionary, heavy: bool) -> void:
	room.tick = maxi(room.tick + 1, blade.cooldown)
	room.step_actor(1, blade, [A.KNIFE | (A.AIM if heavy else A.FIRE), 0.0, 0.0])
	assert(blade.has("knife_at"))
	room.tick = blade.knife_at
	room.finish_knife(1, blade)
