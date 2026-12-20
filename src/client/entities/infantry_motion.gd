extends RefCounted

const Arena = preload("res://src/shared/arena.gd")

var phase := 0.0
var run := 0.0
var crouch := 0.0
var prone := 0.0
var load := 0.0
var air := 0.0
var air_time := 0.0
var vertical := 0.0
var grounded := true
var initialized := false
var moving := 0.0
var feet := [{}, {}]

func update(rig: Node3D, actor: Dictionary, delta: float, detailed: bool = true) -> bool:
	var position: Vector3 = actor.p
	var velocity: Vector2 = actor.planar
	var speed := velocity.length() if actor.mount == 0 else 0.0
	var smoothing := 1.0 - exp(-delta * 15.0)
	run = lerpf(run, float(actor.sprint), 1.0 - exp(-delta * 9.0))
	crouch = lerpf(crouch, float(actor.stance == 1), smoothing)
	prone = lerpf(prone, float(actor.stance == 2), 1.0 - exp(-delta * 11.0))
	moving = lerpf(moving, clampf(speed / 3.2, 0.0, 1.0), 1.0 - exp(-delta * 14.0))
	var on_ground: bool = actor.mount != 0 or (Arena.grounded_at(position, actor.v) if detailed else absf(actor.v) < 0.1)
	air = lerpf(air, float(not on_ground), 1.0 - exp(-delta * 17.0))
	load *= exp(-delta * 10.0)
	var landing := initialized and on_ground and not grounded and vertical < -1.6
	if landing:
		load = clampf(-vertical / 6.7, 0.22, 1.0)
	initialized = true
	grounded = on_ground
	vertical = actor.v
	var cycle := lerpf(1.34, 1.94, run)
	var old_step := floori(phase * 2.0)
	if on_ground:
		phase += delta * cycle * moving
	var stride := sin(phase * TAU) * moving * (1.0 - air)
	var transfer := cos(phase * TAU * 2.0) * moving * (1.0 - air)
	var p := Vector3(actor.lean * 0.12 + stride * 0.035,
		-crouch * 0.31 - run * 0.065 - load * 0.17 + transfer * 0.029,
		-run * 0.08 + crouch * 0.11)
	p = p.lerp(Vector3(0, 0.35, 0.79), prone)
	rig.position = rig.position.lerp(p, smoothing)
	air_time = 0.0 if on_ground else air_time + delta
	var falling: bool = not on_ground and vertical < -4.5 and not actor.air_tuck and prone < 0.4
	var fall_pitch := sin(air_time * 4.4) * 0.085 if falling else 0.0
	var fall_roll := sin(air_time * 6.0) * 0.075 if falling else 0.0
	var pitch := crouch * 0.19 + run * 0.18 + load * 0.23 + clampf(-vertical * 0.026, -0.16, 0.14) * air
	var roll: float = -actor.lean * 0.21 + stride * 0.048 + fall_roll
	var target_rotation := Vector3(lerpf(pitch + fall_pitch, -PI * 0.5, prone), 0.0, roll)
	rig.rotation = rig.rotation.lerp(target_rotation, smoothing)
	rig.scale = rig.scale.lerp(Vector3.ONE, smoothing)
	if falling or (on_ground and not detailed and moving>0.6 and prone<0.2):
		var player := rig.get_node("../AnimationPlayer") as AnimationPlayer
		var clip := "fall" if falling else ("crouch" if crouch>0.5 else ("run" if run>0.5 else "walk"))
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		if player.assigned_animation != clip:
			player.play(clip)
		player.seek(fposmod(air_time if falling else phase*player.current_animation_length,player.current_animation_length),true)
		for foot in feet:
			foot.clear()
		return landing or old_step!=floori(phase*2.0)
	var direction := Vector3(velocity.x, 0, velocity.y)
	for index in range(2):
		var side := "Left" if index == 0 else "Right"
		var leg: Node3D = rig.get_node("Leg" + side)
		var shin: Node3D = leg.get_node("Shin")
		var foot: Node3D = shin.get_node("Foot")
		var factor := -1.0 if index == 0 else 1.0
		if not on_ground or prone > 0.45 or actor.mount != 0:
			feet[index].clear()
			var up := smoothstep(-1.3, 5.5, vertical)
			var tuck := 0.43 if actor.air_tuck else 0.0
			var knee := lerpf(0.13, 0.78, up) + tuck + factor * (0.18 + up * 0.09)
			var flex := lerpf(-0.31, -1.14, up) - tuck
			leg.rotation.x = lerpf(leg.rotation.x, lerpf(knee, stride * factor * 0.24, prone), smoothing)
			leg.rotation.z = lerpf(leg.rotation.z, factor * (0.12 + prone * 0.11), smoothing)
			shin.rotation.x = lerpf(shin.rotation.x, lerpf(flex, -0.34 - maxf(0.0, stride * factor) * 0.54, prone), smoothing)
			shin.rotation.y = lerpf(shin.rotation.y, 0.0, smoothing)
			shin.rotation.z = lerpf(shin.rotation.z, 0.0, smoothing)
			foot.rotation = foot.rotation.lerp(Vector3(lerpf(0.14, -0.30, up), 0, 0), smoothing)
		elif not detailed:
			feet[index].clear()
			leg.rotation = leg.rotation.lerp(Vector3(stride * factor * 0.55 + crouch * 0.55, 0, factor * 0.06), smoothing)
			shin.rotation = shin.rotation.lerp(Vector3(-maxf(0.0, -stride * factor) * 0.7 - crouch * 0.74, 0, 0), smoothing)
			foot.rotation = foot.rotation.lerp(Vector3.ZERO, smoothing)
		else:
			var rest := position + Vector3(factor * lerpf(0.13, 0.18, crouch), 0, 0.012).rotated(Vector3.UP, rig.global_rotation.y)
			var stance_time := lerpf(0.53, 0.29, run)
			var stride_phase := fposmod(phase + index * 0.5, 1.0)
			var aimed_at := planted_target(feet[index], rest, position, direction, stride_phase,
				stance_time, cycle, speed, delta)
			solve_leg(rig, leg, shin, foot, aimed_at, smoothing)
	return landing or (on_ground and prone < 0.45 and speed > 1.7 and floori(phase * 2.0) != old_step)

func planted_target(state: Dictionary, rest: Vector3, root: Vector3, motion: Vector3,
		time: float, contact_end: float, cycle: float, speed: float, delta: float) -> Vector3:
	var stepping := speed > 0.35
	var planted := time < contact_end or not stepping
	var previous: Vector3 = state.current if state.has("current") else support(rest, root)
	var last_contact: bool = state.get("contact", false)
	if not stepping:
		previous = previous.lerp(support(rest, root), minf(delta * 11.0, 1.0))
	elif planted:
		if not last_contact:
			previous = support(previous, root)
		if previous.slide(Vector3.UP).distance_to(rest.slide(Vector3.UP)) > 0.71 or absf(previous.y - root.y) > 0.49:
			previous = previous.move_toward(support(rest, root), delta * 6.0)
	else:
		if last_contact or not state.has("release"):
			state.release = previous
		var weight := smoothstep(contact_end, 1.0, time)
		var lead := (motion * ((contact_end * 0.57 + (1.0 - time)) / cycle)).limit_length(0.50)
		var target := support(rest + lead, root)
		var release: Vector3 = state.release
		var lift := sin(weight * PI) * (0.15 + run * 0.12 + crouch * 0.035)
		previous = release.lerp(target, weight) + Vector3.UP * lift
	state.contact = planted
	state.current = previous
	return previous

func support(at: Vector3, root: Vector3) -> Vector3:
	var from := root + Vector3.UP * 0.32
	var to := Vector3(at.x, from.y, at.z)
	var clear := Arena.world_hit(from, to, 0.035)
	if not clear.is_equal_approx(to):
		at = clear.move_toward(from, 0.045)
	at.y = Arena.floor_height(at, root.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON, 0.04) + 0.053
	return at

func solve_leg(rig: Node3D, leg: Node3D, shin: Node3D, foot: Node3D, target: Vector3, smoothing: float) -> void:
	var goal := rig.to_local(target) - leg.position
	var upper := shin.position.length()
	var lower := foot.position.length()
	var distance := clampf(goal.length(), 0.14, upper + lower - 0.009)
	var axis := goal.normalized() if not goal.is_zero_approx() else Vector3.DOWN
	var along := (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var bend := Vector3.FORWARD.slide(axis).normalized()
	if bend.length_squared() < 0.1:
		bend = Vector3.RIGHT.slide(axis).normalized()
	var knee := along * axis + sqrt(maxf(0.0, upper * upper - along * along)) * bend
	var upper_rotation := Quaternion(shin.position.normalized(), knee.normalized())
	var lower_direction := upper_rotation.inverse() * (axis * distance - knee).normalized()
	var lower_rotation := Quaternion(foot.position.normalized(), lower_direction)
	leg.quaternion = leg.quaternion.slerp(upper_rotation, smoothing)
	shin.quaternion = shin.quaternion.slerp(lower_rotation, smoothing)
	var level := Basis(Vector3.UP, rig.global_rotation.y).get_rotation_quaternion()
	var ankle := shin.global_basis.orthonormalized().get_rotation_quaternion().inverse() * level
	foot.quaternion = foot.quaternion.slerp(ankle, smoothing)

func hold_foregrip(rig: Node3D, target: Vector3, blend: float, left: bool = true) -> void:
	var arm := rig.get_node("ArmLeft" if left else "ArmRight") as Node3D
	var forearm := arm.get_node("Forearm") as Node3D
	var wrist: Vector3 = forearm.get_meta("wrist")
	var reach := rig.to_local(target) - arm.position
	if reach.is_zero_approx():
		return
	var upper := forearm.position.length()
	var lower := wrist.length()
	var distance := clampf(reach.length(), 0.11, upper + lower - 0.009)
	var axis := reach.normalized()
	var along := (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var pole := Vector3(-0.68 if left else 0.68, -1.0, 0.24).slide(axis).normalized()
	var elbow := along * axis + sqrt(maxf(0.0, upper * upper - along * along)) * pole
	var shoulder_turn := Quaternion(forearm.position.normalized(), elbow.normalized())
	arm.quaternion = arm.quaternion.slerp(shoulder_turn, blend)
	var wrist_direction := arm.quaternion.inverse() * (axis * distance - arm.quaternion * forearm.position).normalized()
	forearm.quaternion = forearm.quaternion.slerp(Quaternion(wrist.normalized(), wrist_direction), blend)

func pose_ladder(rig: Node3D, position: Vector3, ladder: Array, delta: float) -> void:
	var weight := 1.0 - exp(-delta * 23.0)
	rig.position = rig.position.lerp(Vector3(0, 0.014, 0), weight)
	rig.rotation = rig.rotation.lerp(Vector3(0.13, 0, 0), weight)
	rig.get_node("Torso").rotation.y = 0.0
	rig.get_node("Head").rotation = Vector3(0.24, 0, 0)
	var base: Vector3 = ladder[0]
	var height := position.y - base.y
	var spacing := Arena.Forest.RUNG_SPACING
	for index in range(2):
		var left := index == 0
		var side := -1.0 if left else 1.0
		var lift := fposmod(height / spacing + float(index) * 0.5, 1.0)
		var hand_at := base + Vector3(side * 0.23, height + 1.30 + sin(lift * TAU) * spacing * 0.57, 0.04)
		hold_foregrip(rig, hand_at, weight, left)
		var leg := rig.get_node("LegLeft" if left else "LegRight") as Node3D
		var shin := leg.get_node("Shin") as Node3D
		var foot := shin.get_node("Foot") as Node3D
		var foot_at := rig.to_global(Vector3(side * 0.14, 0.18 + (1.0 - cos(lift * TAU)) * 0.16, -0.28))
		solve_leg(rig, leg, shin, foot, foot_at, weight)
		feet[index].clear()
