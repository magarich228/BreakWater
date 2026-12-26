extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Vehicle = preload("res://src/shared/entities/vehicle_sim.gd")
const STEEL := Color("#212928")
const RUBBER := Color("#15191b")
const PAINT := Color("#aa9e62")
const STEERING_PIVOT := Vector3(0, 0.76, -0.43)
const HANDLE_GRIP := Vector3(0.35, 0.0, 0.0)
static var motor: AudioStreamWAV

static func quad(view: Node3D) -> Node3D:
	var root := Node3D.new()
	view.map_root.add_child(root)
	view.box(root, Vector3(0, -0.07, 0), Vector3(0.82, 0.26, 1.77), STEEL)
	view.box(root, Vector3(0, 0.13, -0.50), Vector3(0.74, 0.27, 0.71), PAINT)
	view.box(root, Vector3(0, 0.16, 0.39), Vector3(0.88, 0.17, 0.81), PAINT.darkened(0.17))
	view.box(root, Vector3(0, 0.29, -0.08), Vector3(0.43, 0.17, 0.50), RUBBER)
	view.box(root, Vector3(0, 0.31, 0.47), Vector3(0.45, 0.19, 0.47), RUBBER)
	view.box(root, Vector3(0, 0.47, 0.73), Vector3(0.49, 0.18, 0.14), STEEL)
	var handlebar := Node3D.new()
	handlebar.name = "Handlebar"
	handlebar.position = STEERING_PIVOT
	root.add_child(handlebar)
	view.box(handlebar, Vector3.ZERO, Vector3(0.83, 0.056, 0.075), STEEL)
	for side in [-1, 1]:
		view.box(handlebar, HANDLE_GRIP * side, Vector3(0.16, 0.07, 0.088), RUBBER)
	view.box(root, Vector3(0, 0.50, -0.49), Vector3(0.075, 0.54, 0.09), STEEL).rotation.x = -0.27
	view.box(root, Vector3(0, -0.029, -0.99), Vector3(0.80, 0.083, 0.067), STEEL)
	var wheels: Array[Node3D] = []
	for side in [-1, 1]:
		view.box(root, Vector3(side * 0.25, 0.15, -0.865), Vector3(0.16, 0.10, 0.04), Color("#e6e9c2"))
		view.box(root, Vector3(side * 0.32, 0.23, 0.81), Vector3(0.15, 0.09, 0.04), Color("#b43b29"))
		for end in [-1, 1]:
			view.box(root, Vector3(side * 0.48, 0.14, end * 0.72), Vector3(0.38, 0.12, 0.66), PAINT).rotation.x = end * 0.09
			var wheel := Node3D.new()
			wheel.position = Vector3(side * Vehicle.TRACK, -0.22, end * Vehicle.AXLE)
			root.add_child(wheel)
			wheel.set_meta("front", end < 0)
			var tire := Node3D.new()
			tire.name = "Tire"
			wheel.add_child(tire)
			view.cylinder(tire, Vector3.ZERO, Vehicle.WHEEL_RADIUS, 0.23, RUBBER).rotation.z = PI * 0.5
			view.cylinder(tire, Vector3(side * 0.122, 0, 0), 0.165, 0.027, Color("#6a6d60")).rotation.z = PI * 0.5
			for index in range(10):
				var phase := TAU * index / 10.0
				var tread: MeshInstance3D = view.box(tire, Vector3(0, cos(phase) * 0.294, sin(phase) * 0.294),
					Vector3(0.235, 0.041, 0.10), RUBBER.lightened(0.09))
				tread.rotation.x = phase
			wheels.append(wheel)
	root.set_meta("wheels", wheels)
	var engine := AudioStreamPlayer3D.new()
	engine.name = "Engine"
	engine.stream = get_motor()
	engine.unit_size = 5.5
	engine.max_distance = 43
	engine.volume_db = -20.0
	root.add_child(engine)
	return root

static func get_motor() -> AudioStreamWAV:
	if motor != null:
		return motor
	var data := PackedByteArray()
	data.resize(12000 * 2)
	for index in range(12000):
		var phase := float(index) / 12000.0 * TAU
		var pulse := pow(maxf(0.0, sin(24 * phase)), 5.0)
		var rumble := sin(48 * phase) * 0.39 + sin(96 * phase) * 0.20 + sin(192 * phase) * 0.12
		data.encode_s16(index * 2, roundi((rumble + pulse * sin(336 * phase) * 0.20) * 21000))
	motor = AudioStreamWAV.new()
	motor.format = AudioStreamWAV.FORMAT_16_BITS
	motor.mix_rate = 24000
	motor.loop_mode = AudioStreamWAV.LOOP_FORWARD
	motor.loop_end = 12000
	motor.data = data
	return motor

static func gun(view: Node3D, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	view.map_root.add_child(pivot)
	pivot.position = at + Vector3.UP * Arena.TURRET_PIVOT
	for side in [-1, 1]:
		var leg: MeshInstance3D = view.box(view.map_root, at + Vector3(side * 0.23, 0.55, 0.38),
			Vector3(0.11, 1.15, 0.11), STEEL)
		leg.rotation = Vector3(0.42, 0, side * 0.19)
	view.box(view.map_root, at + Vector3(0, 0.61, -0.34), Vector3(0.12, 1.23, 0.12), STEEL).rotation.x = -0.36
	view.box(pivot, Vector3(0, -0.031, -0.176), Vector3(0.25, 0.16, 0.50), STEEL)
	view.box(pivot, Vector3(0.177, -0.13, -0.16), Vector3(0.14, 0.19, 0.27), PAINT.darkened(0.25))
	for side in [-1, 1]:
		view.box(pivot, Vector3(side * 0.105, -0.065, 0.12), Vector3(0.04, 0.11, 0.04), RUBBER)
	view.cylinder(pivot, Vector3(0, 0.021, -0.75), 0.033, 0.72, STEEL).rotation.x = PI * 0.5
	var shield := Color("#6b6d59")
	view.box(pivot, Vector3(0, -0.15, -0.47), Vector3(0.66, 0.20, 0.055), shield)
	for side in [-1, 1]:
		view.box(pivot, Vector3(side * 0.25, 0.02, -0.47), Vector3(0.16, 0.16, 0.055), shield)
	return pivot
