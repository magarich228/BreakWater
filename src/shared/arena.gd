extends RefCounted

const Layout = preload("res://src/shared/maps/construction_layout.gd")
const Forest = preload("res://src/shared/maps/forest_layout.gd")
const Trench = preload("res://src/shared/maps/trench_layout.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const Hull = preload("res://src/shared/maps/map_hull.gd")
const DISTRICT := 3
const District = preload("res://src/shared/maps/district_layout.gd")
const TRENCH_MAP := 2
const MAP_NAMES := ["Недострой", "Сосновый рубеж", "Серая линия", "Микрорайон"]
const LOBBY_PROTOCOL := 888
const INPUT_BYTES := 14
const MAX_ACTORS := 32
const MAX_BOTS := MAX_ACTORS - 1
const SPAWN_AUTO := -2
const SPAWN_BASE := -1
const TICK := 1.0 / 60.0
const ACTOR_RADIUS := 0.28
const STEP_HEIGHT := 0.25
const MAX_SLOPE_DEGREES := 45.0
const FALL_KNOCK_SPEED := 13.8
const STANDING_HEIGHT := 1.76
const CROUCH_HEIGHT := 1.17
const FLOOR_EPSILON := 0.027
const GET_UP_TICKS := 96
const DOWN_REST_TICKS := 60
const DOWN_SETTLE_TICKS := 14
const DOWN_SUPPORT_RADIUS := 0.045
const DOWN_TORSO_HEIGHT := 0.35
const DOWN_COLLISION_HEIGHT := DOWN_TORSO_HEIGHT * 2.0
const SETTLE_START := 12
const GET_UP_MOVE_TICKS := 27
const SPRINT_RAISE_TICKS := 9
const WALK_SPEED := 4.25
const SPRINT_SPEED := 6.25
const SIDE_SPRINT_SPEED := 5.2
const GRENADE_RADIUS := 0.105
const GRAVITY := 13.5
const JUMP_SPEED := 5.65
const RUN := 16
const CROUCH := 32
const PRONE := 64
const JUMP := 128
const FIRE := 256
const RELOAD := 512
const SIDEARM := 1024
const GRENADE := 2048
const AIM := 4096
const LEAN_LEFT := 8192
const LEAN_RIGHT := 16384
const LAUNCHER := 32768
const KNIFE := 65536
const LIMIT := Layout.LIMIT
const Maps = preload("res://src/shared/maps/map_index.gd")
const TUCK_LIFT := 0.41
const TURRET_PIVOT := 1.23
const LADDER_HANG := 0.44
const LADDER_LANDING := 0.69
const LADDER_SPEED := 1.9
static var map_id := 0
static func select_map(id: int) -> void:
	Maps.ensure(id)
	map_id = id

static func bounds() -> float:
	if map_id == TRENCH_MAP:
		return Trench.LIMIT
	if map_id == DISTRICT:
		return District.LIMIT
	return Forest.LIMIT if map_id == 1 else Layout.LIMIT

static func flags() -> Array:
	if map_id == TRENCH_MAP:
		return Trench.FLAGS
	if map_id == DISTRICT:
		return District.FLAGS
	return Forest.FLAGS if map_id == 1 else Layout.FLAGS

static func base_spawn(team: int) -> Vector3:
	return Maps.bases[map_id][team]

static func obstacles(from: Vector3, to: Vector3, margin: float = 0.32) -> Array:
	if map_id == DISTRICT:
		return District.nearby(from,to,margin)
	return Forest.boxes_between(Maps.grids[map_id], from, to, margin)

static func obstacle_hulls() -> Dictionary[AABB, Hull]:
	if map_id == TRENCH_MAP:
		return Trench.hulls
	if map_id == DISTRICT:
		return District.hulls
	return Forest.hulls if map_id == 1 else Layout.hulls

static func gun_mounts() -> Array:
	if map_id == TRENCH_MAP:
		return Trench.mounts
	return Forest.mounts if map_id == 1 else []

static func gun_heading(index: int) -> float:
	# Trench emplacements are installed in pairs facing opposite approaches.
	return PI if map_id == TRENCH_MAP and index % 2 == 1 else 0.0

static func clamp_gun_look(index: int, yaw: float, pitch: float) -> Vector2:
	if map_id != TRENCH_MAP:
		return Vector2(yaw, pitch)
	var heading := gun_heading(index)
	return Vector2(wrapf(heading + clampf(angle_difference(heading, yaw), -0.56, 0.56), -PI, PI),
		clampf(pitch, -0.24, 0.30))

static func eye(stance: int) -> float:
	return [1.65, 1.04, 0.48][stance]

static func actor_eye(actor: Dictionary) -> float:
	var mount: int = actor.get("mount", 0)
	return 1.13 if mount > 0 else (1.53 if mount < 0 else eye(actor.stance))

static func direction(yaw: float, pitch: float) -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

static func ground(x: float, z: float) -> float:
	return Maps.ground(map_id,x,z)

static func clear_camera_ground(at: Vector3) -> Vector3:
	# Include the near plane around the camera, not just its origin.
	var minimum := ground(at.x, at.z)
	for side: int in [-1, 1]:
		for end: int in [-1, 1]:
			minimum = maxf(minimum, ground(at.x + side * 0.11, at.z + end * 0.11))
	at.y = maxf(at.y, minimum + 0.13)
	return at

static func over_box(point: Vector3, box: AABB, margin: float) -> bool:
	return (point.x > box.position.x - margin and point.x < box.end.x + margin
		and point.z > box.position.z - margin and point.z < box.end.z + margin)

static func floor_height(point: Vector3, limit: float, margin: float = ACTOR_RADIUS) -> float:
	var support := ground(point.x, point.z)
	var hulls := obstacle_hulls()
	for box: AABB in obstacles(point, point, margin):
		if box.end.y <= support or box.position.y >= limit or not over_box(point, box, margin):
			continue
		var hull: Hull = hulls.get(box)
		if hull != null:
			if hull.trunk:
				continue
			var top := Vector3(point.x, box.end.y + 0.01, point.z)
			var hit: Variant = hull.intersect(top, Vector3(point.x, support, point.z), 0.0, margin)
			if hit != null and hit.y <= limit and hull.contact_plane(hit,0.0).normal.y >= 0.7071:
				support = maxf(support, hit.y)
		elif box.end.y <= limit:
			support = box.end.y
	return support

static func grounded_at(point: Vector3, vertical: float) -> bool:
	return vertical <= 0.04 and has_foot_support(point, ACTOR_RADIUS)

static func has_foot_support(point: Vector3, radius: float) -> bool:
	if point.y <= floor_height(point, point.y + FLOOR_EPSILON, radius) + FLOOR_EPSILON:
		return true
	if map_id != 1:
		return false
	# Rock descent can stop the feet on a steep face that floor_height
	# deliberately excludes from walkable slopes. Allow jumping off it.
	var below := point - Vector3.UP * FLOOR_EPSILON
	return not clip_rock_descent(point + Vector3.UP * 0.006, below, radius).is_equal_approx(below)

static func body_height(stance: int) -> float:
	return [STANDING_HEIGHT, CROUCH_HEIGHT, 0.59][stance]

static func body_blocked(point: Vector3, height: float, radius: float = ACTOR_RADIUS) -> bool:
	var hulls := obstacle_hulls()
	for box: AABB in obstacles(point, point, radius):
		if (box.end.y > point.y + FLOOR_EPSILON and box.position.y < point.y + height - 0.015
				and over_box(point, box, radius)):
			var hull: Hull = hulls.get(box)
			if hull == null or hull.intersect(point + Vector3.UP * FLOOR_EPSILON,
					point + Vector3.UP * (height - 0.015), 0.0, radius) != null:
				return true
	return false

static func trapping_rocks(point: Vector3, height: float, radius := ACTOR_RADIUS) -> Array[AABB]:
	var rocks: Array[AABB] = []
	if map_id != 1:
		return rocks
	var hulls := obstacle_hulls()
	for box: AABB in obstacles(point, point, radius):
		var hull: Hull = hulls.get(box)
		if hull != null and hull.rock and hull.intersect(point + Vector3.UP * FLOOR_EPSILON,
				point + Vector3.UP * height, 0.0, radius) != null:
			rocks.append(box)
	return rocks

static func rock_exit(point: Vector3, rocks: Array[AABB], height: float) -> Vector3:
	# Leave the containing rock only. Never cross a nearby wall or move to another storey.
	var hulls := obstacle_hulls()
	for ring in range(1, 23):
		var distance := ring * 0.18
		for sector in 16:
			var candidate := point + Vector3.RIGHT.rotated(Vector3.UP, sector * TAU / 16.0) * distance
			if maxf(absf(candidate.x), absf(candidate.z)) > bounds() - ACTOR_RADIUS:
				continue
			candidate.y = floor_height(candidate, point.y + STEP_HEIGHT + FLOOR_EPSILON)
			if candidate.y > point.y + STEP_HEIGHT or candidate.y < point.y - 0.9 or body_blocked(candidate, height):
				continue
			var start := point + Vector3.UP * 0.32
			var end := candidate + Vector3.UP * 0.32
			var blocked := false
			for box: AABB in obstacles(start, end):
				if box in rocks or box.grow(0.10).intersects_segment(start, end) == null:
					continue
				var hull: Hull = hulls.get(box)
				if hull == null or hull.intersect(start, end, 0.10) != null:
					blocked = true
					break
			if not blocked:
				return candidate
	return Vector3.INF

static func clip_rock_descent(from: Vector3, to: Vector3, radius: float) -> Vector3:
	if map_id != 1:
		return to
	var hulls := obstacle_hulls()
	var limit := to
	for box: AABB in obstacles(from, to, radius):
		var hull: Hull = hulls.get(box)
		if hull == null or not hull.rock:
			continue
		var contact: Variant = hull.intersect(from, limit, 0.0, radius)
		if contact != null:
			limit = contact
	return limit

static func horizontal_step(from: Vector3, candidate: Vector3, can_step: bool, height: float) -> Vector3:
	var terrain := ground(candidate.x,candidate.z)
	if terrain > from.y + 0.0001:
		var advance := from.distance_to(candidate)
		if not can_step or terrain-from.y > advance*tan(deg_to_rad(MAX_SLOPE_DEGREES))+0.0001:
			return from
		# Reject diagonal zig-zags on a face whose steepest gradient is too high.
		var dx := ground(candidate.x+0.04,candidate.z)-ground(candidate.x-0.04,candidate.z)
		var dz := ground(candidate.x,candidate.z+0.04)-ground(candidate.x,candidate.z-0.04)
		if Vector2(dx,dz).length() > 0.08*tan(deg_to_rad(MAX_SLOPE_DEGREES))+0.0001:
			return from
	if can_step:
		var support := floor_height(candidate, from.y + STEP_HEIGHT + FLOOR_EPSILON)
		if support <= from.y + STEP_HEIGHT + FLOOR_EPSILON:
			candidate.y = maxf(from.y, support)
	return from if body_blocked(candidate, height) else candidate

static func ceiling_height(point: Vector3, before_top: float, after_top: float) -> float:
	var ceiling := after_top
	var hulls := obstacle_hulls()
	for box: AABB in obstacles(point, point):
		if box.end.y < before_top or box.position.y >= ceiling or not over_box(point, box, ACTOR_RADIUS):
			continue
		var hull: Hull = hulls.get(box)
		if hull != null:
			var underside := Vector3(point.x, box.position.y - 0.01, point.z)
			var hit: Variant = hull.intersect(underside, Vector3(point.x, ceiling, point.z), 0.0, ACTOR_RADIUS)
			if hit != null and hit.y >= before_top - FLOOR_EPSILON:
				ceiling = minf(ceiling, hit.y)
		elif box.position.y >= before_top - FLOOR_EPSILON:
			ceiling = box.position.y
	return ceiling

static func knock_origin(point: Vector3, stance: int) -> Vector3:
	var lift: float = [0.83, 0.34, 0.0][stance]
	var top := point.y + DOWN_COLLISION_HEIGHT
	var available := ceiling_height(point, top, top + lift) - top
	return point + Vector3.UP * clampf(available, 0.0, lift)

static func sight_position(state: Dictionary, yaw: float) -> Vector3:
	if state.get("mount", 0) < 0:
		return turret_eye(state.p, yaw, state.pitch)
	var center: Vector3 = state.p + Vector3.UP * actor_eye(state)
	return center + Vector3.RIGHT.rotated(Vector3.UP, yaw) * float(state.lean) * 0.43

static func turret_eye(at: Vector3, yaw: float, pitch: float) -> Vector3:
	var mount := Basis.from_euler(Vector3(pitch, yaw, 0))
	return at + Vector3.UP * TURRET_PIVOT + mount * Vector3(0, 0.37, 0.29)

static func turret_operator(at: Vector3, yaw: float) -> Vector3:
	return at + Vector3.BACK.rotated(Vector3.UP, yaw) * 0.49

static func weapon_rest(aimed: bool) -> Vector3:
	return Vector3(0.0, -0.075, -0.39) if aimed else Vector3(0.21, -0.22, -0.39)

static func world_hit(from: Vector3, to: Vector3, radius: float = 0.0) -> Vector3:
	var closest := solid_hit(from, to, radius)
	if map_id == DISTRICT and minf(from.y,closest.y)>radius:
		return closest
	var steps := maxi(1, ceili(from.distance_to(closest) * 1.5))
	var above := from
	for index in range(1, steps + 1):
		var point := from.lerp(closest, float(index) / steps)
		if point.y <= ground(point.x, point.z) + radius:
			for iteration in range(5):
				var midpoint := above.lerp(point, 0.5)
				if midpoint.y > ground(midpoint.x, midpoint.z) + radius:
					above = midpoint
				else:
					point = midpoint
			return point
		above = point
	return closest

static func solid_hit(from: Vector3, to: Vector3, radius: float = 0.0) -> Vector3:
	if map_id == DISTRICT and radius <= 0.15:
		return District.trace(from,to,radius)
	var closest := to
	var hulls := obstacle_hulls()
	for box: AABB in obstacles(from, to, radius):
		var shape := box.grow(radius) if radius > 0 else box
		var hit: Variant = shape.intersects_segment(from, closest)
		if hit != null:
			var hull: Hull = hulls.get(box)
			if hull != null:
				hit = hull.intersect(from, closest, radius)
		if hit != null:
			closest = hit
	return closest

static func surface_normal(at: Vector3, travel: Vector3, radius: float = 0.0) -> Vector3:
	var best := -travel.normalized()
	var nearest := 0.035
	var hulls := obstacle_hulls()
	for solid: AABB in obstacles(at, at, radius + 0.035):
		var box := solid.grow(radius) if radius > 0 else solid
		if not box.grow(0.035).has_point(at):
			continue
		var hull: Hull = hulls.get(solid)
		if hull != null:
			var face := hull.contact_plane(at, radius)
			if absf(face.d) < nearest and face.normal.dot(travel) < 0.0:
				nearest = absf(face.d)
				best = face.normal
			continue
		for axis in range(3):
			for sign_axis in [-1, 1]:
				var edge: float = box.position[axis] if sign_axis < 0 else box.end[axis]
				var distance: float = absf(at[axis] - edge)
				if distance < nearest and travel[axis] * sign_axis < 0.0:
					nearest = distance
					best = Vector3.ZERO
					best[axis] = sign_axis
	if absf(at.y - ground(at.x, at.z) - radius) < nearest:
		best = Vector3(ground(at.x - 0.12, at.z) - ground(at.x + 0.12, at.z), 0.24,
			ground(at.x, at.z - 0.12) - ground(at.x, at.z + 0.12)).normalized()
	return best

static func move(state: Dictionary, keys: int, yaw: float, broken := PackedByteArray()) -> void:
	var p: Vector3 = state.p
	var knocked: bool = state.down > 0
	var recovering: bool = state.recover > 0
	if not knocked and not recovering and move_ladder(state, keys, yaw):
		return
	state.ladder = 0
	if map_id == 1 and not knocked:
		var rocks := trapping_rocks(p, body_height(state.stance))
		if not rocks.is_empty():
			var exit := rock_exit(p, rocks, body_height(state.stance))
			if exit.is_finite():
				state.p = exit
				state.v = 0.0
				state.planar = Vector2.ZERO
				state.drift = Vector2.ZERO
				state.air_tuck = false
				return
	var support_radius := DOWN_SUPPORT_RADIUS if knocked else ACTOR_RADIUS
	var grounded: bool = state.v <= 0.04 and (state.get("vehicle_support", false) or has_foot_support(p, support_radius))
	var stance := 0
	if keys & CROUCH:
		stance = 1
	elif keys & PRONE:
		stance = 2
	if knocked:
		keys = 0
		stance = 2
	elif recovering:
		state.recover -= 1
		keys = keys & 15 if state.recover < GET_UP_MOVE_TICKS else 0
		stance = 2 if state.recover > GET_UP_TICKS * 0.55 or body_blocked(p, CROUCH_HEIGHT) else 1
	var jumping := grounded and not knocked and not recovering and stance != 2 and bool(keys & JUMP)
	var tucked: bool = state.get("air_tuck", false)
	if knocked or recovering or grounded:
		tucked = false
	if not knocked and not recovering:
		if stance == 1 and not tucked and (jumping or not grounded):
			var top := p.y + body_height(1)
			var lift := ceiling_height(p, top, top + TUCK_LIFT) - top
			if lift >= TUCK_LIFT - FLOOR_EPSILON and not body_blocked(p + Vector3.UP * lift, body_height(1)):
				p.y += lift
				tucked = true
		elif stance == 0 and tucked:
			var extended := p - Vector3.UP * TUCK_LIFT
			var support := floor_height(p, p.y + FLOOR_EPSILON)
			extended.y = maxf(extended.y, support)
			if body_blocked(extended, body_height(0)):
				stance = 1
			else:
				p = extended
				tucked = false
	if stance < state.stance and body_blocked(p, body_height(stance)):
		stance = state.stance
	state.stance = stance

	var axes := Vector2(float(bool(keys & 8)) - float(bool(keys & 4)),
		float(bool(keys & 2)) - float(bool(keys & 1)))
	var direction_3d := Vector3(axes.x, 0, axes.y).normalized().rotated(Vector3.UP, yaw)
	state.sprint = (stance == 0 and bool(keys & RUN) and axes.y <= 0.0 and axes != Vector2.ZERO
		and (keys & GRENADE) == 0
		and (state.weapon == Equipment.KNIFE or (keys & (FIRE | AIM)) == 0 or bool(state.reload) or bool(keys & RELOAD)))
	state.raise_ticks = SPRINT_RAISE_TICKS if state.sprint and state.weapon != Equipment.KNIFE else maxi(0, state.raise_ticks - 1)
	var speed: float = [WALK_SPEED, 2.45, 1.15][stance]
	if tucked:
		speed = WALK_SPEED
	if state.sprint:
		speed = SPRINT_SPEED if axes.y < 0.0 else SIDE_SPRINT_SPEED
	speed *= Equipment.movement_scale(state.weapon)
	if recovering:
		speed = lerpf(0.35, 1.65, 1.0 - clampf(float(state.recover) / GET_UP_MOVE_TICKS, 0.0, 1.0))

	var drift: Vector2 = state.drift
	var vertical: float = state.v
	var requested := Vector2(direction_3d.x, direction_3d.z) * speed
	var planar: Vector2 = state.planar
	planar = requested if grounded or jumping or knocked else planar.lerp(requested, 0.58)
	if jumping:
		vertical = JUMP_SPEED
	drift = drift.move_toward(Vector2.ZERO, (10.4 if grounded else 1.85) * TICK)
	var next_v := vertical - GRAVITY * TICK
	var can_step := grounded and not jumping and not knocked
	var height := DOWN_COLLISION_HEIGHT if knocked else body_height(stance)
	var border := bounds()
	var requested_x := clampf(p.x + (planar.x + drift.x) * TICK, -border, border)
	var next := horizontal_step(p, Vector3(requested_x, p.y, p.z), can_step, height)
	if map_id == DISTRICT and District.blocked(next,height,broken):
		next = p
	if not is_equal_approx(requested_x, next.x):
		planar.x = 0.0
		drift.x = 0.0
	var requested_z := clampf(p.z + (planar.y + drift.y) * TICK, -border, border)
	var before_z := next
	next = horizontal_step(next, Vector3(next.x, next.y, requested_z), can_step, height)
	if map_id == DISTRICT and District.blocked(next,height,broken):
		next = before_z
	if not is_equal_approx(requested_z, next.z):
		planar.y = 0.0
		drift.y = 0.0
	var floor_y := floor_height(next, next.y + FLOOR_EPSILON, support_radius)
	var proposed_y := next.y + (vertical + next_v) * 0.5 * TICK
	var on_floor := false
	if proposed_y > next.y:
		var ceiling := ceiling_height(next, next.y + height, proposed_y + height)
		if ceiling < proposed_y + height:
			proposed_y = maxf(next.y, ceiling - height)
			next_v = 0.0
	elif (can_step and next.y - floor_y <= STEP_HEIGHT) or proposed_y <= floor_y + FLOOR_EPSILON:
		proposed_y = floor_y
		next_v = 0.0
		on_floor = true
	if proposed_y < next.y and map_id == 1:
		var foot := Vector3(next.x, proposed_y, next.z)
		var contact := clip_rock_descent(next, foot, support_radius)
		if not contact.is_equal_approx(foot):
			proposed_y = contact.y
			next_v = 0.0
			on_floor = true
	next.y = proposed_y
	state.p = next
	state.planar = planar
	state.drift = drift
	state.v = next_v
	state.air_tuck = tucked and not on_floor
	if knocked:
		var stationary := next.distance_squared_to(p) < 0.00000001 and drift.length_squared() < 0.000001 and is_zero_approx(next_v)
		update_rest(state, on_floor and stationary, not body_blocked(next, body_height(2)))
	var desired := float(bool(keys & LEAN_RIGHT)) - float(bool(keys & LEAN_LEFT))
	if stance == 2:
		desired = 0.0
	var center := next + Vector3.UP * eye(stance)
	var lean_probe := center + Vector3.RIGHT.rotated(Vector3.UP, yaw) * desired * 0.50
	if desired != 0.0 and not world_hit(center, lean_probe).is_equal_approx(lean_probe):
		state.lean = 0.0
	else:
		state.lean = move_toward(state.lean, desired, TICK * 8.0)

static func ladder_at(position: Vector3, top: bool) -> int:
	if map_id != 1:
		return 0
	for index in range(Forest.ladders.size()):
		var ladder: Array = Forest.ladders[index]
		var center: Vector3 = ladder[1] - Vector3.BACK * LADDER_LANDING if top else ladder[0] + Vector3.BACK * LADDER_HANG
		if absf(position.x - center.x) <= 0.46 and absf(position.y - center.y) <= 0.42 \
				and absf(position.z - center.z) <= (0.32 if top else 0.53):
			return index + 1
	return 0

static func move_ladder(state: Dictionary, keys: int, yaw: float) -> bool:
	if map_id != 1:
		return false
	var at: Vector3 = state.p
	var id: int = state.get("ladder", 0)
	if keys & JUMP and id > 0:
		state.ladder = 0
		state.v = 1.55
		state.drift = Vector2(0, 3.35)
		return false
	if id == 0:
		if keys & (JUMP | CROUCH | PRONE) or absf(wrapf(yaw, -PI, PI)) > 0.92:
			return false
		if keys & 1:
			id = ladder_at(at, false)
		elif keys & 2:
			id = ladder_at(at, true)
		if id == 0:
			return false
	var ladder: Array = Forest.ladders[id - 1]
	var base: Vector3 = ladder[0]
	var top: Vector3 = ladder[1]
	var height := top.y - base.y
	var hang := top.z + LADDER_HANG
	var transfer := LADDER_HANG + LADDER_LANDING
	var progress := clampf(at.y - base.y, 0.0, height)
	if at.y >= top.y - 0.011 and at.z < hang:
		progress = height + clampf(hang - at.z, 0.0, transfer)
	var drive := float(bool(keys & 1)) - float(bool(keys & 2))
	progress = clampf(progress + drive * LADDER_SPEED * TICK, 0.0, height + transfer)
	var target_y := base.y + minf(progress, height)
	var target_z := hang - maxf(0.0, progress - height)
	var next := Vector3(move_toward(at.x, top.x, 5.2 * TICK), target_y, move_toward(at.z, target_z, 5.2 * TICK))
	# Finish centering before a full vertical step at the foot.
	if progress < 0.32 and absf(next.z - hang) > 0.16:
		next.y = move_toward(at.y, base.y, LADDER_SPEED * TICK)
	var done := (progress <= 0.0 and drive < 0.0) or (progress >= height + transfer and drive > 0.0)
	if done and progress <= 0.0:
		next.y = ground(next.x, next.z)
	state.ladder = 0 if done else id
	state.p = next
	state.v = 0.0 if done else (next.y - at.y) / TICK
	state.drift = Vector2.ZERO
	state.planar = Vector2.ZERO
	state.air_tuck = false
	state.stance = 0
	state.lean = 0.0
	state.sprint = false
	state.raise_ticks = SPRINT_RAISE_TICKS
	return true

static func update_rest(state: Dictionary, motionless: bool, can_rise: bool) -> void:
	state.down = maxi(1, state.down - 1)
	if motionless:
		state.quiet_ticks = mini(DOWN_SETTLE_TICKS + DOWN_REST_TICKS, state.quiet_ticks + 1)
	else:
		state.quiet_ticks = 0
	if state.get("hp", 100) <= 0 or state.down != 1 or state.quiet_ticks < DOWN_SETTLE_TICKS + DOWN_REST_TICKS:
		return
	if can_rise:
		state.down = 0
		state.recover = GET_UP_TICKS
	else:
		# A narrow support probe can settle beside a stair riser while the wider
		# body still overlaps it. Clear that overlap on this floor without stepping up.
		var at: Vector3 = state.p
		for distance: float in [0.12, 0.22, 0.34]:
			for angle in range(8):
				var probe := at + Vector3.RIGHT.rotated(Vector3.UP, angle * PI * 0.25) * distance
				probe.y = floor_height(probe, at.y + FLOOR_EPSILON, DOWN_SUPPORT_RADIUS)
				if absf(probe.y - at.y) > 0.10 or body_blocked(probe, body_height(2)):
					continue
				state.p = probe
				state.quiet_ticks = 0
				return
