extends Node3D

const HitRegions = preload("res://src/shared/entities/hit_regions.gd")
const RagdollBody = preload("res://src/shared/entities/ragdoll_body.gd")
const Arena = preload("res://src/shared/arena.gd")
const SEGMENT_COUNT := 10
const BODY = preload("res://src/shared/scenes/characters/ragdoll.tscn")
var ragdolls: Dictionary = {}

func make_ragdoll(actor: Dictionary, model: Node3D, place: Vector3) -> Node3D:
	var assembly := BODY.instantiate() as Node3D
	var joints: Array[Joint3D] = []
	for joint in assembly.get_children():
		if joint is Joint3D:
			joint.owner = null
			assembly.remove_child(joint)
			if actor.has("bones"):
				joint.free()
			else:
				joints.append(joint)
	add_child(assembly)
	var dead: bool = actor.hp <= 0
	assembly.set_meta("dead", dead)
	assembly.set_meta("body_hit", actor.get("body_hit", 0))
	var drift: Vector2 = actor.drift
	var velocity := Vector3(drift.x, actor.v, drift.y)
	var has_wave := actor.has("blast_origin")
	if has_wave:
		velocity = actor.blast_motion
	var righting_axis := Vector3.UP.cross(velocity).normalized()
	var impact_spin: Vector3 = actor.get("fall_spin", Vector3.ZERO)
	var force := float(actor.get("fall_force", clampf(velocity.length() / 8.0, 0.25, 1.0)))
	var struck: int = actor.get("impact_segment", HitRegions.NONE)
	var localized := struck >= HitRegions.TORSO and struck < SEGMENT_COUNT
	var twist := sin(float(actor.number) * 2.17 + float(actor.life) * 1.31)
	var tumble := (impact_spin + righting_axis * minf(drift.length() * 0.18, 1.15) + Vector3.UP * twist * 0.6).limit_length(3.55)
	assembly.set_meta("struck_segment", struck)
	var rig: Node3D = model.get_node("Rig")
	var torso_part := rig.get_node("Torso") as Node3D
	var torso_center := torso_part.to_global(assembly.get_child(0).get_meta("center"))
	var safe_center := place + Vector3.UP * Arena.DOWN_TORSO_HEIGHT
	var translation := Vector3.ZERO if dead or actor.get("from_feet",false) else safe_center - torso_center
	if has_wave:
		translation = Vector3(actor.blast_feet) - place
	var bodies: Dictionary = {}
	for index in SEGMENT_COUNT:
		var body := assembly.get_child(index) as RagdollBody
		var segment_name: String = body.get_meta("segment")
		var parent_name: String = body.get_meta("parent_segment","")
		var part: Node3D = rig.get_node(segment_name)
		var center: Vector3 = body.get_meta("center")
		var dimensions_scale := part.global_basis.get_scale().abs()
		var orientation := part.global_basis.orthonormalized()
		var at := part.to_global(center) + translation
		body.global_transform = Transform3D(orientation, at)
		var skin := Node3D.new()
		skin.name = "Skin"
		body.add_child(skin)
		skin.top_level = true
		skin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		body.set_meta("skin_scale", dimensions_scale)
		body.set_meta("visual_scale", dimensions_scale)
		body.set_meta("parent_segment", parent_name)
		if not parent_name.is_empty():
			var parent_part := rig.get_node(parent_name) as Node3D
			body.set_meta("socket", parent_part.to_local(part.global_position))
		if not actor.get("server_body",false):
			for mesh: Node3D in part.get_children():
				if mesh.name not in [&"Forearm",&"Shin",&"ThrowProp"] and mesh != model.get_meta("weapon",self):
					skin.add_child(mesh.duplicate())
		var lever := part.to_global(center) - torso_part.global_position
		var flutter := Vector3(randf_range(-0.40, 0.40), randf_range(-0.22, 0.22), randf_range(-0.40, 0.40))
		var swing := Vector3.ZERO
		if segment_name.begins_with("Arm") or segment_name.begins_with("Leg"):
			var side := -1.0 if "Left" in segment_name else 1.0
			var arm := segment_name.begins_with("Arm")
			var trailing := side * (0.50 + twist * 0.38)
			var local_swing := Vector3(trailing if arm else -trailing * 0.72, 0.0, side * (0.84 if arm else 0.28))
			if segment_name.ends_with("/Shin"):
				local_swing.x -= 0.85 + side * twist
			elif segment_name.ends_with("/Forearm"):
				local_swing.x += 0.65 - side * twist * 0.65
			swing = model.global_basis * local_swing
		# A localized shot transfers momentum through the joints over the next ticks.
		# The body starts following the server's trajectory, then the struck part gets its own kick.
		var carried := 0.58 if localized else 1.0
		if has_wave:
			flutter *= 0.4
			swing *= 0.3
		body.linear_velocity = velocity * carried + tumble.cross(lever) * (0.25 if localized else 0.42)
		body.angular_velocity = (tumble * (0.42 if localized else 1.0) + flutter + swing).limit_length(RagdollBody.MAX_SPIN)
		bodies[segment_name] = body
	if actor.has("bones"):
		follow_snapshot(assembly,actor.bones,Arena.TICK)
		return assembly
	var shift := ragdoll_clearance(bodies.values())
	translation += shift
	for body: RigidBody3D in bodies.values():
		body.global_position += shift
		body.reset_physics_interpolation()
		set_ragdoll_collision(body)
	for joint in joints:
		var child := assembly.get_node(NodePath(joint.node_b.get_name(1))) as RagdollBody
		var part := rig.get_node(child.get_meta("segment")) as Node3D
		align_joint(joint,child,part,translation)
		assembly.add_child(joint)
	if has_wave:
		queue_blast_wave(assembly, actor)
	elif localized:
		var struck_body := assembly.get_child(struck) as RagdollBody
		apply_localized_ragdoll_impulse(struck_body, actor, model.global_basis.orthonormalized(), force)
	sync_ragdoll_skin(assembly)
	return assembly

func apply_localized_ragdoll_impulse(body: RagdollBody, actor: Dictionary, frame: Basis, force: float) -> void:
	var direction: Vector3 = actor.get("impact_dir", Vector3.ZERO)
	if direction.is_zero_approx():
		return
	var hit_offset := frame * Vector3(actor.get("impact_offset", Vector3.ZERO))
	var contact := closest_ragdoll_contact(body, body.global_position + hit_offset, -direction) - body.global_position
	var speed := lerpf(3.2, 6.1, force)
	body.linear_velocity = (body.linear_velocity + direction * speed).limit_length(RagdollBody.MAX_SPEED)
	body.apply_torque_impulse(contact.cross(direction * body.mass * speed))

func closest_ragdoll_contact(body: RagdollBody, world_point: Vector3, outward: Vector3 = Vector3.ZERO) -> Vector3:
	var collider := body.get_child(0) as CollisionShape3D
	var capsule := collider.shape as CapsuleShape3D
	var pose := collider.global_transform
	var local := pose.affine_inverse() * world_point
	var half_axis := maxf(0.0, capsule.height * 0.5 - capsule.radius)
	var axis := Vector3(0, clampf(local.y, -half_axis, half_axis), 0)
	var normal := local - axis
	if not outward.is_zero_approx():
		# Preserve the marked point along the capsule and use the incoming surface
		# on glancing hits where the coarse network hit box lies inside the capsule.
		var facing := pose.basis.inverse() * outward
		if normal.length_squared() < 0.001 or normal.dot(facing) < 0.0:
			normal = facing
	if normal.is_zero_approx():
		normal = Vector3.BACK
	return pose * (axis + normal.normalized() * capsule.radius)

func queue_blast_wave(assembly: Node3D, actor: Dictionary) -> void:
	var origin: Vector3 = actor.blast_origin
	var strength := float(actor.blast_power)
	var torso := assembly.get_child(0) as RagdollBody
	var from_below := smoothstep(0.08, 0.88, (torso.global_position - origin).normalized().y)
	var frame := torso.global_basis.orthonormalized()
	var handedness := -1.0 if posmod(int(actor.number) + int(actor.life), 2) == 0 else 1.0
	var pressure_lever := -frame.z * 0.24 + frame.x * handedness * 0.16 - Vector3.UP * 0.42
	var rotation_axis := pressure_lever.cross((torso.global_position - origin).normalized()).normalized()
	var roll := rotation_axis * lerpf(1.0, 4.0, from_below) * lerpf(0.35, 1.08, strength)
	for node in assembly.get_children():
		var body := node as RagdollBody
		if body == null:
			continue
		var point := closest_ragdoll_contact(body, origin)
		var offset := point - origin
		var distance := offset.length()
		var outward := offset.normalized() if distance > 0.05 else Vector3.UP
		# Sample the near face. Solid cover between source and segment stops its kick.
		var sample := point + (origin - point).normalized() * 0.025
		if not Arena.world_hit(origin, sample).is_equal_approx(sample):
			continue
		var region: String = body.get_meta("segment")
		var lower := region.begins_with("Leg")
		var side := -1.0 if "Left" in region else 1.0
		var exposure := lerpf(1.0, 0.47, smoothstep(0.0, 3.0, distance))
		var lift_bias := 1.0 + from_below * (0.50 if lower else -0.22)
		if lower:
			lift_bias *= 1.0 + side * handedness * from_below * 0.26
		var kick := outward * (17.4 * strength * exposure * lift_bias)
		var contact := point - body.global_position
		if from_below > 0.0:
			# One leg takes the front of the wave. The offset of the load through
			# the pelvis pitches the torso while the joints pull it after the legs.
			var pressure_side := frame.x * handedness * (0.15 if region == "Torso" else 0.06)
			var pitch_axis := -frame.z * (0.18 if region == "Torso" else 0.05)
			contact += (pressure_side + pitch_axis) * from_below
		var tumbling := roll.cross(body.global_position - torso.global_position)
		body.angular_damp = 0.49
		var segment_rotation := roll * 0.76
		if lower:
			var flex := (-1.9 if region.ends_with("/Shin") else 1.15) * from_below * (0.85 + side * handedness * 0.28)
			segment_rotation += body.global_basis.x.normalized() * flex
		body.queue_wave(distance / 25.0, (kick + tumbling).limit_length(15.8), contact.limit_length(0.34), segment_rotation)

func set_ragdoll_collision(body: RagdollBody) -> void:
	var collider := body.get_child(0) as CollisionShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.transform = collider.global_transform
	query.collision_mask = 2
	body.waiting_for_clearance = not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
	body.collision_mask = 0 if body.waiting_for_clearance else 2

func ragdoll_clearance(bodies: Array) -> Vector3:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 2
	var best := Vector3.ZERO
	var fewest := bodies.size() + 1
	var torso := bodies[0] as RagdollBody
	var from := torso.global_position
	var torso_clear := not Arena.body_blocked(from - Vector3.UP * 0.12, 0.24, 0.08)
	for shift: Vector3 in [Vector3.ZERO, Vector3(0, 0.16, 0), Vector3(0, 0.31, 0),
			Vector3(0.19, 0.22, 0), Vector3(-0.19, 0.22, 0), Vector3(0, 0.22, 0.19), Vector3(0, 0.22, -0.19),
			Vector3(0, 0.54, 0), Vector3(0, 0.76, 0)]:
		if torso_clear and not Arena.world_hit(from, from + shift, 0.08).is_equal_approx(from + shift):
			continue
		var blocked := 0
		for body: RigidBody3D in bodies:
			var collider := body.get_child(0) as CollisionShape3D
			query.shape = collider.shape
			query.transform = collider.global_transform
			query.transform.origin += shift
			if not space.intersect_shape(query, 1).is_empty():
				blocked += 1
		if blocked < fewest:
			best = shift
			fewest = blocked
		if blocked == 0:
			break
	return best

func sync_ragdoll_skin(assembly: Node3D, delta: float = Arena.TICK) -> void:
	var skins := {}
	for node in assembly.get_children():
		var body := node as RigidBody3D
		if body == null:
			continue
		var skin := body.get_node("Skin") as Node3D
		var parent_name: String = body.get_meta("parent_segment")
		var scale: Vector3 = body.get_meta("visual_scale")
		var pose := body.global_transform if body.freeze else body.get_global_transform_interpolated()
		var basis := pose.basis.orthonormalized().scaled_local(scale)
		var pivot: Vector3 = pose.origin - basis * Vector3(body.get_meta("center"))
		if not parent_name.is_empty():
			var parent_skin: Node3D = skins[parent_name]
			pivot = parent_skin.to_global(body.get_meta("socket"))
			if not body.freeze:
				var parent_basis := parent_skin.global_basis.orthonormalized()
				var relative := (parent_basis.inverse() * basis.orthonormalized()).get_euler()
				var limb_name: String = body.get_meta("segment")
				# Copy the joint pose from physics. No airborne pose target.
				if limb_name.ends_with("/Shin"):
					relative = Vector3(clampf(relative.x, -1.90, 0.09), 0.0, 0.0)
				elif limb_name.ends_with("/Forearm"):
					relative = Vector3(clampf(relative.x, -0.12, 1.85), 0.0, 0.0)
				else:
					relative = Vector3(clampf(relative.x, -1.35, 1.35), clampf(relative.y, -0.52, 0.52),
						clampf(relative.z, -0.90, 0.90))
				var rotation := Quaternion.from_euler(relative)
				var previous_local: Quaternion = skin.get_meta("local_rotation", rotation)
				var struck := int(assembly.get_meta("struck_segment", HitRegions.NONE))
				var reacting: bool = struck >= HitRegions.TORSO and struck < SEGMENT_COUNT and body.get_index() == struck and float(assembly.get_meta("age", 0.0)) < 0.30
				var angle := previous_local.angle_to(rotation)
				if angle > 0.0001:
					var speed := 9.0 if reacting else 4.5
					rotation = previous_local.slerp(rotation, minf(1.0, delta * speed / angle))
				skin.set_meta("local_rotation", rotation)
				basis = (parent_basis * Basis(rotation)).scaled_local(scale)
		if parent_name.is_empty() and not body.freeze and skin.has_meta("initialized"):
			var previous := skin.global_basis.orthonormalized().get_rotation_quaternion()
			var next := basis.orthonormalized().get_rotation_quaternion()
			var angle := previous.angle_to(next)
			if angle > 0.0001:
				basis = Basis(previous.slerp(next, minf(1.0, delta * 4.0 / angle))).scaled_local(scale)
			if parent_name.is_empty():
				var center := Vector3(body.get_meta("center"))
				var last_center := skin.to_global(center)
				pivot = last_center.move_toward(pose.origin, delta * 12.0) - basis * center
		skin.set_meta("initialized", true)
		skin.global_transform = Transform3D(basis, pivot)
		skins[body.get_meta("segment")] = skin

func align_joint(joint: Joint3D, body: RagdollBody, part: Node3D, translation: Vector3) -> void:
	# Joint limits live in the scene. Bind their axes to the current limb pose.
	var frame := part.global_basis.orthonormalized()
	var axis := frame * Vector3(body.get_meta("center")).normalized()
	var hinge := axis.cross(frame.z).normalized()
	var orientation := Basis(axis,hinge,axis.cross(hinge))
	if joint is HingeJoint3D:
		var along := axis.slide(frame.x).normalized()
		orientation = Basis(along,frame.x.cross(along),frame.x)
	joint.transform = Transform3D(orientation,part.global_position+translation)

func update_ragdoll(assembly: Node3D, actor: Dictionary, delta: float = Arena.TICK) -> void:
	var torso := assembly.get_child(0) as RagdollBody
	if actor.has("bones"):
		follow_snapshot(assembly,actor.bones,delta)
		return
	var age := float(assembly.get_meta("age", 0.0)) + delta
	assembly.set_meta("age", age)
	var impact_sequence := int(actor.get("body_hit", 0))
	var hit_again := impact_sequence != int(assembly.get_meta("body_hit", 0))
	assembly.set_meta("body_hit", impact_sequence)
	var last_down := int(assembly.get_meta("down_ticks", 0))
	assembly.set_meta("down_ticks", actor.down)
	var died: bool = actor.hp <= 0 and not assembly.get_meta("dead")
	if died:
		assembly.set_meta("dead", true)
	if hit_again or died or torso.freeze or (last_down > 0 and actor.down > last_down + 5):
		var drift: Vector2 = actor.drift
		if torso.freeze or hit_again:
			assembly.set_meta("age", 0.0)
			assembly.set_meta("physical_rest", 0.0)
			assembly.remove_meta("rest_sample")
			assembly.remove_meta("visual_get_up")
			assembly.remove_meta("landing_wait")
		var velocity := Vector3(drift.x, actor.v, drift.y)
		var wave_hit := hit_again and actor.has("blast_origin")
		var previous_velocity := torso.linear_velocity
		for node in assembly.get_children():
			var body := node as RigidBody3D
			if body != null:
				var relative := (body.linear_velocity - previous_velocity).limit_length(0.45)
				var was_frozen := body.freeze
				body.freeze = false
				body.remove_meta("recovery_origin")
				body.collision_layer = 4
				if was_frozen:
					set_ragdoll_collision(body)
				else:
					body.collision_mask = 0 if body.get("waiting_for_clearance") else 2
				body.angular_damp = 0.49
				body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
				body.reset_physics_interpolation()
				if not wave_hit and (was_frozen or not hit_again):
					body.linear_velocity = velocity + relative
				if was_frozen:
					body.angular_velocity = Vector3.ZERO
		if wave_hit:
			queue_blast_wave(assembly, actor)
		elif hit_again:
			var index := int(actor.get("impact_segment", HitRegions.NONE))
			if index < SEGMENT_COUNT and index >= 0:
				var hit_body := assembly.get_child(index) as RagdollBody
				apply_localized_ragdoll_impulse(hit_body, actor, hit_body.global_basis.orthonormalized(), float(actor.get("fall_force", 0.0)) * 0.65)
	var bodies: Array[RagdollBody] = []
	var contacts := 0
	for node in assembly.get_children():
		if node is RagdollBody:
			bodies.append(node)
			contacts += int(node.touching_world)
	# Support through the limbs also dissipates rotation through the connected joints.
	# There is no attraction to the floor or motor pushing toward an animation pose.
	var resistance := 0.0 if contacts == 0 else minf(0.7 + contacts * 0.52, 4.1)
	if torso.linear_velocity.length_squared() < 0.60 and contacts >= 2:
		resistance *= 1.65
	for body in bodies:
		body.contact_resistance = resistance
	update_ragdoll_rest(assembly, torso, delta)
	sync_ragdoll_skin(assembly, delta)

func update_ragdoll_rest(assembly: Node3D, torso: RagdollBody, delta: float) -> void:
	if not ragdoll_at_rest(torso):
		assembly.set_meta("physical_rest", 0.0)
		assembly.remove_meta("rest_sample")
		return
	var current: Array[Transform3D] = []
	for node in assembly.get_children():
		if node is RagdollBody:
			var skin := node.get_node("Skin") as Node3D
			var pose := Transform3D(skin.global_basis.orthonormalized(), skin.to_global(node.get_meta("center")))
			current.append(pose)
	var sample: Array = assembly.get_meta("rest_sample", current)
	var stable := true
	for index in current.size():
		var previous: Transform3D = sample[index]
		if previous.origin.distance_squared_to(current[index].origin) > (0.0036 if index == 0 else 0.0225) or \
				(index == 0 and previous.basis.get_rotation_quaternion().angle_to(current[index].basis.get_rotation_quaternion()) > 0.22):
			stable = false
			break
	if not stable or not assembly.has_meta("rest_sample"):
		assembly.set_meta("rest_sample", current)
		assembly.set_meta("physical_rest", 0.0)
	else:
		assembly.set_meta("physical_rest", minf(float(assembly.get_meta("physical_rest", 0.0)) + delta, 2.0))

func ragdoll_at_rest(torso: RagdollBody) -> bool:
	if torso.blast_free_time > 0.0 or torso.linear_velocity.length_squared() > 0.36 or torso.angular_velocity.length_squared() > 2.25:
		return false
	var at := torso.global_position
	if at.y - Arena.floor_height(at, at.y + Arena.FLOOR_EPSILON, Arena.DOWN_SUPPORT_RADIUS) > 0.95:
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 2
	var space := get_world_3d().direct_space_state
	for node in torso.get_parent().get_children():
		var body := node as RagdollBody
		if body == null:
			continue
		var collider := body.get_child(0) as CollisionShape3D
		query.shape = collider.shape
		query.transform = collider.global_transform
		query.transform.origin.y -= 0.08
		if not space.intersect_shape(query, 1).is_empty():
			return true
	return false

func remove_ragdoll(id: int) -> void:
	if ragdolls.has(id):
		ragdolls[id][0].queue_free()
		ragdolls.erase(id)


func follow_snapshot(assembly: Node3D, bones: Array, delta: float) -> void:
	var fresh := not assembly.has_meta("remote")
	assembly.set_meta("remote", true)
	for i in bones.size():
		var body := assembly.get_child(i) as RagdollBody
		if fresh:
			body.freeze = true
			body.collision_mask = 0
			body.collision_layer = 0
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var goal: Transform3D = bones[i]
		var weight := 1.0 if fresh or body.global_position.distance_squared_to(goal.origin)>2.25 else 1.0-exp(-delta*36.0)
		body.global_transform = body.global_transform.interpolate_with(goal,weight)
	sync_ragdoll_skin(assembly,delta)
