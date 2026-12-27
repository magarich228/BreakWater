extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Drive = preload("res://src/shared/entities/ground_drive.gd")
const MAX_HEALTH := 280
const HEIGHT := 0.53
const TOP_SPEED := 15.0
const BODY := AABB(Vector3(-0.67, -0.46, -1.05), Vector3(1.34, 1.21, 2.1))
const TRACK := 0.56
const AXLE := 0.72
const WHEEL_RADIUS := 0.31
const DROOP := 0.17
const BUMP := 0.16
const GRAVITY := 15.5
const PROFILE := {spring=155.0, damping=12.8, speed=TOP_SPEED, reverse=5.2, friction=1.30}
const INERTIA := Vector3(0.48, 0.60, 0.50)
const WHEEL_REST := -0.22
const SUBSTEPS := 2

# Chassis contacts include the fenders, underside, racks and handlebar.
# Their local offsets rotate with the vehicle, including during a rollover.
const CHASSIS := [
	Vector3(-0.49, -0.025, -0.73), Vector3(0.49, -0.025, -0.73),
	Vector3(-0.49, -0.025, 0.73), Vector3(0.49, -0.025, 0.73),
	Vector3(-0.52, 0.11, 0), Vector3(0.52, 0.11, 0),
	Vector3(-0.37, 0.24, 0.70), Vector3(0.37, 0.24, 0.70),
	Vector3(-0.35, 0.68, -0.43), Vector3(0.35, 0.68, -0.43),
	Vector3(0, 0.045, -0.88), Vector3(0, 0.035, 0.84),
]
const CONTACT_RADIUS := 0.18
const TIRE_SOLID_RADIUS := 0.30
const WALK_BODY := AABB(Vector3(-0.67, -0.44, -1.04), Vector3(1.34, 0.89, 2.08))
const BUMPERS := [Vector3(0, 0.15, 0), Vector3(0, 0.14, -0.61), Vector3(0, 0.14, 0.61)]
const WHEELS := [Vector3(-TRACK, 0, -AXLE), Vector3(-TRACK, 0, AXLE),
	Vector3(TRACK, 0, -AXLE), Vector3(TRACK, 0, AXLE)]

static func make(id: int, position: Vector3, yaw: float) -> Dictionary:
	return {id = id, spawn = position, p = position, yaw = yaw, start_yaw = yaw, speed = 0.0,
		velocity = Vector2.ZERO, air = 0.0, pitch = 0.0, roll = 0.0, steer = 0.0,
		turn_rate = 0.0, pitch_rate = 0.0, roll_rate = 0.0,
		hp = MAX_HEALTH, driver = 0, passenger = 0, wreck_until = 0}

static func orientation(quad: Dictionary) -> Basis:
	return Basis.from_euler(Vector3(quad.pitch, quad.yaw, quad.roll))

static func world_velocity(quad: Dictionary) -> Vector3:
	return Vector3(quad.velocity.x, quad.air, quad.velocity.y)

static func spin_velocity(quad: Dictionary) -> Vector3:
	return Vector3(quad.pitch_rate, quad.turn_rate, quad.roll_rate)

static func seat(quad: Dictionary, passenger: bool) -> Vector3:
	return quad.p + orientation(quad) * Vector3(0, -0.04, 0.49 if passenger else -0.06)

static func can_board(quad: Dictionary) -> bool:
	return quad.hp > 0 and orientation(quad).y.y > 0.60 and world_velocity(quad).length_squared() < 14.0

static func can_right(quad: Dictionary) -> bool:
	return (quad.hp > 0 and quad.driver == 0 and quad.passenger == 0 and orientation(quad).y.y < 0.42
		and world_velocity(quad).length_squared() < 0.65 and spin_velocity(quad).length_squared() < 1.0)

static func rider_hits_ground(quad: Dictionary, passenger: bool) -> bool:
	var basis := orientation(quad)
	if basis.y.y >= 0.44:
		return false
	var origin := seat(quad, passenger)
	for point: Vector3 in [Vector3(0,1.22,0), Vector3(-0.25,0.93,0), Vector3(0.25,0.93,0),
			Vector3(-0.20,0.55,-0.28), Vector3(0.20,0.55,-0.28)]:
		var at := origin + basis * point
		if at.y - 0.11 <= Arena.floor_height(at, at.y + 0.10, 0.06):
			return true
	return false

static func walker_box(basis: Basis, height: float) -> AABB:
	var radius := minf(Arena.ACTOR_RADIUS, height * 0.5)
	var half_segment := maxf(0.0, height * 0.5 - radius)
	var up := Vector3(basis.x.y, basis.y.y, basis.z.y).abs()
	var margin := Vector3.ONE * (radius + 0.012) + up * half_segment
	return AABB(WALK_BODY.position - margin, WALK_BODY.size + 2.0 * margin)

static func blocks_walker(quad: Dictionary, feet: Vector3, height: float) -> bool:
	var basis := orientation(quad)
	return walker_box(basis, height).has_point(basis.transposed() * (feet + Vector3.UP * height * 0.5 - Vector3(quad.p)))

# Sweep the actor capsule against the same vehicle pose on authority and
# prediction. Also separates a stationary actor if a slow quad moved into it.
static func block_walk(actor: Dictionary, previous: Vector3, quads: Dictionary) -> void:
	var position: Vector3 = actor.p
	var height := Arena.body_height(actor.stance)
	var middle := Vector3.UP * height * 0.5
	actor.vehicle_support = false
	for quad: Dictionary in quads.values():
		var origin: Vector3 = quad.p
		if position.distance_squared_to(origin) > 10.0:
			continue
		var basis := orientation(quad)
		var inverse := basis.transposed()
		var box := walker_box(basis, height)
		var from := inverse * (previous + middle - origin)
		var to := inverse * (position + middle - origin)
		var hit: Variant = box.intersects_segment(from, to) if from != to else null
		if box.has_point(from):
			if not box.has_point(to):
				continue
			# Embedded starts only happen when the vehicle moves into a walker.
			var exit := Vector3.INF
			var best := 2.6
			for axis: Vector3 in [-basis.x, basis.x, -basis.z, basis.z, Vector3.FORWARD, Vector3.BACK]:
				var direction := axis.slide(Vector3.UP).normalized()
				var outside := position + direction * 2.0
				var edge: Variant = box.intersects_segment(inverse * (outside + middle - origin), to)
				if edge == null:
					continue
				var candidate := origin + basis * Vector3(edge) - middle + direction * 0.018
				var delta := candidate - position
				if delta.length_squared() >= best or Arena.body_blocked(candidate, height):
					continue
				var start := position + middle * 0.66
				var finish := candidate + middle * 0.66
				if Arena.world_hit(start, finish).is_equal_approx(finish):
					exit = candidate
					best = delta.length_squared()
			if exit.is_finite():
				position = exit
				continue
		if hit == null:
			continue
		var normal := basis * box_normal(box, hit)
		var at := origin + basis * Vector3(hit) - middle
		if normal.y > 0.72 and position.y < previous.y:
			position.y = at.y + 0.002
			actor.v = 0.0
			actor.vehicle_support = true
		else:
			var side := normal.slide(Vector3.UP).normalized()
			if side == Vector3.ZERO:
				# Hitting the underside cancels upward movement.
				position = at + normal * 0.014
				actor.v = minf(float(actor.v), 0.0)
				continue
			var remainder := (position - at).slide(side)
			var stop := at + side * 0.014
			var slid := stop + remainder
			position = slid if not blocks_walker(quad, slid, height) and not Arena.body_blocked(slid, height) else stop
	actor.p = position

static func use_score(quad: Dictionary, feet: Vector3, eye: Vector3, forward: Vector3) -> float:
	var p: Vector3 = quad.p
	if feet.distance_squared_to(p) > 18.0:
		return INF
	var basis := orientation(quad)
	var start := basis.transposed() * (eye - p)
	var direction := basis.transposed() * forward
	var hit: Variant = BODY.grow(0.10).intersects_segment(start, start + direction * 3.65)
	if hit != null:
		var at: Vector3 = p + basis * Vector3(hit)
		if Arena.world_hit(eye, at).is_equal_approx(at):
			return eye.distance_to(at) * 0.35
	# At arm's reach allow relaxed aiming on the flanks, rear rack and seat.
	# Each point still needs a clear line from the player's eye.
	var best := INF
	for offset: Vector3 in [Vector3(0,0.27,0), Vector3(0,0.22,-0.83), Vector3(0,0.28,0.75),
			Vector3(-0.47,0.15,0), Vector3(0.47,0.15,0)]:
		var at := p + basis * offset
		var aim := at - eye
		var distance := aim.length()
		if distance <= 2.45 and aim.dot(forward) >= distance * 0.55:
			var score := 0.36 + distance * 0.35 + aim.cross(forward).length()
			if score < best and Arena.world_hit(eye, at).is_equal_approx(at):
				best = score
	return best

static func ground_wheels(p: Vector3, yaw: float) -> float:
	var basis := Basis(Vector3.UP, yaw)
	var height := 0.0
	for offset: Vector3 in WHEELS:
		var wheel := p + basis * offset
		height += Arena.ground(wheel.x, wheel.z)
	return height / WHEELS.size() + HEIGHT

static func surface_normal(at: Vector3) -> Vector3:
	const SAMPLE := 0.28
	var rise_x := Arena.ground(at.x + SAMPLE, at.z) - Arena.ground(at.x - SAMPLE, at.z)
	var rise_z := Arena.ground(at.x, at.z + SAMPLE) - Arena.ground(at.x, at.z - SAMPLE)
	return Vector3(-rise_x, 2.0 * SAMPLE, -rise_z).normalized()

# Positive travel compresses the suspension toward the chassis. It never
# generates grip on an unloaded wheel or if the machine lands on its roof.
static func suspension(p: Vector3, basis: Basis, wheel: Vector3) -> Vector4:
	var center := p + basis * (wheel + Vector3.UP * WHEEL_REST)
	var floor_y := Arena.ground(center.x, center.z)
	var normal := surface_normal(center)
	var travel := -DROOP - 1.0
	if normal.dot(basis.y) > 0.40:
		travel = ((floor_y - center.y) * normal.y + WHEEL_RADIUS) / normal.dot(basis.y)
		var lip := wheel_lip(center)
		if is_finite(lip) and basis.y.y > 0.52:
			var lift := (lip - center.y) / basis.y.y
			if lift > travel:
				travel = lift
				normal = Vector3.UP
	return Vector4(normal.x, normal.y, normal.z, travel)

# Use the round tire's height at the edge, so it starts lifting before the
# hub reaches the obstacle. Over-height walls still hit the hard tire contact.
static func wheel_lip(center: Vector3) -> float:
	var top := -INF
	for solid: AABB in Arena.obstacles(center, center, WHEEL_RADIUS):
		if solid.end.y > center.y + 0.10 or solid.end.y < center.y - WHEEL_RADIUS - DROOP:
			continue
		var dx := center.x - clampf(center.x, solid.position.x, solid.end.x)
		var dz := center.z - clampf(center.z, solid.position.z, solid.end.z)
		var reach := WHEEL_RADIUS * WHEEL_RADIUS - dx * dx - dz * dz
		if reach <= 0.0:
			continue
		var edge := Vector3(center.x - dx, center.y, center.z - dz)
		var height := Arena.floor_height(edge, solid.end.y + 0.014, 0.012)
		if height + 0.03 >= solid.end.y:
			top = maxf(top, height + sqrt(reach))
	return top

static func steering_angle(velocity: Vector3, basis: Basis) -> float:
	var speed := absf(velocity.dot(-basis.z))
	return lerpf(0.67, 0.145, smoothstep(2.0, 12.5, speed))

static func step(quad: Dictionary, keys: int) -> float:
	var dt := Arena.TICK / SUBSTEPS
	var p: Vector3 = quad.p
	var basis := orientation(quad)
	var velocity := world_velocity(quad)
	var spin := spin_velocity(quad)
	var steer := float(bool(keys & 4)) - float(bool(keys & 8))
	quad.steer = move_toward(float(quad.steer), steer, Arena.TICK * 5.3)
	var throttle := float(bool(keys & 1)) - float(bool(keys & 2))
	var brake := bool(keys & Arena.JUMP)
	var impact := 0.0
	for substep in SUBSTEPS:
		var acceleration := Vector3.DOWN * GRAVITY - velocity * 0.10
		var torque := Vector3.ZERO
		var springs := PackedVector4Array()
		for wheel: Vector3 in WHEELS:
			springs.append(suspension(p, basis, wheel))
		var supported := 0
		for index in WHEELS.size():
			var wheel: Vector3 = WHEELS[index]
			var sample := springs[index]
			if sample.w < -DROOP:
				continue
			var normal := Vector3(sample.x, sample.y, sample.z)
			var arm := basis * (wheel + Vector3.UP * (WHEEL_REST + minf(sample.w, BUMP))) - normal * WHEEL_RADIUS
			var local_velocity := velocity + spin.cross(arm)
			var spring: float = GRAVITY + sample.w * PROFILE.spring - local_velocity.dot(normal) * PROFILE.damping
			var opposite := springs[index ^ 2].w
			spring += (sample.w - maxf(opposite, -DROOP)) * 55.0
			var load := clampf(spring + maxf(sample.w - BUMP, 0.0) * 310.0, 0.0, 125.0) * 0.25
			supported += int(load > 0.15)
			var rear := wheel.z > 0.0
			var wheel_yaw := 0.0 if rear else float(quad.steer) * steering_angle(velocity, basis)
			var ahead := (basis * Vector3.FORWARD.rotated(Vector3.UP, wheel_yaw)).slide(normal).normalized()
			var tire := Drive.tire_force(local_velocity, ahead, normal, load, PROFILE, throttle, brake, rear)
			acceleration += normal * load + tire
			torque += arm.cross(normal * load) + (arm + basis.y * 0.15).cross(tire)
		velocity = (velocity + acceleration * dt).limit_length(36.0)
		spin += Drive.inverse_inertia(torque, basis, INERTIA) * dt
		var damping := Vector3(1.3, 0.62, 2.5) if supported >= 2 else Vector3.ONE * 0.45
		spin = (basis * (basis.transposed() * spin * (Vector3.ONE - damping * dt))).limit_length(14.0)
		var next := p + velocity * dt
		var rotation := spin.length() * dt
		var posed := basis.rotated(spin.normalized(), rotation).orthonormalized() if rotation > 0.00001 else basis
		var contacts := resolve_chassis(p, next, basis, posed, velocity, spin)
		p = contacts[0]
		velocity = contacts[1]
		spin = contacts[2]
		impact = maxf(impact, contacts[3])
		basis = posed
	quad.p = p
	set_orientation(quad, basis)
	quad.air = velocity.y
	quad.velocity = Vector2(velocity.x, velocity.z)
	quad.speed = velocity.dot(-basis.z)
	quad.pitch_rate = spin.x
	quad.turn_rate = spin.y
	quad.roll_rate = spin.z
	return impact

static func set_orientation(quad: Dictionary, basis: Basis) -> void:
	var angles := basis.get_euler()
	quad.pitch = angles.x
	quad.yaw = angles.y
	quad.roll = angles.z

static func resolve_chassis(previous: Vector3, next: Vector3, before: Basis, basis: Basis,
		velocity: Vector3, spin: Vector3) -> Array:
	var impact := 0.0
	for point: Vector3 in CHASSIS:
		var arm := basis * point
		var from := previous + before * point
		var center := next + arm
		var normal := Vector3.ZERO
		var push := 0.0
		if from.distance_squared_to(center) > 0.000001:
			var hit := Arena.solid_hit(from, center, CONTACT_RADIUS)
			if hit != center:
				normal = Arena.surface_normal(hit, center - from, CONTACT_RADIUS)
				push = maxf(0.0, (hit - center).dot(normal)) + 0.001
		var checked := center + normal * push
		var ground := Arena.ground(checked.x, checked.z)
		if checked.y - CONTACT_RADIUS < ground + 0.08:
			var slope := surface_normal(checked)
			var penetration := CONTACT_RADIUS - (checked.y - ground) * slope.y
			if penetration > push:
				normal = slope
				push = penetration
		if push <= 0.0:
			continue
		var approach := -(velocity + spin.cross(arm)).dot(normal)
		impact = maxf(impact, approach)
		var impulse := Drive.contact_impulse(velocity, spin, arm - normal * CONTACT_RADIUS,
			normal, basis, INERTIA, 0.15 if approach > 2.3 else 0.0)
		velocity += impulse
		spin = (spin + Drive.inverse_inertia((arm - normal * CONTACT_RADIUS).cross(impulse), basis, INERTIA)).limit_length(14.0)
		next += normal * minf(push * 0.82, 0.38)
	# Resolve hard tire contact against the closest feature of the obstacle.
	# In particular, a box corner pushes a tire both up and back.
	for wheel: Vector3 in WHEELS:
		var spring := suspension(next, basis, wheel)
		var center := next + basis * (wheel + Vector3.UP * (WHEEL_REST + clampf(spring.w, -DROOP, BUMP)))
		var contact := wheel_solid_contact(center)
		if contact.w <= 0.0:
			continue
		var normal := Vector3(contact.x, contact.y, contact.z)
		var arm := center - next - normal * TIRE_SOLID_RADIUS
		var approach := -(velocity + spin.cross(arm)).dot(normal)
		var impulse := Drive.contact_impulse(velocity, spin, arm, normal, basis, INERTIA, 0.04)
		next += normal * minf(contact.w * 0.72, 0.20)
		velocity += impulse
		spin = (spin + Drive.inverse_inertia(arm.cross(impulse), basis, INERTIA)).limit_length(14.0)
		impact = maxf(impact, approach)
	var edge := Arena.bounds() - 0.88
	for axis in [0, 2]:
		if absf(next[axis]) > edge:
			impact = maxf(impact, absf(velocity[axis]))
			next[axis] = clampf(next[axis], -edge, edge)
			velocity[axis] *= -0.18
	return [next, velocity, spin, impact]

static func wheel_solid_contact(center: Vector3) -> Vector4:
	var best := Vector4.ZERO
	var hulls := Arena.obstacle_hulls()
	for box: AABB in Arena.obstacles(center, center, TIRE_SOLID_RADIUS):
		if not box.grow(TIRE_SOLID_RADIUS).has_point(center):
			continue
		var normal := Vector3.ZERO
		var penetration := 0.0
		var hull: RefCounted = hulls.get(box)
		if hull != null:
			var face: Plane = hull.contact_plane(center, TIRE_SOLID_RADIUS)
			normal = face.normal
			penetration = -face.d
		else:
			var nearest := center.clamp(box.position, box.end)
			var delta := center - nearest
			var distance := delta.length()
			if distance > 0.00001:
				normal = delta / distance
				penetration = TIRE_SOLID_RADIUS - distance
			else:
				normal = box_normal(box, center)
				penetration = TIRE_SOLID_RADIUS + (box.get_support(normal) - center).dot(normal)
		if penetration > best.w:
			best = Vector4(normal.x, normal.y, normal.z, penetration)
	return best

static func sweep(p: Vector3, movement: Vector3, yaw: float) -> Array:
	var fraction := 1.0
	var normal := Vector3.ZERO
	var bumper := Vector3.ZERO
	if movement.length_squared() < 0.00000001:
		return [fraction, normal, bumper]
	var basis := Basis(Vector3.UP, yaw)
	for sample: Vector3 in BUMPERS:
		var offset := basis * sample
		var start := p + offset
		var contact := probe(start, movement, 0.51 if sample.z == 0.0 else 0.40, fraction)
		if contact.w < fraction:
			fraction = contact.w
			normal = Vector3(contact.x, 0, contact.z)
			bumper = offset
	var limit := Arena.bounds() - 0.80
	for axis in [0, 2]:
		var sign_axis := signf(movement[axis])
		if sign_axis == 0.0:
			continue
		var wall := (limit * sign_axis - p[axis]) / movement[axis]
		if wall < fraction:
			fraction = maxf(0.0, wall)
			normal = Vector3.ZERO
			normal[axis] = -sign_axis
			bumper = Vector3.ZERO
	return [fraction, normal, bumper]

static func probe(from: Vector3, movement: Vector3, radius: float, fraction: float) -> Vector4:
	var best := Vector4(0, 0, 0, fraction)
	var hulls := Arena.obstacle_hulls()
	for solid: AABB in Arena.obstacles(from, from + movement * fraction, radius):
		var box := solid.grow(radius)
		var end := from + movement * best.w
		var hit: Variant = from if box.has_point(from) else box.intersects_segment(from, end)
		if hit == null:
			continue
		var hull: RefCounted = hulls.get(solid)
		var normal := Vector3.ZERO
		if hull != null:
			hit = hull.intersect(from, end, radius)
			if hit == null:
				continue
			normal = hull.contact_plane(hit, radius).normal
		else:
			normal = box_normal(box, hit)
		var side := normal.slide(Vector3.UP).normalized()
		if side.dot(movement) < -0.00001:
			var at := maxf(0.0, (Vector3(hit) - from).dot(movement) / movement.length_squared())
			best = Vector4(side.x, 0, side.z, at)
	return best

static func box_normal(box: AABB, point: Vector3) -> Vector3:
	var normal := Vector3.ZERO
	var distance := INF
	for axis in [0, 1, 2]:
		for side in [-1, 1]:
			var face: float = box.position[axis] if side < 0 else box.end[axis]
			var separation := absf(point[axis] - face)
			if separation < distance:
				distance = separation
				normal = Vector3.ZERO
				normal[axis] = side
	return normal

static func route_clear(from: Vector3, to: Vector3) -> bool:
	var flat := (to - from).slide(Vector3.UP)
	var steps := maxi(1, ceili(flat.length() / 0.75))
	var previous := Arena.ground(from.x, from.z)
	for index in range(steps + 1):
		var at := from + flat * (float(index) / steps)
		at.y = Arena.ground(at.x, at.z)
		if absf(at.y - previous) > 0.40 or Arena.body_blocked(at + Vector3.UP * 0.14, 0.93, 0.77):
			return false
		previous = at.y
	return true
