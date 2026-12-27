extends RefCounted

const Equipment = preload("res://src/shared/equipment.gd")

const FILES := ["ak47","glock","rpg","frag","nova","xm1014","m4a1s","awp","ssg08","deagle","dual",
	"r8","smoke","molotov","mounted","vss","ump","mg3","flash","ammo","medkit","drill","usp","m4a4","tec9","p90","mac10","knife"]
static var templates: Dictionary[int,PackedScene] = {}

static func build(_view: Node3D, parent: Node3D, slot: int) -> Node3D:
	if not templates.has(slot):
		templates[slot] = load("res://src/shared/scenes/weapons/%s.tscn" % FILES[slot])
	var model := templates[slot].instantiate() as Node3D
	parent.add_child(model)
	return model

static func sample(model: Node3D, clip: String, phase: float) -> void:
	var player := model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player == null or not player.has_animation(clip):
		return
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if player.assigned_animation != clip:
		player.play(clip)
	player.seek(player.current_animation_length * phase, true)

static func pose_reload(model: Node3D, _slot: int, phase: float, empty: bool = false) -> void:
	sample(model,"reload_empty" if empty else "reload",phase)

static func pose_action(model: Node3D, weapon: int, phase: float, sequence: int = 0, empty: bool = false) -> void:
	if empty and weapon in [Equipment.GLOCK, Equipment.USP]:
		return
	sample(model,"cycle_left" if weapon == Equipment.DUAL and sequence % 2 else "cycle",phase)
	if weapon == Equipment.REVOLVER:
		model.get_node("ReloadPart/Cylinder").rotation.z += (sequence-1)*TAU/8

static func sight_profile(slot: int) -> Vector3:
	match slot:
		Equipment.M4: return Vector3(0.097, 0.075, -0.472)
		Equipment.M4A4: return Vector3(0.109, 0.048, -0.522)
		Equipment.GLOCK, Equipment.USP: return Vector3(0.081, 0.076, -0.160)
		Equipment.REVOLVER: return Vector3(0.101, 0.072, -0.246)
		Equipment.VSS: return Vector3(0.086, 0.071, -0.610)
		Equipment.UMP: return Vector3(0.094, 0.071, -0.377)
		Equipment.P90: return Vector3(0.105, 0.070, -0.327)
		Equipment.MAC10: return Vector3(0.076, 0.064, -0.128)
		Equipment.MG3: return Vector3(0.109, 0.071, -0.693)
		0, Equipment.MG: return Vector3(0.081, 0.075, -0.528)
		Equipment.NOVA, Equipment.XM1014: return Vector3(0.071, 0.072, -0.661)
		Equipment.LAUNCHER: return Vector3(0.112, 0.081, -0.339)
		_: return Vector3(0.081, 0.076, -0.158)

static func aim_point(model: Node3D, slot: int) -> Vector3:
	var marker := model.get_node_or_null("SightLine") as Marker3D
	var mount := marker.position if marker else Vector3(0.0, sight_profile(slot).x, 0.0)
	return mount * model.scale

static func support_grip(slot: int) -> Vector3:
	if slot == Equipment.P90:
		return Vector3(-0.032, -0.083, -0.267)
	if slot == Equipment.MAC10:
		return Vector3(-0.022, -0.063, -0.118)
	if Equipment.slot_for(slot) == 1:
		return Vector3(-0.029, -0.132, 0.037)
	if slot == Equipment.LAUNCHER:
		return Vector3(-0.034, -0.063, -0.23)
	return Vector3(-0.025, -0.068, -0.37 if slot in Equipment.SHOTGUNS else -0.28)

static func trigger_grip(slot: int) -> Vector3:
	if slot == Equipment.KNIFE:
		return Vector3(0, -0.087, 0.06)
	if slot == Equipment.P90 or slot == Equipment.MAC10:
		return Vector3(0, -0.092, -0.026 if slot == Equipment.P90 else 0.006)
	if Equipment.slot_for(slot) == 1:
		return Vector3(0, -0.086, 0.051)
	if slot in Equipment.THROWN:
		return Vector3(0, -0.028, -0.16)
	return Vector3(0, -0.10, 0.066)
