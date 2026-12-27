extends "res://src/shared/entities/body_physics.gd"

const SOLDIER = preload("res://src/shared/scenes/characters/blue.tscn")
var template: Node3D
var crouching: Node3D

func setup(parent: Node, map_id: int) -> void:
	Arena.select_map(map_id)
	var space := SubViewport.new()
	space.own_world_3d = true
	space.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(space)
	space.add_child(self)
	var level := Arena.Maps.scenes[map_id].instantiate()
	# Only static collision is needed for server-side physics.
	for mesh in level.find_children("*","GeometryInstance3D",true,false):
		mesh.free()
	add_child(level)
	template = SOLDIER.instantiate()
	template.hide()
	add_child(template)
	crouching = SOLDIER.instantiate()
	crouching.hide()
	add_child(crouching)
	var player := crouching.get_node("AnimationPlayer") as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("crouch")
	player.seek(0.0,true)

func step(actors: Dictionary, tick: int) -> void:
	for id: int in ragdolls.keys():
		if not actors.has(id) or actors[id].life != ragdolls[id][1] or not actors[id].down or actors[id].waiting:
			remove_ragdoll(id)
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if not actor.down or actor.waiting:
			continue
		var state := actor
		if actor.has("blast_origin") and actor.blast_tick < tick-16:
			actor.erase("blast_origin")
		elif actor.has("blast_origin") and actor.blast_tick < tick-1 and not ragdolls.has(id):
			state = actor.duplicate()
			state.erase("blast_origin")
		if not ragdolls.has(id):
			var stance: int = actor.get("fall_stance",0)
			var model := crouching if stance==1 else template
			model.position = actor.get("fall_start",actor.p)
			model.rotation.y = actor.yaw
			var rig := model.get_node("Rig") as Node3D
			rig.transform = Transform3D.IDENTITY
			if stance == 1:
				rig.position.y = -0.32
			elif stance == 2:
				rig.position = Vector3(0,0.35,0.79)
				rig.rotation.x = -PI/2
			var initial := state.duplicate()
			initial.from_feet = true
			initial.server_body = true
			var created := make_ragdoll(initial,model,model.position)
			created.set_meta("dead", actor.hp <= 0)
			ragdolls[id] = [created, actor.life]
		var assembly: Node3D = ragdolls[id][0]
		var torso := assembly.get_child(0) as RagdollBody
		update_ragdoll(assembly,state)
		var center := torso.global_position
		var floor_y := Arena.floor_height(center,center.y+0.03,Arena.DOWN_SUPPORT_RADIUS)
		actor.p = Vector3(center.x,maxf(center.y-Arena.DOWN_TORSO_HEIGHT,floor_y),center.z)
		actor.planar = Vector2.ZERO
		actor.v = torso.linear_velocity.y
		actor.drift = Vector2(torso.linear_velocity.x,torso.linear_velocity.z)
		var quiet := float(assembly.get_meta("physical_rest",0.0))
		actor.quiet_ticks = mini(120,roundi(quiet*60.0))
		actor.down = maxi(1,actor.down-1)
		if actor.hp <= 0:
			continue
		var support := Vector3.INF
		if quiet >= Arena.DOWN_REST_TICKS * Arena.TICK and actor.down == 1:
			support = find_support(center, floor_y)
		if not support.is_finite() and actor.down==1:
			support = support_after_jitter(assembly,torso,actor.body_hit)
		if not support.is_finite() and Arena.map_id == 1:
			support = trapped_body_support(assembly, torso, actor.body_hit)

		if support.is_finite():
			actor.p = support
			actor.v = 0.0
			actor.drift = Vector2.ZERO
			actor.down = 0
			actor.recover = Arena.GET_UP_TICKS
			remove_ragdoll(id)

func support_after_jitter(assembly: Node3D, torso: RagdollBody, hit_sequence: int) -> Vector3:
	var at := torso.global_position
	var sample: Array = assembly.get_meta("jitter_sample",[hit_sequence,at,0])
	if sample[0]!=hit_sequence or at.distance_squared_to(sample[1])>0.145 or torso.linear_velocity.length_squared()>1.44 or torso.blast_free_time>0.0:
		sample = [hit_sequence,at,0]
	sample[2] += 1
	assembly.set_meta("jitter_sample",sample)
	if sample[2]<105 or sample[2]%15!=0:
		return Vector3.INF
	for radius in [0.20,0.36,0.56,0.78,1.02]:
		for i in 12:
			var candidate := at+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/12)*float(radius)
			candidate.y = Arena.floor_height(candidate,at.y+0.07,0.08)
			if candidate.y>at.y+0.04 or candidate.y<at.y-1.6:
				continue
			if Arena.body_blocked(candidate,Arena.body_height(2)) or not Arena.has_foot_support(candidate,0.08):
				continue
			var across := Vector3(candidate.x,at.y+0.10,candidate.z)
			if not Arena.world_hit(at+Vector3.UP*0.10,across).is_equal_approx(across):
				continue
			var end := candidate+Vector3.UP*0.16
			if Arena.world_hit(across,end).is_equal_approx(end):
				return candidate
	return Vector3.INF

func trapped_body_support(assembly: Node3D, torso: RagdollBody, hit_sequence: int) -> Vector3:
	var pelvis := torso.global_position - Vector3.UP * 0.19
	var terrain := Arena.ground(pelvis.x, pelvis.z)
	if torso.global_position.y < terrain - 0.55:
		# A body that was created overlapping a solid can sink through the
		# terrain before its collision mask comes back. Recover at the surface.
		pelvis.y = terrain
		if not Arena.body_blocked(pelvis, Arena.CROUCH_HEIGHT):
			return pelvis
		var overlapping := Arena.trapping_rocks(pelvis, Arena.CROUCH_HEIGHT)
		if not overlapping.is_empty():
			return Arena.rock_exit(pelvis, overlapping, Arena.CROUCH_HEIGHT)
	var rocks := Arena.trapping_rocks(pelvis, 0.55, 0.20)
	# Bodies that spawned intersecting a rock may still be waiting to restore
	# their world mask. Detect actual penetration even when there is no contact.
	if rocks.is_empty():
		assembly.remove_meta("rock_trap")
		return Vector3.INF
	var trap: Array = assembly.get_meta("rock_trap", [hit_sequence, pelvis, 0])
	if trap[0] != hit_sequence or pelvis.distance_squared_to(trap[1]) > 0.04:
		trap = [hit_sequence, pelvis, 0]
	trap[2] += 1
	assembly.set_meta("rock_trap", trap)
	if trap[2] == 105 or (trap[2] > 105 and trap[2] % 30 == 0):
		return Arena.rock_exit(pelvis, rocks, Arena.body_height(1))
	return Vector3.INF

func find_support(center:Vector3, floor_y:float) -> Vector3:
	# A foot can share a stair with the next riser. Search locally only.
	for radius: float in [0.0,0.12,0.24,0.36,0.48]:
		for i in (1 if radius == 0 else 12):
			var at := center + Vector3.RIGHT.rotated(Vector3.UP,i*TAU/12)*radius
			at.y = Arena.floor_height(at, floor_y+Arena.STEP_HEIGHT+0.03)
			if absf(at.y-floor_y)>Arena.STEP_HEIGHT+0.04 or Arena.body_blocked(at,Arena.body_height(2)):
				continue
			var chest := at + Vector3.UP*0.35
			if Arena.world_hit(center,chest).is_equal_approx(chest):
				return at
	return Vector3.INF

func hit(id: int, from: Vector3, to: Vector3, padding: float) -> Array:
	return intersect_capsules(id,from,to,padding,hit_capsules(id))

func hit_capsules(id: int) -> Array:
	var capsules := []
	var assembly: Node3D = ragdolls[id][0]
	for i in SEGMENT_COUNT:
		var body := assembly.get_child(i) as RagdollBody
		var collider := body.get_child(0) as CollisionShape3D
		var shape := collider.shape as CapsuleShape3D
		capsules.append([collider.global_transform, maxf(shape.height * 0.5 - shape.radius,0.0), shape.radius, collider.basis])
	return capsules

static func intersect_capsules(id: int, from: Vector3, to: Vector3, padding: float, capsules: Array) -> Array:
	var result := []
	var limit := to
	for i in capsules.size():
		var transform_hit: Transform3D = capsules[i][0]
		var inv := transform_hit.affine_inverse()
		var a: Vector3 = inv * from
		var b: Vector3 = inv * limit
		var half: float = capsules[i][1]
		var radius: float = capsules[i][2] + padding + 0.025
		var contact: Variant = capsule_contact(a,b,half,radius)
		if contact == null:
			continue
		limit = transform_hit * Vector3(contact)
		result = [id,limit,i==HitRegions.HEAD,i,capsules[i][3] * Vector3(contact)]
	return result

static func capsule_contact(from: Vector3, to: Vector3, half: float, radius: float) -> Variant:
	var axis_point := Vector3(0, clampf(from.y, -half, half), 0)
	if from.distance_squared_to(axis_point) <= radius * radius:
		return from
	var best: Variant = null
	var distance := from.distance_squared_to(to) + 0.00001
	var travel := to - from
	var side := Vector2(from.x, from.z)
	var motion := Vector2(travel.x, travel.z)
	var a := motion.length_squared()
	var b := side.dot(motion)
	var discriminant := b * b - a * (side.length_squared() - radius * radius)
	if a > 0.0000001 and discriminant >= 0.0:
		var ratio := (-b - sqrt(discriminant)) / a
		if ratio >= 0.0 and ratio <= 1.0 and absf(from.y + travel.y * ratio) <= half:
			best = from + travel * ratio
			distance = from.distance_squared_to(best)
	for end in [-half, half]:
		var cap := Geometry3D.segment_intersects_sphere(from,to,Vector3(0,end,0),radius)
		if not cap.is_empty() and from.distance_squared_to(cap[0]) < distance:
			best = cap[0]
			distance = from.distance_squared_to(best)
	return best

func write_poses(out: StreamPeerBuffer,actors: Dictionary) -> void:
	var ids := []
	for id: int in ragdolls:
		if actors.has(id) and actors[id].down and actors[id].life==ragdolls[id][1]:
			ids.append(id)
	out.put_u8(ids.size())
	for id: int in ids:
		out.put_32(id)
		for i in SEGMENT_COUNT:
			var body := ragdolls[id][0].get_child(i) as RagdollBody
			var offset: Vector3 = (body.global_position-actors[id].p)*60.0
			var q := body.global_basis.orthonormalized().get_rotation_quaternion()
			for component: float in [offset.x,offset.y,offset.z,q.x*127,q.y*127,q.z*127,q.w*127]:
				out.put_8(clampi(roundi(component),-127,127))
