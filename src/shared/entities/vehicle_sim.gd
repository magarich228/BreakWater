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
const DROOP := 0.18
const GRAVITY := 15.5
const PROFILE := {height=HEIGHT,travel=DROOP,gravity=GRAVITY,spring=134.0,damping=12.8,
	speed=TOP_SPEED,reverse=5.2,friction=1.13,inertia=0.73}
# The horizontal footprint stays stable as the suspension pitches and rolls.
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

static func seat(quad: Dictionary, passenger: bool) -> Vector3:
	return quad.p + orientation(quad) * Vector3(0, -0.04, 0.49 if passenger else -0.06)

static func wheel_surface(p: Vector3, yaw: float) -> Vector3:
	var basis := Basis(Vector3.UP, yaw)
	var height := Vector4.ZERO
	for index in range(WHEELS.size()):
		var wheel: Vector3 = p + basis * WHEELS[index]
		height[index] = Arena.ground(wheel.x, wheel.z)
	var front := (height.x + height.z) * 0.5
	var rear := (height.y + height.w) * 0.5
	var left := (height.x + height.y) * 0.5
	var right := (height.z + height.w) * 0.5
	return Vector3((front + rear) * 0.5 + HEIGHT, atan2(front - rear, AXLE * 2.0),
		atan2(right - left, TRACK * 2.0))

static func ground_wheels(p: Vector3, yaw: float) -> float:
	return wheel_surface(p, yaw).x

static func step(quad: Dictionary, keys: int) -> float:
	var dt := Arena.TICK
	var throttle := float(bool(keys & 1)) - float(bool(keys & 2))
	var turn := float(bool(keys & 4)) - float(bool(keys & 8))
	var brake := bool(keys & Arena.JUMP)
	var p: Vector3 = quad.p
	var yaw: float = quad.yaw
	var heights := PackedFloat32Array()
	var basis := Basis(Vector3.UP,yaw)
	for offset: Vector3 in WHEELS:
		var wheel := p+basis*offset
		heights.append(Arena.ground(wheel.x,wheel.z))
	Drive.integrate(quad,WHEELS,heights,PROFILE,throttle,turn,brake,dt)
	var velocity: Vector2 = quad.velocity
	var turn_rate: float = quad.turn_rate
	yaw = wrapf(yaw+turn_rate*dt,-PI,PI)
	var forward3 := Arena.direction(yaw,0)
	var movement := Vector3(velocity.x, 0, velocity.y) * dt
	var clip := sweep(p, movement, yaw)
	var destination := p + movement
	var impact := 0.0
	var pitch_rate: float = quad.pitch_rate
	var roll_rate: float = quad.roll_rate
	if clip[0] < 1.0:
		var normal: Vector3 = clip[1]
		var planar_normal := Vector2(normal.x, normal.z).normalized()
		var lever: Vector3 = clip[2]
		impact = maxf(0.0, -velocity.dot(planar_normal))
		destination = p + movement * maxf(0.0, float(clip[0]) - 0.014 / maxf(movement.length(), 0.014))
		if impact > 0.0:
			var bounce := lerpf(0.03, 0.27, smoothstep(1.7, 11.0, impact))
			velocity = velocity.slide(planar_normal) * 0.82 + planar_normal * (impact * bounce)
			turn_rate += clampf(lever.cross(normal).y * impact * 0.28, -3.0, 3.0)
			pitch_rate -= clampf(lever.dot(forward3) * impact * 0.42, -3.5, 3.5)
			roll_rate += clampf(lever.dot(forward3.cross(Vector3.UP)) * impact * 0.46, -3.0, 3.0)
		var remaining := movement.slide(normal) * (1.0 - float(clip[0]))
		var slide := sweep(destination, remaining, yaw)
		destination += remaining * maxf(0.0, float(slide[0]) - 0.006 / maxf(remaining.length(), 0.006))

	var limit := Arena.bounds() - 0.81
	destination.x = clampf(destination.x, -limit, limit)
	destination.z = clampf(destination.z, -limit, limit)
	var surface := wheel_surface(destination, yaw)
	var air: float = quad.air
	destination.y = p.y + air*dt
	if destination.y < surface.x - 0.16:
		impact = maxf(impact,-air*0.65)
		destination.y = surface.x - 0.16
		air = maxf(air,-air*0.13)
	var pitch: float = quad.pitch
	var roll: float = quad.roll
	quad.p = destination
	quad.yaw = yaw
	quad.velocity = velocity
	var updated_forward := Arena.direction(yaw, 0.0)
	quad.speed = velocity.dot(Vector2(updated_forward.x, updated_forward.z))
	quad.air = air
	quad.pitch = clampf(pitch + pitch_rate * dt, -0.82, 0.82)
	quad.roll = clampf(roll + roll_rate * dt, -1.0, 1.0)
	quad.pitch_rate = clampf(pitch_rate, -7, 7)
	quad.roll_rate = clampf(roll_rate, -7, 7)
	quad.turn_rate = clampf(turn_rate, -5, 5)
	return impact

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
		if absf(at.y - previous) > 0.49 or Arena.body_blocked(at + Vector3.UP * 0.14, 0.93, 0.77):
			return false
		previous = at.y
	return true
