extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Client = preload("res://src/client/game_client.gd")
const Arena = Room.Arena

func _initialize() -> void:
	run.call_deferred()

func wall_fixtures() -> Array:
	var result=[]
	var occupied=[]
	for wall: AABB in Arena.obstacles(Vector3(-25,0,-25),Vector3(25,4,25)):
		if wall.size.y<0.7 or minf(wall.size.x,wall.size.z)>1.3: continue
		var axis=Vector3.RIGHT if wall.size.x<wall.size.z else Vector3.BACK
		for sign_axis in [-1,1]:
			var at=wall.get_center()+axis*sign_axis*(wall.size.dot(axis)*.5+.34)
			at.y=Arena.floor_height(at,wall.position.y+.6)
			if Arena.body_blocked(at,Arena.STANDING_HEIGHT) or not Arena.body_blocked(at-axis*sign_axis*.19,Arena.STANDING_HEIGHT): continue
			if occupied.any(func(p):return p.distance_to(at)<2.):continue
			occupied.append(at)
			result.append([at,-axis*sign_axis])
			if result.size()>=4: return result
	return result

func check_localized_hits(client: Node) -> bool:
	var regions = Room.HitRegions
	for expected: int in [regions.HEAD, regions.LEFT_FOREARM, regions.RIGHT_ARM, regions.RIGHT_SHIN]:
		var room := Room.new(2)
		room.join(1)
		var view: Node3D = client.view
		client._on_room_reply("TEST1", 1, "", 15, 0)
		var id := room.find_bot(1 - room.actors[1].team)
		var target: Dictionary = room.actors[id]
		var base := Vector3(19, Arena.ground(19, 5), 5)
		target.p = base
		target.yaw = 0.0
		target.stance = 1 if expected == regions.LEFT_FOREARM else 0
		target.sprint = expected == regions.RIGHT_SHIN
		target.planar = Vector2(0, -6.0) if target.sprint else Vector2.ZERO
		var height := Arena.actor_eye(target) + 0.12
		var from := base + Vector3(0, height * 0.94, -2.0)
		var to := base + Vector3(0, height * 0.94, 1.0)
		if expected == regions.LEFT_FOREARM:
			from = base + Vector3(-0.25, height * 0.70, -2.0)
			to = base + Vector3(-0.25, height * 0.70, 1.0)
		if expected == regions.RIGHT_ARM or expected == regions.RIGHT_SHIN:
			var y := height * (0.78 if expected == regions.RIGHT_ARM else 0.14)
			from = base + Vector3(2.0, y, 0)
			to = base + Vector3(-1.0, y, 0)
		var hit := room.actor_hit(1, from, to)
		assert(hit[0] == id and hit[3] == expected)
		client.receive_snapshot(room.snapshot(), 0, 0)
		var upright: Dictionary = client.frames.back().actors[id]
		view.render_soldier(id, upright, upright.p, upright.yaw, Arena.TICK, false)
		room.projectile_damage(id, 1, Room.Equipment.AWP, 100, hit[2], to - from, hit[1], hit[3], hit[4])
		room.tick += 1
		client.receive_snapshot(room.snapshot(), 0, 0)
		var knocked: Dictionary = client.frames.back().actors[id]
		assert(knocked.impact_segment == expected and knocked.impact_dir.dot((to - from).normalized()) > 0.98)
		view.render_soldier(id, knocked, knocked.p, knocked.yaw, Arena.TICK, false)
		var assembly: Node3D = view.ragdolls[id][0]
		var torso := assembly.get_child(0) as RigidBody3D
		var struck := assembly.get_child(expected) as RigidBody3D
		var direction := (to - from).normalized()
		var speed_difference := (struck.linear_velocity - torso.linear_velocity).dot(direction)
		assert(speed_difference > 2.2)
		if expected == regions.HEAD:
			var left_contact: Vector3 = view.closest_ragdoll_contact(struck, struck.global_position - Vector3.RIGHT * 0.12 - direction * 0.10, -direction)
			var right_contact: Vector3 = view.closest_ragdoll_contact(struck, struck.global_position + Vector3.RIGHT * 0.12 - direction * 0.10, -direction)
			var left_torque := (left_contact - struck.global_position).cross(direction)
			var right_torque := (right_contact - struck.global_position).cross(direction)
			assert(left_torque.y * right_torque.y < 0.0)
		var head_or_limb := struck.get_node("Skin") as Node3D
		var parent_part := torso.get_node("Skin") as Node3D
		var before := parent_part.global_basis.get_rotation_quaternion().inverse() * head_or_limb.global_basis.get_rotation_quaternion()
		var angle := 0.0
		for step in 13:
			await physics_frame
			view.render_soldier(id, knocked, knocked.p, knocked.yaw, Arena.TICK, false)
			var current := parent_part.global_basis.get_rotation_quaternion().inverse() * head_or_limb.global_basis.get_rotation_quaternion()
			angle = maxf(angle, before.angle_to(current))
		print("AWP segment ", expected, " early relative speed ", snappedf(speed_difference, 0.01),
			" m/s, relative rotation ", snappedf(rad_to_deg(angle), 0.1), " deg")
		assert(angle > 0.21)
		view.remove_ragdoll(id)
		await process_frame
	return true

func check_corpse_reacts(client: Node) -> bool:
	var room := Room.new(2)
	room.join(1)
	var id := room.find_bot(1 - room.actors[1].team)
	var actor: Dictionary = room.actors[id]
	var base := Vector3(19, Arena.ground(19, 5), 5)
	actor.p = base
	room.damage(id, 1, 100, Vector3.ZERO, 0)
	actor.quiet_ticks = Arena.DOWN_SETTLE_TICKS + Arena.DOWN_REST_TICKS
	client._on_room_reply("TEST1", 1, "", 15, 0)
	var view: Node3D = client.view
	client.receive_snapshot(room.snapshot(), 0, 0)
	var initial: Dictionary = client.frames.back().actors[id]
	view.render_soldier(id, initial, initial.p, initial.yaw, Arena.TICK, false)
	var assembly: Node3D = view.ragdolls[id][0]
	var torso := assembly.get_child(0) as RigidBody3D
	for step in 155:
		if view.ragdoll_at_rest(torso):
			break
		await physics_frame
		view.render_soldier(id, initial, initial.p, initial.yaw, Arena.TICK, false)
	assert(view.ragdoll_at_rest(torso))
	room.tick += 1
	var from := base + Vector3(2, 0.24, 0)
	room.projectiles.append({id = 777, owner = 1, weapon = Room.Equipment.AWP,
		age = 0.0, p = from, velocity = Vector3.LEFT * 240.0, expires = 70})
	room.update_projectiles()
	client.receive_snapshot(room.snapshot(), 0, 0)
	var hit: Dictionary = client.frames.back().actors[id]
	view.render_soldier(id, hit, hit.p, hit.yaw, Arena.TICK, false)
	assert(not torso.freeze and torso.linear_velocity.x < -1.0)
	room.tick += 5
	room.explode({p = actor.p, owner = 1, weapon = Room.Equipment.FRAG})
	client.receive_snapshot(room.snapshot(), 0, 0)
	var blast: Dictionary = client.frames.back().actors[id]
	view.render_soldier(id, blast, blast.p, blast.yaw, Arena.TICK, false)
	var wave_received := false
	var change := 0.0
	var before_velocity: Vector3 = torso.linear_velocity
	for node in assembly.get_children():
		if node is RigidBody3D and node.get("wave_delay") >= 0.0:
			wave_received = true
	for step in 9:
		await physics_frame
		view.render_soldier(id, blast, blast.p, blast.yaw, Arena.TICK, false)
		change = maxf(change, before_velocity.distance_to(torso.linear_velocity))
	assert(wave_received and change > 1.5 and blast.hp == 0)
	print("PASS sleeping corpse wakes from both projectile and blast snapshots")
	view.remove_ragdoll(id)
	await process_frame
	return true

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var value := int(args[0]) if not args.is_empty() else 13
	var render_stride := 2 if args.size() > 1 and args[1] == "30" else 1
	seed(value)
	var client := Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	client.set_process_input(false)
	client.set_process_unhandled_input(false)
	var view := client.view
	view.menu.hide()
	if not await check_localized_hits(client) or not await check_corpse_reacts(client):
		quit(1)
		return
	view.menu.hide()
	var spins=0
	var stuck=0
	var cases=0
	var max_speed=0.
	var max_step=0.
	for map_id in 3:
		var room=Room.new(2,3,15,map_id)
		room.join(1)
		view.load_map(map_id)
		await physics_frame
		for fixture in wall_fixtures():
			for kind in 3:
				var id=-1
				var a=room.spawn(id,1)
				room.actors[id]=a
				a.merge({reload_remaining=0,equip_remaining=0,ammo=30,cycle_remaining=0},true)
				a.p = fixture[0]
				a.life = cases + 1
				if kind == 0:
					a.stance = 1
				elif kind == 2:
					a.sprint = true
					a.planar = Vector2(0, -6.0)
				var direction: Vector3=fixture[1].rotated(Vector3.UP,0.28 if kind==1 else 0.)
				view.render_soldier(id,a,a.p,0.,Arena.TICK,false)
				if kind == 1:
					var feet: Vector3 = a.p
					var chest := feet + Vector3.UP * Arena.actor_eye(a) * 0.65
					for angle: float in [0.0, 0.7, -0.7, 1.5, -1.5, PI]:
						var charge := feet - direction.rotated(Vector3.UP, angle) * 2.10 + Vector3.UP * 0.15
						if not Arena.world_hit(charge, chest).is_equal_approx(chest):
							continue
						room.explode({p = charge, owner = 1, weapon = Room.Equipment.FRAG})
						break
					assert(a.has("blast_origin"))
				else:
					var impact: Vector3 = a.p + Vector3.UP * Arena.actor_eye(a) * (0.32 if kind == 0 else 0.88) - direction * 0.22
					var segment := Room.HitRegions.RIGHT_SHIN if kind == 0 else Room.HitRegions.HEAD
					room.projectile_damage(id, 1, 0, 100 if kind == 2 else 32, false, direction, impact, segment, Vector3(0.10, 0.06, 0.0))
				var peak=0.
				var step=0.
				var last=Quaternion.IDENTITY
				var settled=0
				var embedded=0
				var recovered := false
				for frame in 340:
					await physics_frame
					if a.hp>0: Arena.move(a,0,a.yaw)
					if kind==0 and frame==13: room.damage(id,1,22,-direction*4.8,53,0)
					recovered = recovered or a.recover > 0
					if frame % render_stride != 0: continue
					view.render_soldier(id,a,a.p,0.,Arena.TICK * render_stride,false)
					if not view.ragdolls.has(id): break
					var corpse: Node3D=view.ragdolls[id][0]
					var torso: RigidBody3D=corpse.get_child(0)
					var cur: Quaternion=torso.get_node("Skin").global_basis.orthonormalized().get_rotation_quaternion()
					if frame>0: step=maxf(step,last.angle_to(cur))
					last=cur
					for child in corpse.get_children():
						if child is RigidBody3D:
							assert(child.global_position.is_finite())
							peak=maxf(peak,child.angular_velocity.length())
					if frame >= 265 and not torso.freeze:
						if Arena.body_blocked(torso.global_position-Vector3.UP*.09,.18,.04): embedded+=1
						if torso.angular_velocity.length()>2.: settled+=1
				if peak > 4.0 or step > 0.26 * render_stride: spins+=1
				if kind < 2 and not recovered:
					stuck+=1
					print("No recovery ",map_id," at ",fixture[0],", kind ",kind)
				if settled>7 or embedded>10: stuck+=1
				max_speed=maxf(max_speed,peak)
				max_step=maxf(max_step,step)
				cases+=1
				if peak>4.0 or step>0.26*render_stride or settled>7 or embedded>10: print("case ",map_id," ",fixture[0]," type ",kind," spin ",peak," step ",step," embedded ",embedded," moving late ",settled)
				view.remove_ragdoll(id)
				await process_frame
		print("map ",map_id," total cases ",cases)
	print("RESULT cases ",cases," spikes ",spins," stuck/spinning late ",stuck," angular peak ",max_speed," step peak ",max_step)
	client.queue_free()
	await process_frame
	quit(1 if spins or stuck or cases < 36 else 0)
