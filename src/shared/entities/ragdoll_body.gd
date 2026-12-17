extends RigidBody3D

# Constrain the energy a collision or a joint correction can carry into the next tick.
const MAX_SPEED := 14.0
const MAX_SPIN := 3.95

var waiting_for_clearance := false
var wave_delay := -1.0
var wave_velocity := Vector3.ZERO
var wave_contact := Vector3.ZERO
var wave_rotation := Vector3.ZERO
var blast_free_time := 0.0
var touching_world := false
var contact_resistance := 0.0

func queue_wave(delay: float, velocity: Vector3, contact: Vector3, rotation: Vector3) -> void:
	wave_delay = delay
	wave_velocity = velocity
	wave_contact = contact
	wave_rotation = rotation
	blast_free_time = 0.62
	sleeping = false

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if waiting_for_clearance:
		var collider := get_child(0) as CollisionShape3D
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = collider.shape
		query.transform = state.transform * collider.transform
		query.collision_mask = 2
		if state.get_space_state().intersect_shape(query, 1).is_empty():
			waiting_for_clearance = false
			set_deferred("collision_mask", 2)
	blast_free_time = maxf(0.0, blast_free_time - state.step)
	if wave_delay >= 0.0:
		wave_delay -= state.step
		if wave_delay <= 0.0:
			state.apply_impulse(wave_velocity * mass, wave_contact)
			state.angular_velocity += wave_rotation
			wave_delay = -1.0
	state.linear_velocity = state.linear_velocity.limit_length(MAX_SPEED)
	var spin := state.angular_velocity.limit_length(MAX_SPIN)
	touching_world = state.get_contact_count() > 0
	spin *= exp(-contact_resistance * state.step)
	if touching_world and state.linear_velocity.length_squared() < 3.0:
		state.linear_velocity *= exp(-contact_resistance * state.step)
	state.angular_velocity = spin
