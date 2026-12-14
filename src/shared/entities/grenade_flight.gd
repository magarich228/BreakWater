extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const FUSE_TICKS := 138
const SMOKE_TICKS := 770
const FIRE_TICKS := 450
const RELEASE_TICKS := 11
const GESTURE_SECONDS := 0.47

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
		var impact_speed := maxf(0.0, -velocity_now.dot(normal))
		var tangent := velocity_now.slide(normal)
		if normal.y > 0.60 and impact_speed < 0.80:
			velocity_now = tangent.move_toward(Vector3.ZERO, 4.2 * dt)
		else:
			velocity_now = tangent * 0.80 + normal * impact_speed * (0.43 if normal.y > 0.60 else 0.52)
		start = contact + normal * 0.004
	grenade.p = start
	grenade.velocity = velocity_now
	return false
