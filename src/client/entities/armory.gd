extends RefCounted

const STEEL := Color("#343d41")
const Equipment = preload("res://src/shared/equipment.gd")
const DARK := Color("#20272a")
const EDGE := Color("#566165")
const WOOD := Color("#874d2d")

static func build(view: Node3D, parent: Node3D, slot: int) -> Node3D:
	var model := Node3D.new()
	parent.add_child(model)
	match slot:
		0: rifle(view, model)
		Equipment.GLOCK, Equipment.USP: service_pistol(view, model, slot)
		2: launcher(view, model)
		3: hand_grenade(view, model)
		Equipment.NOVA, Equipment.XM1014: shotgun(view, model, slot == Equipment.XM1014)
		Equipment.M4, Equipment.M4A4, Equipment.AWP, Equipment.SSG: long_gun(view, model, slot)
		Equipment.VSS, Equipment.UMP, Equipment.MG3: support_gun(view, model, slot)
		Equipment.AMMO_PACK, Equipment.MED_PACK: supply_box(view, model, slot)
		Equipment.DRILL: drill(view, model)
		Equipment.MG:
			rifle(view, model)
			view.box(model, Vector3(0.11, -0.09, -0.13), Vector3(0.16, 0.19, 0.21), Color("#696950"))
		Equipment.DEAGLE:
			pistol(view, model)
			view.box(model, Vector3(0, 0.015, -0.162), Vector3(0.083, 0.064, 0.074), EDGE)
		Equipment.DUAL:
			for side in [-1, 1]:
				var half := part_at(model, "LeftPistol" if side < 0 else "RightPistol", Vector3.ZERO)
				pistol(view, half)
				open_sights(view, half, Equipment.DUAL)
		Equipment.REVOLVER: revolver(view, model)
		Equipment.SMOKE, Equipment.MOLOTOV, Equipment.FLASH:
			var bottle := slot == Equipment.MOLOTOV
			var tint := Color("#745327") if bottle else (Color("#b2ad91") if slot == Equipment.FLASH else Color("#52868f"))
			view.cylinder(model, Vector3(0, 0, -0.16), 0.058 if bottle else 0.06, 0.16, tint)
			view.cylinder(model, Vector3(0, 0.095, -0.16), 0.027, 0.07, DARK)
			view.cylinder(model, Vector3(0, -0.01, -0.16), 0.06, 0.035, EDGE)
			if bottle:
				view.box(model, Vector3(0, 0.147, -0.16), Vector3(0.06, 0.06, 0.021), Color("#e1b06b"))
			elif slot == Equipment.FLASH:
				for side in [-1, 1]:
					view.cylinder(model, Vector3(0, side * 0.053, -0.16), 0.061, 0.018, DARK)
	if slot not in Equipment.TOOLS and slot not in Equipment.SNIPERS and slot != Equipment.DUAL:
		var sight_mount: Node3D = model.get_node("ChargingPart") if slot in [Equipment.GLOCK, Equipment.USP] else model
		open_sights(view, sight_mount, slot)
	match slot:
		Equipment.GLOCK, Equipment.USP, Equipment.DUAL: model.scale = Vector3(0.69, 0.78, 0.70)
		Equipment.DEAGLE: model.scale = Vector3(0.83, 0.87, 0.82)
		Equipment.REVOLVER: model.scale = Vector3(0.76, 0.82, 0.83)
	return model

static func sight_profile(slot: int) -> Vector3:
	match slot:
		Equipment.M4: return Vector3(0.097, 0.075, -0.472)
		Equipment.M4A4: return Vector3(0.109, 0.048, -0.522)
		Equipment.GLOCK, Equipment.USP: return Vector3(0.081, 0.076, -0.160)
		Equipment.REVOLVER: return Vector3(0.101, 0.072, -0.246)
		Equipment.VSS: return Vector3(0.086, 0.071, -0.610)
		Equipment.UMP: return Vector3(0.094, 0.071, -0.377)
		Equipment.MG3: return Vector3(0.109, 0.071, -0.693)
		0, Equipment.MG: return Vector3(0.081, 0.075, -0.528)
		Equipment.NOVA, Equipment.XM1014: return Vector3(0.071, 0.072, -0.661)
		Equipment.LAUNCHER: return Vector3(0.112, 0.081, -0.339)
		_: return Vector3(0.081, 0.076, -0.158)

static func aim_point(model: Node3D, slot: int) -> Vector3:
	var mount := Vector3(0.0, sight_profile(slot).x, 0.0)
	return mount * model.scale

static func support_grip(slot: int) -> Vector3:
	if Equipment.slot_for(slot) == 1:
		return Vector3(-0.029, -0.132, 0.037)
	if slot == Equipment.LAUNCHER:
		return Vector3(-0.034, -0.063, -0.23)
	return Vector3(-0.025, -0.068, -0.37 if slot in Equipment.SHOTGUNS else -0.28)

static func trigger_grip(slot: int) -> Vector3:
	if Equipment.slot_for(slot) == 1:
		return Vector3(0, -0.086, 0.051)
	if slot in Equipment.THROWN:
		return Vector3(0, -0.028, -0.16)
	return Vector3(0, -0.10, 0.066)

static func open_sights(view: Node3D, model: Node3D, slot: int) -> void:
	var profile := sight_profile(slot)
	var y := profile.x
	var rifle_ring := slot in [Equipment.M4, Equipment.M4A4, Equipment.LAUNCHER]
	var narrow := Equipment.slot_for(slot) == 1
	var front_width := 0.008 if narrow or rifle_ring else 0.010
	view.box(model, Vector3(0, y - 0.020, profile.z), Vector3(0.034, 0.024, 0.027), DARK)
	view.box(model, Vector3(0, y - 0.011, profile.z),
		Vector3(front_width, 0.018, 0.014), Color("#8d9886") if narrow else DARK)
	if narrow:
		view.box(model, Vector3(0, y - 0.009, profile.z + 0.0065),
			Vector3(front_width * 0.72, 0.008, 0.0016), Color("#c2c7af"))
	view.box(model, Vector3(0, y - 0.023, profile.y), Vector3(0.043 if rifle_ring else 0.058, 0.022, 0.030), DARK)
	if rifle_ring:
		var ring := TorusMesh.new()
		ring.inner_radius = 0.014 if slot in [Equipment.M4, Equipment.M4A4] else 0.018
		ring.outer_radius = ring.inner_radius + 0.005
		ring.rings = 20
		ring.ring_segments = 8
		view.mesh_at(model, Vector3(0, y, profile.y), ring, EDGE).rotation.x = PI * 0.5
	else:
		var opening := 0.010 if narrow else 0.013
		for side in [-1, 1]:
			view.box(model, Vector3(side * (opening + 0.008), y - 0.005, profile.y),
				Vector3(0.016, 0.027, 0.022), EDGE)
			view.box(model, Vector3(side * (opening + 0.003), y - 0.006, profile.y + 0.011),
				Vector3(0.004, 0.011, 0.0017), Color("#aeb6a1"))

static func shotgun(view: Node3D, model: Node3D, automatic: bool) -> void:
	var stock := Color("#4c5558") if automatic else Color("#353a32")
	view.box(model, Vector3(0, -0.025, -0.043), Vector3(0.11, 0.125, 0.36), STEEL)
	view.box(model, Vector3(0, -0.08, 0.25), Vector3(0.085, 0.10, 0.30), stock)
	view.box(model, Vector3(0, -0.09, 0.39), Vector3(0.087, 0.13, 0.025), DARK)
	view.box(model, Vector3(0, -0.108, 0.075), Vector3(0.054, 0.15, 0.074), stock).rotation.x = -0.28
	view.cylinder(model, Vector3(0, 0.025, -0.43), 0.026, 0.62, DARK).rotation.x = PI * 0.5
	view.cylinder(model, Vector3(0, -0.044, -0.43), 0.023, 0.43, EDGE).rotation.x = PI * 0.5
	var pump := part_at(model, "ChargingPart", Vector3(0, -0.044, -0.368))
	view.box(pump, Vector3.ZERO, Vector3(0.10, 0.069, 0.24), stock)
	for stripe in range(5):
		view.box(pump, Vector3(0, -0.036, -0.085 + stripe * 0.041), Vector3(0.101, 0.009, 0.019), DARK)
	var shell := part_at(model, "ReloadPart", Vector3(0.045, -0.105, -0.09))
	view.cylinder(shell, Vector3.ZERO, 0.015, 0.08, Color("#ac3a2a")).rotation.x = PI * 0.5
	view.cylinder(shell, Vector3(0, 0, 0.035), 0.015, 0.02, Color("#bd934b")).rotation.x = PI * 0.5
	shell.hide()

static func long_gun(view: Node3D, model: Node3D, weapon: int) -> void:
	var scout := weapon == Equipment.SSG
	var sniper := weapon in Equipment.SNIPERS
	var a4 := weapon == Equipment.M4A4
	var stock := Color("#7d8460") if weapon == Equipment.AWP else (Color("#485b61") if scout else DARK)
	view.box(model, Vector3(0, -0.017, -0.08), Vector3(0.102, 0.112, 0.38), STEEL)
	view.box(model, Vector3(0, -0.052, 0.25), Vector3(0.070, 0.060 if a4 else 0.098, 0.35), stock)
	view.box(model, Vector3(0, -0.062, 0.42), Vector3(0.079, 0.135, 0.028), DARK)
	view.box(model, Vector3(0, -0.123, 0.065), Vector3(0.060, 0.153, 0.075), stock).rotation.x = -0.24
	view.box(model, Vector3(0, -0.02, -0.36), Vector3(0.103, 0.085, 0.30), stock)
	view.cylinder(model, Vector3(0, Equipment.tip(weapon).y, -0.56), 0.018, 0.58, DARK).rotation.x = PI * 0.5
	if sniper:
		view.cylinder(model, Vector3(0, 0.115, -0.12), 0.036, 0.35, DARK).rotation.x = PI * 0.5
		for at in [-0.29, 0.06]:
			view.cylinder(model, Vector3(0, 0.115, at), 0.050, 0.095, STEEL).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.115, 0.111), 0.036, 0.012, Color("#316273")).rotation.x = PI * 0.5
	elif a4:
		view.box(model, Vector3(0, -0.091, 0.306), Vector3(0.060, 0.030, 0.23), stock).rotation.x = 0.22
		view.box(model, Vector3(0, 0.053, -0.34), Vector3(0.081, 0.020, 0.37), STEEL)
		for side in [-1, 1]:
			for index in range(7):
				view.box(model, Vector3(side * 0.052, 0.006, -0.24 - index * 0.036),
					Vector3(0.004, 0.019, 0.023), EDGE)
			view.box(model, Vector3(side * 0.018, 0.061, -0.515), Vector3(0.011, 0.065, 0.023), DARK).rotation.z = side * 0.26
		view.cylinder(model, Vector3(0, 0.024, -0.721), 0.023, 0.057, STEEL).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.024, -0.751), 0.013, 0.003, Color("#101619")).rotation.x = PI * 0.5
	else:
		view.cylinder(model, Vector3(0, 0.024, -0.728), 0.032, 0.204, DARK).rotation.x = PI * 0.5
	var magazine := part_at(model, "ReloadPart", Vector3(0, -0.115, -0.118))
	view.box(magazine, Vector3.ZERO, Vector3(0.072, 0.083 if sniper else 0.15, 0.12), DARK)
	if a4:
		view.box(magazine, Vector3(0, -0.095, -0.017), Vector3(0.065, 0.066, 0.113), STEEL).rotation.x = 0.26
	var bolt := part_at(model, "ChargingPart", Vector3(0.071, 0.013, -0.02))
	view.box(bolt, Vector3.ZERO, Vector3(0.055, 0.026, 0.032), EDGE)
	if sniper:
		view.box(bolt, Vector3(0.027, -0.022, 0.004), Vector3(0.065, 0.024, 0.024), STEEL).rotation.z = -0.48
		view.box(bolt, Vector3(0.055, -0.041, 0.004), Vector3(0.027, 0.026, 0.040), EDGE)

static func rifle(view: Node3D, model: Node3D) -> void:
	view.box(model, Vector3(0, -0.024, -0.045), Vector3(0.096, 0.118, 0.37), STEEL)
	view.box(model, Vector3(0, 0.042, -0.048), Vector3(0.075, 0.027, 0.34), EDGE)
	view.box(model, Vector3(0, -0.042, 0.247), Vector3(0.072, 0.11, 0.28), WOOD)
	view.box(model, Vector3(0, -0.054, 0.39), Vector3(0.077, 0.125, 0.027), DARK)
	view.box(model, Vector3(0, -0.122, 0.083), Vector3(0.068, 0.16, 0.068), WOOD).rotation.x = -0.31
	view.box(model, Vector3(0, -0.025, -0.295), Vector3(0.11, 0.083, 0.215), WOOD)
	view.box(model, Vector3(0, 0.027, -0.322), Vector3(0.076, 0.041, 0.188), WOOD.darkened(0.18))
	for side in [-1, 1]:
		for groove in range(3):
			view.box(model, Vector3(side * 0.056, -0.040 + groove * 0.019, -0.295),
				Vector3(0.0025, 0.007, 0.16), WOOD.darkened(0.29))
	var magazine := part_at(model, "ReloadPart", Vector3(0, -0.09, -0.087))
	for index in range(4):
		var part: MeshInstance3D = view.box(magazine, Vector3(0, -index * 0.045, -index * index * 0.007),
			Vector3(0.068, 0.057, 0.123), DARK)
		part.rotation.x = index * 0.16
	view.box(model, Vector3(0, -0.112, 0.016), Vector3(0.036, 0.022, 0.09), EDGE)
	var bolt := part_at(model, "ChargingPart", Vector3(0.053, 0.012, -0.047))
	view.box(bolt, Vector3.ZERO, Vector3(0.031, 0.026, 0.055), EDGE)
	view.cylinder(model, Vector3(0, 0.017, -0.474), 0.017, 0.26, DARK).rotation.x = PI * 0.5
	view.cylinder(model, Vector3(0, 0.017, -0.604), 0.023, 0.070, STEEL).rotation.x = PI * 0.5

static func pistol(view: Node3D, model: Node3D) -> void:
	var slide := part_at(model, "ChargingPart", Vector3.ZERO)
	view.box(slide, Vector3(0, 0.010, -0.040), Vector3(0.078, 0.078, 0.29), STEEL)
	view.box(slide, Vector3(0, 0.046, -0.045), Vector3(0.070, 0.021, 0.263), EDGE)
	view.box(model, Vector3(0, -0.089, 0.054), Vector3(0.061, 0.151, 0.081), DARK).rotation.x = -0.2
	var magazine := part_at(model, "ReloadPart", Vector3(0, -0.162, 0.074))
	view.box(magazine, Vector3(0, 0.049, 0), Vector3(0.044, 0.110, 0.057), STEEL)
	view.box(magazine, Vector3.ZERO, Vector3(0.063, 0.014, 0.072), DARK)

static func service_pistol(view: Node3D, model: Node3D, weapon: int) -> void:
	var suppressed := weapon == Equipment.USP
	var polymer := Color("#25282a") if suppressed else Color("#363b34")
	var slide := part_at(model, "ChargingPart", Vector3.ZERO)
	view.box(slide, Vector3(0, 0.027, -0.043), Vector3(0.073, 0.061, 0.286), STEEL)
	view.box(slide, Vector3(0, 0.057, -0.045), Vector3(0.059, 0.012, 0.265), EDGE.darkened(0.18))
	view.box(model, Vector3(0, -0.016, -0.040), Vector3(0.065, 0.036, 0.251), polymer)
	view.box(model, Vector3(0, -0.087, 0.053), Vector3(0.059, 0.145, 0.079), polymer).rotation.x = -0.25
	view.box(model, Vector3(0, -0.068, -0.047), Vector3(0.033, 0.017, 0.091), polymer)
	view.box(model, Vector3(0, -0.050, -0.086), Vector3(0.030, 0.037, 0.013), polymer)
	view.box(model, Vector3(0, -0.033, -0.024), Vector3(0.014, 0.037, 0.014), DARK).rotation.x = 0.24
	view.box(slide, Vector3(0.013, 0.058, -0.057), Vector3(0.041, 0.006, 0.055), Color("#1b2022"))
	for side in [-1, 1]:
		for index in range(6):
			view.box(slide, Vector3(side * 0.037, 0.030, 0.032 + index * 0.009),
				Vector3(0.003, 0.039, 0.003), DARK).rotation.x = -0.14
		for index in range(5):
			view.box(model, Vector3(side * 0.030, -0.065 - index * 0.015, 0.061 + index * 0.003),
				Vector3(0.002, 0.005, 0.053), DARK)
	var magazine := part_at(model, "ReloadPart", Vector3(0, -0.158, 0.070))
	view.box(magazine, Vector3(0, 0.047, 0), Vector3(0.043, 0.105, 0.057), STEEL)
	view.box(magazine, Vector3.ZERO, Vector3(0.064, 0.015, 0.071), DARK)
	if suppressed:
		view.cylinder(model, Vector3(0, 0.022, -0.277), 0.026, 0.197, DARK).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.022, -0.368), 0.027, 0.016, STEEL).rotation.x = PI * 0.5
	view.cylinder(model, Equipment.tip(weapon), 0.010, 0.004, Color("#121617")).rotation.x = PI * 0.5

static func revolver(view: Node3D, model: Node3D) -> void:
	var frame := Color("#626970")
	var grip := Color("#303338")
	view.box(model, Vector3(0, 0.064, -0.096), Vector3(0.073, 0.039, 0.33), frame)
	view.box(model, Vector3(0, -0.056, 0.036), Vector3(0.071, 0.105, 0.105), frame)
	view.box(model, Vector3(0, -0.112, 0.061), Vector3(0.064, 0.126, 0.091), grip).rotation.x = -0.26
	view.box(model, Vector3(0, -0.094, -0.049), Vector3(0.033, 0.017, 0.09), frame)
	view.box(model, Vector3(0, -0.068, -0.092), Vector3(0.031, 0.061, 0.014), frame)
	view.box(model, Vector3(0, -0.061, -0.025), Vector3(0.015, 0.048, 0.014), DARK).rotation.x = 0.29
	view.box(model, Vector3(0, -0.004, -0.198), Vector3(0.062, 0.051, 0.156), frame)
	view.cylinder(model, Vector3(0, 0.034, -0.199), 0.025, 0.163, STEEL).rotation.x = PI * 0.5
	view.cylinder(model, Equipment.tip(Equipment.REVOLVER), 0.016, 0.004, DARK).rotation.x = PI * 0.5
	var hinge := part_at(model, "ReloadPart", Vector3(-0.027, -0.048, -0.061))
	var drum := part_at(hinge, "Cylinder", Vector3(0.027, 0.062, 0))
	view.cylinder(drum, Vector3.ZERO, 0.051, 0.105, DARK).rotation.x = PI * 0.5
	for index in range(8):
		var phase := TAU * index / 8.0
		var groove := Vector3(cos(phase), sin(phase), 0)
		view.box(drum, groove * 0.050, Vector3(0.003, 0.011, 0.074), EDGE).rotation.z = phase
		view.cylinder(drum, groove * 0.033 + Vector3.BACK * 0.054, 0.009, 0.005, Color("#a58551")).rotation.x = PI * 0.5
	var hammer := part_at(model, "ChargingPart", Vector3(0, 0.039, 0.066))
	view.box(hammer, Vector3(0, 0.018, 0), Vector3(0.025, 0.047, 0.026), DARK).rotation.x = 0.24

static func support_gun(view: Node3D, model: Node3D, weapon: int) -> void:
	var belt := weapon == Equipment.MG3
	var smg := weapon == Equipment.UMP
	var wood := WOOD.darkened(0.12) if not smg else DARK
	view.box(model, Vector3(0, -0.012, -0.09), Vector3(0.116 if belt else 0.090, 0.113, 0.40 if belt else 0.32), STEEL)
	view.box(model, Vector3(0, -0.079, 0.24), Vector3(0.068, 0.040, 0.36 if belt else 0.30), wood)
	view.box(model, Vector3(0, -0.074, 0.39), Vector3(0.083, 0.139, 0.028), DARK)
	view.box(model, Vector3(0, -0.067, 0.24), Vector3(0.066, 0.038, 0.29), wood).rotation.x = 0.36
	view.box(model, Vector3(0, -0.108, 0.068), Vector3(0.057, 0.154, 0.067), wood).rotation.x = -0.24
	var front := Equipment.tip(weapon)
	var length := absf(front.z + 0.23)
	view.cylinder(model, Vector3(0, front.y, -0.23 - length * 0.5), 0.040 if weapon == Equipment.VSS else 0.023, length, DARK).rotation.x = PI * 0.5
	var rail := Vector3(0, 0.059, -0.184)
	view.box(model, rail, Vector3(0.055, 0.021, 0.34), DARK)
	if smg:
		for tooth in range(8):
			view.box(model, rail + Vector3(0, 0.014, -0.15 + tooth * 0.034), Vector3(0.060, 0.010, 0.016), EDGE)
	elif belt:
		view.cylinder(model, Vector3(0, 0.009, -0.52), 0.043, 0.43, STEEL).rotation.x = PI * 0.5
		for side in [-1, 1]:
			for vent in range(6):
				view.box(model, Vector3(side * 0.043, 0.013, -0.335 - vent * 0.062),
					Vector3(0.006, 0.014, 0.035), DARK)
			view.box(model, Vector3(side * 0.061, -0.046, -0.63), Vector3(0.023, 0.04, 0.33), STEEL).rotation.y = side * 0.14
	elif weapon == Equipment.VSS:
		view.box(model, Vector3(-0.02, 0.086, -0.09), Vector3(0.041, 0.056, 0.14), EDGE)
		view.cylinder(model, Vector3(0, 0.128, -0.14), 0.024, 0.27, DARK).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.128, -0.27), 0.036, 0.066, STEEL).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.128, 0.001), 0.030, 0.045, DARK).rotation.x = PI * 0.5
		view.cylinder(model, Vector3(0, 0.128, 0.026), 0.023, 0.008, Color("#315363")).rotation.x = PI * 0.5
	var magazine := part_at(model, "ReloadPart", Vector3(-0.027 if belt else 0, -0.105, -0.14))
	view.box(magazine, Vector3(0, -0.035, 0), Vector3(0.156 if belt else 0.054, 0.138 if smg else 0.095, 0.14 if belt else 0.10), DARK)
	if belt:
		for index in range(5):
			view.cylinder(magazine, Vector3(0.07 - 0.034 * index, 0.081, -0.02), 0.010, 0.10, Color("#b89656")).rotation.x = PI * 0.5
		var lid := part_at(model, "BeltCover", Vector3(0, 0.062, -0.27))
		view.box(lid, Vector3(0, 0.014, 0.16), Vector3(0.117, 0.037, 0.33), EDGE.darkened(0.24))
	var bolt := part_at(model, "ChargingPart", Vector3(0.054, 0.016, -0.065))
	view.box(bolt, Vector3.ZERO, Vector3(0.035, 0.022, 0.052), EDGE)

static func launcher(view: Node3D, model: Node3D) -> void:
	var olive := Color("#596154")
	view.cylinder(model, Vector3(0, -0.02, -0.093), 0.074, 0.78, olive).rotation.x = PI * 0.5
	for ring in [-0.49, -0.46, 0.27]:
		view.cylinder(model, Vector3(0, -0.02, ring), 0.095, 0.046, STEEL).rotation.x = PI * 0.5
	view.cylinder(model, Vector3(0, -0.02, -0.517), 0.065, 0.009, DARK).rotation.x = PI * 0.5
	view.box(model, Vector3(0, -0.128, -0.045), Vector3(0.050, 0.168, 0.063), DARK)
	var round_model := part_at(model, "ReloadPart", Vector3(0, -0.02, -0.65))
	rocket_head(view, round_model)
	round_model.hide()
	var chambered := part_at(model, "LoadedRound", Vector3(0, -0.02, -0.65))
	rocket_head(view, chambered)

static func rocket_head(view: Node3D, parent: Node3D) -> void:
	var metal := Color("#6a7047")
	view.cylinder(parent, Vector3(0, 0, 0.11), 0.032, 0.24, STEEL).rotation.x = PI * 0.5
	var casing := CylinderMesh.new()
	casing.top_radius = 0.068
	casing.bottom_radius = 0.035
	casing.height = 0.13
	view.mesh_at(parent, Vector3(0, 0, 0.014), casing, metal).rotation.x = -PI * 0.5
	var nose := CylinderMesh.new()
	nose.top_radius = 0.004
	nose.bottom_radius = 0.068
	nose.height = 0.21
	view.mesh_at(parent, Vector3(0, 0, -0.148), nose, metal.lightened(0.13)).rotation.x = -PI * 0.5

static func supply_box(view: Node3D, model: Node3D, slot: int) -> void:
	var medical := slot == Equipment.MED_PACK
	var tint := Color("#d0d5ca") if medical else Color("#646e48")
	view.box(model, Vector3(0, 0, -0.16), Vector3(0.38, 0.23, 0.28), tint)
	view.box(model, Vector3(0, 0.12, -0.16), Vector3(0.39, 0.055, 0.29), tint.darkened(0.15))
	for side in [-1, 1]:
		view.box(model, Vector3(side * 0.155, 0.006, -0.008), Vector3(0.039, 0.21, 0.024), STEEL)
	var sign := Color("#a92431") if medical else Color("#e0c775")
	view.box(model, Vector3(0, 0.017, -0.008), Vector3(0.129, 0.036, 0.011), sign)
	if medical:
		view.box(model, Vector3(0, 0.017, -0.007), Vector3(0.035, 0.132, 0.012), sign)
	else:
		for offset in [-0.047, 0.0, 0.047]:
			view.box(model, Vector3(offset, -0.022, -0.007), Vector3(0.012, 0.082, 0.012), sign)

static func drill(view: Node3D, model: Node3D) -> void:
	var housing := Color("#b38a38")
	view.box(model, Vector3(0, 0.017, -0.115), Vector3(0.122, 0.116, 0.24), housing)
	view.box(model, Vector3(0, -0.096, -0.062), Vector3(0.070, 0.172, 0.080), STEEL).rotation.x = -0.22
	view.box(model, Vector3(0, -0.18, -0.032), Vector3(0.123, 0.067, 0.15), housing.darkened(0.22))
	view.cylinder(model, Vector3(0, 0.020, -0.27), 0.044, 0.094, DARK).rotation.x = PI * 0.5
	var spin := part_at(model, "Chuck", Vector3(0, 0.02, -0.33))
	view.cylinder(spin, Vector3(0, 0, -0.073), 0.013, 0.164, EDGE).rotation.x = PI * 0.5
	for index in range(7):
		var phase := index * 0.48
		view.box(spin, Vector3(cos(phase) * 0.011, sin(phase) * 0.011, -0.012 - index * 0.020),
			Vector3(0.007, 0.012, 0.019), DARK).rotation.z = phase

static func hand_grenade(view: Node3D, model: Node3D) -> void:
	var shell := SphereMesh.new()
	shell.radius = 0.083
	shell.height = 0.173
	shell.radial_segments = 10
	shell.rings = 5
	view.mesh_at(model, Vector3(0, -0.014, -0.141), shell, Color("#636c46"))
	view.cylinder(model, Vector3(0, 0.069, -0.142), 0.038, 0.048, STEEL)
	view.box(model, Vector3(0.060, 0.013, -0.141), Vector3(0.020, 0.14, 0.048), EDGE).rotation.z = 0.22
	var pin := TorusMesh.new()
	pin.inner_radius = 0.011
	pin.outer_radius = 0.020
	view.mesh_at(model, Vector3(0.038, 0.079, -0.118), pin, EDGE).rotation.z = PI * 0.5

static func part_at(parent: Node3D, part_name: String, at: Vector3) -> Node3D:
	var part := Node3D.new()
	part.name = part_name
	part.position = at
	part.set_meta("rest", at)
	parent.add_child(part)
	return part

static func pose_reload(model: Node3D, slot: int, phase: float, empty: bool = false) -> void:
	if slot == Equipment.DUAL:
		pose_reload(model.get_node("LeftPistol"), 1, clampf(phase / 0.84, 0.0, 1.0))
		pose_reload(model.get_node("RightPistol"), 1, clampf((phase - 0.16) / 0.84, 0.0, 1.0))
		return
	var part := model.get_node_or_null("ReloadPart") as Node3D
	if part == null:
		return
	var rest: Vector3 = part.get_meta("rest")
	if slot == Equipment.REVOLVER:
		part.rotation.z = 1.18 * smoothstep(0.10, 0.27, phase) * (1.0 - smoothstep(0.69, 0.91, phase))
		return
	if slot in Equipment.SHOTGUNS:
		part.visible = phase > 0.17 and phase < 0.88
		part.position = rest + Vector3(0.08, -0.15, 0.06) * (1.0 - smoothstep(0.30, 0.85, phase))
		return
	var unload := smoothstep(0.18, 0.37, phase)
	var insert := smoothstep(0.56, 0.76, phase)
	var withdrawn := unload * (1.0 - insert)
	if slot == Equipment.MG3:
		var lid := model.get_node("BeltCover") as Node3D
		lid.rotation.x = -1.32 * smoothstep(0.05, 0.27, phase) * (1.0 - smoothstep(0.72, 0.89, phase))
	if slot == 2:
		part.visible = phase >= 0.30 and phase < 0.83
		part.position = rest + Vector3(-0.16 * (1.0 - insert), -0.14 * (1.0 - insert), -0.36 * (1.0 - insert))
	else:
		part.position = rest + Vector3(-0.07, -0.25, 0.14) * withdrawn
		part.rotation.x = 0.38 * withdrawn
		var action: Node3D = model.get_node("ChargingPart")
		var rack := smoothstep(0.74, 0.84, phase) * (1.0 - smoothstep(0.85, 0.96, phase))
		var slide_locked := slot in [Equipment.GLOCK, Equipment.USP] and empty
		var travel := 0.058 * (1.0 - smoothstep(0.75, 0.89, phase)) if slide_locked else rack * 0.085
		action.position = action.get_meta("rest") + Vector3.BACK * travel
		action.rotation.z = 0.0

static func pose_action(model: Node3D, weapon: int, phase: float, sequence: int = 0, empty: bool = false) -> void:
	if weapon == Equipment.DUAL:
		var left := sequence % 2 != 0
		pose_action(model.get_node("LeftPistol"), 1, phase if left else 1.0)
		pose_action(model.get_node("RightPistol"), 1, 1.0 if left else phase)
		return
	var part := model.get_node_or_null("ChargingPart") as Node3D
	if part == null:
		return
	var rest: Vector3 = part.get_meta("rest")
	var travel := (1.0 - smoothstep(0.22, 0.92, phase)) * 0.050
	var lift := 0.0
	if weapon == Equipment.NOVA:
		travel = smoothstep(0.11, 0.51, phase) * (1.0 - smoothstep(0.54, 1.0, phase)) * 0.15
	elif weapon in Equipment.SNIPERS:
		lift = smoothstep(0.04, 0.22, phase) * (1.0 - smoothstep(0.82, 1.0, phase))
		travel = smoothstep(0.20, 0.50, phase) * (1.0 - smoothstep(0.54, 0.86, phase)) * 0.14
	elif weapon == Equipment.REVOLVER:
		var drum := model.get_node("ReloadPart/Cylinder") as Node3D
		drum.rotation.z = (sequence - 1 + smoothstep(0.05, 0.47, phase)) * TAU / 8.0
		part.rotation.x = -0.37 * (1.0 - smoothstep(0.0, 0.32, phase))
		return
	elif empty and weapon in [Equipment.GLOCK, Equipment.USP]:
		travel = 0.058
	part.position = rest + Vector3(0, 0.031 * lift, travel)
	part.rotation.z = 1.08 * lift
