extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const A = Room.Arena
const Index = preload("res://src/shared/maps/map_index.gd")

func _initialize():
	run.call_deferred()

func run() -> void:
	for map in [A.DISTRICT,A.TRENCH_MAP]:
		var room := Room.new(32,3,15,map)
		room.join(1)
		var orders := {}
		for id in room.actors:
			var bot: Dictionary = room.actors[id]
			if id>0 or bot.team!=0:
				continue
			var goal: Vector3 = A.flags()[1]
			if map==A.DISTRICT:
				goal = A.flags()[3]
			room.squad_flank(id,bot,1,goal)
			var lane: int = bot.squad_lane
			orders[lane] = orders.get(lane,0)+1
		print("Lane assignments ",map," ",orders)
		assert(orders.has(0) and orders.has(1) and orders.has(2))

	var room := Room.new(2,3,15,A.TRENCH_MAP)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,1,3,19])
	room.enable_physics(root)
	var a: Dictionary = room.actors[1]
	var smoke := Vector3(8,0,9)
	room.zones.assign([{weapon=Room.Equipment.SMOKE,p=smoke,expires=300}])
	a.yaw = 0.0
	a.pitch = 0.0
	var from := smoke+Vector3.UP*0.9+Vector3.BACK*0.7
	assert(room.smoke_blocks(from,smoke+Vector3.UP*0.9))
	assert(room.bot_sees_target(a,from,smoke+Vector3.UP*0.9,false))
	assert(not room.bot_sees_target(a,from,smoke+Vector3.UP*0.9+Vector3.FORWARD*2.0,false))
	var trench := preload("res://src/shared/scenes/maps/trenches.tscn").instantiate()
	var tank: Node3D = trench.get_node("BattlefieldDetails/TankWreck")
	var under_tank := tank.position
	under_tank.y = A.ground(under_tank.x,under_tank.z)
	assert(A.body_blocked(under_tank, A.CROUCH_HEIGHT))
	for offset in range(-10, 11):
		var feet := under_tank + Vector3.BACK * (offset * 0.25)
		feet.y = A.ground(feet.x, feet.z)
		assert(not A.body_blocked(feet, A.body_height(2)))
	for prop: Node3D in trench.get_node("BattlefieldDetails").get_children():
		if prop == tank:
			assert_grounded(tank.get_node("TankTrack140/Collision"))
			assert_grounded(tank.get_node("TankTrack149/Collision"))
		else:
			assert_grounded(prop.get_node("Collision"))
	for segment in ["Boards41", "Boards110"]:
		assert_grounded(trench.get_node("Structures/%s/Collision" % segment))
	trench.free()
	var rail := AABB()
	for entry in A.Trench.structures:
		var candidate: AABB = entry[0]
		if entry[1]=="boards" and candidate.size.y>0.67 and minf(candidate.size.x,candidate.size.z)<0.48:
			rail = candidate
			break
	assert(rail.size.y>0)
	a.p = rail.get_center()
	a.p.y = rail.end.y+0.12
	room.damage(1,0,5,Vector3.ZERO,30)
	await physics_frame
	room.body_world.step(room.actors,room.tick)
	var assembly: Node3D = room.body_world.ragdolls[1][0]
	var torso: RigidBody3D = assembly.get_child(0)
	var pinned: Vector3 = rail.get_center()
	pinned.y = rail.end.y+0.19
	torso.freeze = true
	var result := Vector3.INF
	for step in 230:
		torso.global_position = pinned+Vector3.UP*sin(step*0.64)*0.075
		var hit := 1 if step>75 else 0
		result = room.body_world.support_after_jitter(assembly,torso,hit)
		if step<180:
			assert(not result.is_finite())
		if result.is_finite():
			break
	print("Rail recovery ",pinned," -> ",result)
	assert(result.is_finite() and result.distance_to(pinned)<1.9)
	print("PASS squad distribution, close smoke visibility, grounded props, crawl under tank and pinned ragdoll recovery")
	quit()

func assert_grounded(collision: CollisionShape3D) -> void:
	var pose := Index.world_pose(collision)
	var size: Vector3 = collision.shape.size
	for x in [-0.5, 0.0, 0.5]:
		for z in [-0.5, 0.0, 0.5]:
			var bottom := pose * (size * Vector3(x, -0.5, z))
			assert(bottom.y <= A.ground(bottom.x, bottom.z) + 0.025, String(collision.get_parent().name))
