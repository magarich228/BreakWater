extends RefCounted

# Forces and inertia are expressed per unit of mass so this can also drive
# other chassis profiles. The room and the predicting client share this code.
static func inverse_inertia(torque: Vector3, basis: Basis, inertia: Vector3) -> Vector3:
	return basis * ((basis.transposed() * torque) / inertia)

static func contact_impulse(velocity: Vector3, spin: Vector3, arm: Vector3,
		normal: Vector3, basis: Basis, inertia: Vector3, restitution: float) -> Vector3:
	var at := velocity + spin.cross(arm)
	var approach := at.dot(normal)
	if approach >= 0.0:
		return Vector3.ZERO
	var axis := arm.cross(normal)
	var mass := 1.0 + axis.dot(inverse_inertia(axis, basis, inertia))
	var normal_impulse := -(1.0 + restitution) * approach / mass
	var slip := at.slide(normal)
	if slip.length_squared() < 0.00001:
		return normal * normal_impulse
	var tangent := slip.normalized()
	var friction_axis := arm.cross(tangent)
	var friction_mass := 1.0 + friction_axis.dot(inverse_inertia(friction_axis, basis, inertia))
	return normal * normal_impulse - tangent * minf(slip.length() / friction_mass, normal_impulse * 0.58)

static func tire_force(velocity: Vector3, forward: Vector3, normal: Vector3, load: float,
		profile: Dictionary, throttle: float, brake: bool, rear: bool) -> Vector3:
	var side := forward.cross(normal).normalized()
	var along := velocity.dot(forward)
	var drive := -clampf(along * 2.4, -2.35, 2.35)
	if brake or throttle * along < -0.5:
		drive = -clampf(along * 14.0, -21.0, 21.0)
	elif throttle != 0.0:
		var target: float = throttle * (profile.speed if throttle > 0 else profile.reverse)
		drive = clampf((target - along) * 3.2, -11.0, 11.0)
	var cornering := 3.2 if brake and rear else 12.5
	var demand := (forward * drive - side * velocity.dot(side) * cornering) * 0.25
	return demand.limit_length(load * float(profile.friction))
