extends RefCounted

# Per-unit-mass forces. Dimensions, axle positions and spring rates come from
# the vehicle so prediction does not depend on a scene or physics engine.
static func integrate(state: Dictionary, wheels: Array, heights: PackedFloat32Array,
		settings: Dictionary, throttle: float, turn: float, brake: bool, dt: float) -> void:
	var basis := Basis(Vector3.UP,state.yaw)
	var velocity: Vector2 = state.velocity
	var forward := Vector2(-basis.z.x,-basis.z.z)
	var speed := velocity.dot(forward)
	var steering_limit := lerpf(0.56,0.135,smoothstep(2.0,15.0,absf(speed)))
	state.steer = move_toward(state.steer,turn,dt*4.8)
	var acceleration := Vector2.ZERO
	var lift := 0.0
	var yaw_torque := 0.0
	var pitch_torque := 0.0
	var roll_torque := 0.0
	for i in wheels.size():
		var wheel: Vector3 = wheels[i]
		var height: float = state.p.y - wheel.z*sin(state.pitch) + wheel.x*sin(state.roll)
		var compression: float = heights[i] + settings.height - height
		if compression < -settings.travel:
			continue
		var vertical: float = state.air - wheel.z*state.pitch_rate + wheel.x*state.roll_rate
		var force: float = settings.gravity + compression*settings.spring - vertical*settings.damping
		force += maxf(compression-0.09,0)*240.0
		var load := clampf(force,0,110)/wheels.size()
		lift += load
		pitch_torque -= wheel.z*load
		roll_torque += wheel.x*load
		var arm := basis*wheel
		var tangent := Vector2(arm.z,-arm.x)
		var contact: Vector2 = velocity + tangent*state.turn_rate
		var direction := forward.rotated(-steering_limit*state.steer if wheel.z<0 else 0.0)
		var side := Vector2(-direction.y,direction.x)
		var along := direction.dot(contact)
		var target: float = throttle*(settings.speed if throttle>0 else settings.reverse)
		var drive := clampf((target-along)*3,-10.0,10.0)
		if throttle == 0:
			drive = -clampf(along*4,-1.7,1.7)
		if brake or throttle*along < -0.5:
			drive = -clampf(along*12,-18.0,18.0)
		var grip := 4.0 if brake and wheel.z>0 else 13.0
		var tire := (direction*drive-side*side.dot(contact)*grip)/wheels.size()
		tire = tire.limit_length(settings.friction*minf(load,6.0))
		acceleration += tire
		yaw_torque += tire.dot(tangent)
	var support := clampf(lift/settings.gravity,0,1)
	var right := Vector2(-forward.y,forward.x)
	if not brake and (velocity.length()>0.45 or throttle != 0):
		acceleration -= (forward*sin(state.pitch)+right*sin(state.roll))*support*6
	state.velocity = (velocity+acceleration*dt).limit_length(settings.speed*1.22)
	state.turn_rate = clampf((state.turn_rate+yaw_torque*dt/settings.inertia)*exp(-dt*0.52),-2.6,2.6)
	state.air += (lift-settings.gravity)*dt
	state.pitch_rate = clampf((state.pitch_rate+(pitch_torque+acceleration.dot(forward)*0.25)*dt/0.61)*exp(-dt*1.6),-4,4)
	state.roll_rate = clampf((state.roll_rate+(roll_torque+acceleration.dot(right)*0.20)*dt/0.48)*exp(-dt*2),-4,4)
