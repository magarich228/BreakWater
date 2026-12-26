extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const FUSE_TICKS := 138
const SMOKE_TICKS := 770
const FIRE_TICKS := 450
const RELEASE_TICKS := 11
const GESTURE_SECONDS := 0.47
const FLOOR_BOUNCE := 0.42
const WALL_BOUNCE := 0.32
const REST_SPEED := 1.05

static func fuse_ticks(weapon: int) -> int:
	match weapon:
		Equipment.SMOKE: return 84
		Equipment.FLASH: return 98
	return FUSE_TICKS

static func velocity(yaw: float, pitch: float, movement: Vector2, weapon: int = Equipment.FRAG, short: bool = false, medium: bool = false, vertical: float = 0.0) -> Vector3:
	var speed := 26.0
	var lift := 6.5
	if weapon == Equipment.SMOKE:
		speed = 21.5
		lift = 5.5
	elif weapon == Equipment.MOLOTOV:
		speed = 26.8
		lift = 6.2
	elif weapon == Equipment.FLASH:
		speed = 24.0
		lift = 5.2
	if weapon in Equipment.HAND_GRENADES:
		# A small angular correction fades at vertical aim. No fixed upward kick.
		var strength := 0.65 if medium else (0.30 if short else 1.0)
		var tilt := deg_to_rad(5.0)*(1.0-absf(pitch)/(PI*0.5))
		return Arena.direction(yaw,pitch+tilt)*speed*strength + Vector3(movement.x,clampf(vertical,-5,6),movement.y)*0.95
	if medium:
		speed *= 0.65
		lift *= 0.72
	elif short:
		speed *= 0.32
		lift *= 0.37
	return Arena.direction(yaw, pitch) * speed + Vector3.UP * lift + Vector3(movement.x, clampf(vertical, -5.0, 6.0), movement.y) * 0.95

static func launch(eye: Vector3, yaw: float, pitch: float) -> Vector3:
	var hand := eye + Arena.direction(yaw, pitch) * 0.37
	return Arena.world_hit(eye, hand, Arena.GRENADE_RADIUS).move_toward(eye, 0.023)

static func step(grenade: Dictionary, dt: float, shatters: bool) -> bool:
	if grenade.get("resting", false):
		return false
	var start: Vector3 = grenade.p
	var velocity_now: Vector3 = grenade.velocity + Vector3.DOWN * Arena.GRAVITY * dt
	var remaining := dt
	for bounce in range(3):
		var destination := start + velocity_now * remaining
		var contact := Arena.world_hit(start, destination, Arena.GRENADE_RADIUS)
		if contact.is_equal_approx(destination):
			start = destination
			break
		if shatters:
			grenade.p = contact
			return true
		remaining *= 1.0 - clampf(start.distance_to(contact) / maxf(start.distance_to(destination), 0.0001), 0.0, 1.0)
		var normal := Arena.surface_normal(contact, velocity_now, Arena.GRENADE_RADIUS)
		var floor_contact := normal.y > 0.70
		var restitution := FLOOR_BOUNCE if floor_contact else WALL_BOUNCE
		var normal_speed := velocity_now.dot(normal)
		# Lose energy along the surface as well as across it. Keep the
		# unspent part of the tick so glancing throws still round corners.
		velocity_now = (velocity_now - 2.0 * minf(normal_speed, 0.0) * normal) * restitution
		start = contact + normal * 0.012
		if floor_contact and velocity_now.length_squared() < REST_SPEED * REST_SPEED:
			velocity_now = Vector3.ZERO
			grenade.resting = true
			break
	grenade.p = start
	grenade.velocity = velocity_now
	return false
