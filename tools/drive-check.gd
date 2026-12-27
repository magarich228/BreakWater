extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Client = preload("res://src/client/game_client.gd")
const V = Room.Vehicle
func _initialize():
	run.call_deferred()

func run():
	var room := Room.new(2)
	for id in [1,2]:
		room.join(id)
		room.deploy(id,room.actors[id].life,[0,1,3,19])
	var q := V.make(1,Vector3(19,0.53,9),0)
	for i in 60:
		V.step(q,1)
	print("speed ",q.speed," p ",q.p)
	assert(q.speed>7 and absf(q.roll)<0.02)
	q.driver = 1
	room.actors[1].mount = 1
	room.actors[1].seat = 0
	room.actors[2].p = q.p + Vector3(0,-0.53,-1.2)
	room.vehicles[1] = q
	room.update_vehicles()
	var target: Dictionary = room.actors[2]
	print("ram ",target.hp," down ",target.down)
	assert(target.hp<100 and target.down>0 and room.actors[1].hp==100)
	var hp: int = target.hp
	room.update_vehicles()
	assert(target.hp==hp)
	var client := Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	var view = client.view
	for weapon in [Room.Equipment.USP,Room.Equipment.M4,Room.Equipment.UMP,Room.Equipment.DEAGLE]:
		var stream: AudioStreamWAV = view.gun_sounds[weapon]
		assert(stream.get_length() > 0.1)
		var data := stream.data
		var peak := 0
		for i in range(0,data.size(),2):
			peak = maxi(peak,absi(data.decode_s16(i)))
		print(Room.Equipment.NAMES[weapon]," duration ",stream.get_length()," peak ",peak)
		assert(peak>1000 and peak<32767)
	client._on_room_reply("DRIVE",1,"",15,0)
	for steer in [-1,0,1]:
		q.steer = steer
		view.render_vehicles({},room.vehicles,{},1,0.016)
		var model: Node3D = view.render_soldier(1,room.actors[1],q.p,q.yaw,0.016)
		var quad: Node3D = view.quad_models[1]
		var hip := quad.to_local(model.get_node("Rig/LegLeft").global_position)
		print("hip ",hip)
		assert(absf(hip.z+0.08)<0.07 and absf(hip.y-0.48)<0.05)
		for s in [-1,1]:
			var arm: Node3D = model.get_node("Rig/ArmLeft/Forearm" if s<0 else "Rig/ArmRight/Forearm")
			var err := arm.to_global(arm.get_meta("wrist")).distance_to(quad.get_node("Handlebar").to_global(Vector3.RIGHT*s*0.35))
			print("wrist error ",err)
			assert(err<0.05)
	for i in 90:
		V.step(q,Room.Arena.JUMP)
	assert(absf(q.speed)<0.1)
	check_obstacles()
	check_forest()
	print("PASS throttle, brake, riders, collision, trees, driveway access and rollover")
	quit()

func check_obstacles() -> void:
	var arena = Room.Arena
	var grid: Dictionary = arena.Maps.grids[0]
	var original := grid.duplicate(true)
	for height in [0.18, 0.30, 0.75]:
		var crate := AABB(Vector3(18, 0, 3.8), Vector3(2.0, height, 1.3))
		arena.Forest.index_box(grid, crate)
		var quad := V.make(1, Vector3(19, V.HEIGHT, 8), 0)
		var climbed := false
		for i in 155:
			V.step(quad, 1)
			climbed = climbed or quad.p.y > V.HEIGHT + height * 0.5
			if i > 50 and quad.p.z < 1:
				break
		if height < 0.5:
			assert(climbed and quad.p.z < 1.0, "A low crate stopped the quad")
		else:
			assert(quad.p.z > crate.end.z + V.AXLE and absf(quad.speed) < 0.20, "Quad entered the high crate")
		print("Crate lip ",height," chassis position ",quad.p)
		grid.assign(original.duplicate(true))
	var corner := V.make(1, Vector3(19, V.HEIGHT, 8), 0)
	for i in 86:
		V.step(corner, 1 if i < 45 else 5)
		assert(V.orientation(corner).y.y > 0.91, "Excessive banking on level ground")

func check_forest() -> void:
	var arena = Room.Arena
	var room := Room.new(10, 3, 15, 1)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0,1,3,19])
	var rider: Dictionary = room.actors[1]
	var quad: Dictionary = room.vehicles[1]
	for index: int in room.vehicles:
		var parked: Dictionary = room.vehicles[index]
		var start: Vector3 = parked.p
		var forward := arena.direction(parked.yaw, 0.0)
		assert(V.route_clear(start, start + forward * 5.5), "Blocked vehicle spawn %d" % index)
		for wheel: Vector3 in V.WHEELS:
			var spring := V.suspension(start, V.orientation(parked), wheel)
			assert(absf(spring.w) < 0.14, "Vehicle spawns on a slope")
		var sample := parked.duplicate()
		for i in 100:
			V.step(sample, 1)
		assert(sample.p.is_finite() and sample.p.distance_to(start) > 4.0, "No straight exit from spawn")
	var position: Vector3 = quad.p
	var axis := V.orientation(quad)
	for local: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		room.tick += 20
		rider.p = position + axis * local * 2.0
		rider.p.y = arena.ground(rider.p.x, rider.p.z)
		var eye := arena.sight_position(rider, 0.0)
		var aim := position + Vector3.UP * 0.20 - eye
		var look := Vector2(atan2(-aim.x, -aim.z), asin(aim.normalized().y))
		room.interact(1, look)
		assert(rider.mount == quad.id and rider.seat == 0, "Boarding failed from one side")
		room.dismount(1, rider, false)
		var previous: Vector3 = position + axis * local * 1.65
		previous.y = arena.ground(previous.x, previous.z)
		for i in 24:
			var step := previous.move_toward(Vector3(position.x, previous.y, position.z), 0.13)
			rider.p = step
			V.block_walk(rider, previous, {1:quad})
			previous = rider.p
		assert(previous.distance_to(Vector3(position.x, previous.y, position.z)) > 0.80, "Walker passed through the quad")
		assert(not V.blocks_walker(quad, previous, arena.STANDING_HEIGHT))

	quad.p = position + Vector3.UP * 4.0
	quad.roll = PI
	room.mount_actor(1, rider, quad.id, 0)
	room.update_vehicles()
	assert(rider.mount == quad.id and rider.hp == 100, "Rider fell before touching the ground")
	quad.p = position
	quad.roll = PI
	assert(V.rider_hits_ground(quad, false))
	room.update_vehicles()
	assert(rider.mount == 0 and rider.down > 0 and rider.hp < 100)
	assert(not V.blocks_walker(quad, rider.p, arena.STANDING_HEIGHT), "Ejection left the rider inside the quad")
	quad.p = position
	quad.roll = PI
	rider.p = position + Vector3.LEFT * 2.3
	room.right_quad(quad)
	assert(V.orientation(quad).y.y > 0.98)
	rider.down = 0
	rider.hp = 100
	room.mount_actor(1, rider, quad.id, 0)
	room.damage(1, 0, 7, Vector3.RIGHT, 0)
	assert(rider.mount == quad.id)
	room.damage(1, 0, 26, Vector3.RIGHT * 3.0, 40)
	assert(rider.mount == 0 and rider.down > 0)
	var map_crate := Vector3(-30.0, 0.0, 14.2)
	map_crate.y = V.ground_wheels(map_crate, PI)
	var crossing := V.make(1, map_crate, PI)
	for i in 155:
		V.step(crossing, 1)
		if crossing.p.z > 19.3:
			break
	assert(crossing.p.z > 19.3, "Failed to cross the low field crate on Forest")

	var actual_roll := false
	for start_index in [5,7]:
		var rolling: Dictionary = room.vehicles[start_index].duplicate()
		for i in 235:
			V.step(rolling, 1 if i < 88 else 9)
			if V.orientation(rolling).y.y < -0.07:
				actual_roll = true
				break
	assert(actual_roll, "A genuine off-road rollover must still be possible")
	check_bot_routes(room)

func check_bot_routes(room: Room) -> void:
	for trial in [[-1,1,Vector3(-43,3.2,4)],[-2,3,Vector3(19,5.6,-21)],[-3,7,Vector3(-47,2,-45)]]:
		var id: int = trial[0]
		var quad: Dictionary = room.vehicles[trial[1]]
		quad = V.make(quad.id, quad.spawn, quad.start_yaw)
		room.vehicles[quad.id] = quad
		var actor: Dictionary = room.actors[id]
		room.mount_actor(id, actor, quad.id, 0)
		var start: Vector3 = quad.p
		var lowest := 1.0
		for step in 850:
			room.tick += 1
			var command := room.bot_drive(id, actor, trial[2])
			if actor.mount == 0:
				break
			room.step_actor(id, actor, command)
			room.update_vehicles()
			lowest = minf(lowest, V.orientation(quad).y.y)
			if actor.mount == 0:
				break
		var distance := start.distance_to(quad.p)
		print("Bot drove ",distance," m, minimum up vector ",lowest," HP ",actor.hp)
		assert(distance > 12.0 and lowest > 0.55 and actor.hp == 100)
		if actor.mount:
			room.dismount(id, actor, true, true)
