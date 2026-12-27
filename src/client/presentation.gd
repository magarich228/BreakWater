extends "res://src/shared/entities/body_physics.gd"
const Preferences = preload("res://src/client/ui/preferences.gd")
const SettingsPanel = preload("res://src/client/ui/settings_panel.gd")
const Rules = preload("res://src/shared/match_rules.gd")
const Equipment = preload("res://src/shared/equipment.gd")
const ForestSite = preload("res://src/client/maps/forest_site.gd")
const Forest = preload("res://src/shared/maps/forest_layout.gd")
const VehicleModels = preload("res://src/client/entities/vehicle_view.gd")
const VehiclePhysics = preload("res://src/shared/entities/vehicle_sim.gd")
const Knife = preload("res://src/shared/entities/knife.gd")
const Armory = preload("res://src/client/entities/armory.gd")
const WeaponAudio = preload("res://src/client/effects/weapon_audio.gd")
const TacticalMap = preload("res://src/client/ui/tactical_map.gd")
const InfantryMesh = preload("res://src/client/entities/infantry_mesh.gd")
const Reticle = preload("res://src/client/ui/reticle.gd")
const BloodEffects = preload("res://src/client/effects/blood_effects.gd")
const WeaponTransition = preload("res://src/client/entities/weapon_transition.gd")
const InfantryMotion = preload("res://src/client/entities/infantry_motion.gd")
const Fields = preload("res://src/shared/entities/fields.gd")
const Grenade = preload("res://src/shared/entities/grenade_flight.gd")
const VOICE_LINES := ["First Blood", "Double Kill", "Triple Kill", "Rampage"]
const VOICE_FILES := ["warlord_first_blood", "warlord_double_kill", "warlord_triple_kill", "warlord_rampage"]
const GUN_RECORDINGS := ["ak", "pistol", "rocket", "", "nova", "xm", "m4", "awp", "ssg",
	"deagle", "dual", "revolver", "", "", "mg", "pistol", "dual", "mg", ""]
const TEAM_COLORS := [Color("#08a9ff"), Color("#ff3653")]
const NEUTRAL := Color("#d0cdac")
const INK := Color("#101d24")
const TEXT := Color("#e7eeec")
const DEFAULT_SERVER_HOST := "cleverrabbit819.ddns.net"
const DEFAULT_SERVER_PORT := 28740
@onready var camera: Camera3D = $Camera
@onready var gesture_pose: Node3D = $Camera/Gesture
var map_root: Node3D
var glass_bits := PackedByteArray()

var shatter: AudioStreamWAV
var daylight_direction: Vector3
var winter_snow: CPUParticles3D
var light_step := -1

func district_time(tick: int) -> void:
	if map_id != Arena.DISTRICT:
		return
	var step := floori(tick/60.0)
	if step == light_step:
		return
	light_step = step
	var night := 0.5-0.5*cos(TAU*float(tick%21600)/21600.0)
	var sky := map_environment.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = Color("#544e72").lerp(Color("#101833"),night)
	sky.sky_horizon_color = Color("#df8f84").lerp(Color("#384664"),night)
	map_environment.ambient_light_color = Color("#b5bad1").lerp(Color("#8498bb"),night)
	map_environment.ambient_light_energy = lerpf(0.55,0.42,night)
	sun.rotation_degrees = Vector3(-17.0-night*12,56+night*24,0)
	sun.light_energy = lerpf(0.72,0.19,night)
	sun.light_color = Color("#ffb17a").lerp(Color("#9fb6da"),night)
	map_environment.fog_enabled = true
	map_environment.fog_density = 0.009
	map_environment.fog_light_color = Color("#987e87").lerp(Color("#455270"),night)

func add_snow() -> void:
	winter_snow = CPUParticles3D.new()
	winter_snow.amount = 1450
	winter_snow.lifetime = 10
	winter_snow.preprocess = 5
	winter_snow.position.y = 20
	winter_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	winter_snow.emission_box_extents = Vector3(44,0.6,44)
	winter_snow.direction = Vector3(0.14,-1,0.04)
	winter_snow.spread = 6
	winter_snow.gravity = Vector3.ZERO
	winter_snow.initial_velocity_min = 2.2
	winter_snow.initial_velocity_max = 2.7
	winter_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flake := BoxMesh.new()
	flake.size = Vector3(0.038,0.057,0.038)
	var snow := ShaderMaterial.new()
	snow.shader = Shader.new()
	snow.shader.code = """
shader_type spatial;
render_mode unshaded;
void vertex(){
	vec3 p = MODEL_MATRIX[3].xyz;
	if (p.y < 15.05 && abs(abs(p.x)-18.) < 8.2 && abs(p.z)<24.2) VERTEX *= 0.;
	if (p.y < 3.2 && abs(p.z)>29.9 && abs(p.z)<36.2 && abs(p.x)<33.) VERTEX *= 0.;
}
void fragment(){ ALBEDO=vec3(.69,.73,.77); }
"""
	flake.material = snow
	winter_snow.mesh = flake
	map_root.add_child(winter_snow)

func sync_glass(bits: PackedByteArray) -> void:
	if bits == glass_bits:
		return
	var panes := map_root.get_node("Glass")
	for i in panes.get_child_count():
		var pane := panes.get_child(i) as MeshInstance3D
		var intact := not bool(bits[i >> 3] & (1 << (i & 7)))
		if not intact and pane.visible and not glass_bits.is_empty() and camera.position.distance_to(pane.global_position)<48:
			var sound := AudioStreamPlayer3D.new()
			sound.stream = shatter
			sound.unit_size = 6
			sound.max_distance = 48
			sound.pitch_scale = randf_range(0.9,1.08)
			sound.volume_db = -6
			sound.bus = world_audio_bus
			add_child(sound)
			sound.global_position = pane.global_position
			spatial_cues(sound,pane.global_position)
			sound.finished.connect(sound.queue_free)
			sound.play()
		pane.visible = intact
	glass_bits = bits

var map_id := -1
var map_picker := OptionButton.new()
var mode_picker := OptionButton.new()
var round_minutes := SpinBox.new()
var match_mode := Rules.CONQUEST
var flag_markers: Node3D
var quad_models: Dictionary = {}
var gun_models: Dictionary = {}
var interaction_hint := Label.new()
var visible_quads: Dictionary = {}
const SOLDIERS = [preload("res://src/shared/scenes/characters/blue.tscn"), preload("res://src/shared/scenes/characters/red.tscn")]
var third_person_material := StandardMaterial3D.new()
@onready var sun: DirectionalLight3D = $Sun
@onready var map_environment: Environment = $Atmosphere.environment
@onready var weapon_model: Node3D = $Camera/Held
var weapon_transition := WeaponTransition.new()
var throw_gestures: Dictionary = {}
var knife_gestures: Dictionary = {}
var weapons: Array[Node3D] = []
var models: Dictionary = {}
var flags: Array[MeshInstance3D] = []
var projectiles: Dictionary = {}
var predicted_shots: Dictionary = {}
var effects: Array = []
var shells: Array = []
var blasts: Array = []
var blood := BloodEffects.new()
var pending_pools: Dictionary = {}
var grenade_models: Dictionary = {}
var zone_models: Dictionary = {}
var body_fires: Dictionary[int, Node3D] = {}
var burn_glow := 0.0
var pack_models: Dictionary = {}
var team_picker := OptionButton.new()
var team_button := Button.new()
var spawn_map_button := Button.new()
var spawn_now_button := Button.new()
var spawn_choice := Arena.SPAWN_AUTO
var deploy_team := 0
var repair_bar := ProgressBar.new()
var minimap := TacticalMap.new()
var full_map := TacticalMap.new()
var tactical_open := false
var gun_sounds: Dictionary = {}
var distant_gun_sounds: Dictionary[int, AudioStreamWAV] = {}
var service_shots: Dictionary[int, Array] = {}
var last_take: Dictionary[int, int] = {}
var report_bus: StringName
var reload_sounds: Dictionary = {}
var world_audio_bus: StringName
var flash_filter := AudioEffectLowPassFilter.new()
var flash_overlay := ColorRect.new()
var flash_visual := 0.0
var flash_audio := 0.0
var flash_visual_left := 0.0
var flash_audio_left := 0.0
const RELOAD_BEATS := [0.25, 0.66, 0.84]
var sounds: Array[AudioStreamWAV] = []
var voice_tracks: Array[AudioStream] = []
var voice_player := AudioStreamPlayer.new()
var voice_queue := PackedInt32Array()
var smoke_material := StandardMaterial3D.new()
var flame_material := ShaderMaterial.new()
var screen_smoke_material := StandardMaterial3D.new()
var muzzle_flare: ArrayMesh
var remote_gun_audio: Array[AudioStreamPlayer3D] = []
var impact_meshes: Dictionary = {}
var spark_meshes: Dictionary = {}
var bullet_marks: Array[MeshInstance3D] = []
var impact_material: StandardMaterial3D
var pellet_mesh := CapsuleMesh.new()
var tracer_mesh := CapsuleMesh.new()
var tracer_tail := CylinderMesh.new()
var carried_templates: Dictionary[int, Node3D] = {}
var brass_meshes: Dictionary[bool, CylinderMesh] = {}
var flare_material := StandardMaterial3D.new()
var recoil := 0.0
var climb_hands: Array[Node3D] = []
var climb_rung := -999
var action_phase := 1.0
var action_weapon := -1
var action_command := 0
var action_sequence := 0
var action_clicks := 0
var dual_left := false
var step_phase := 0.0
var aim_weight := 0.0
var gait_weight := 0.0
var jump_pose := 0.0
var lean_view := 0.0
var knock_view := 0.0
var knock_center := Vector3.ZERO
var knock_life := 0
var death_time := 0.0
var killer_id := 0
var killer_name := ""
var killer_focus := Vector3.ZERO
var killer_view := Quaternion.IDENTITY
var reload_progress := 0.0
var sprint_pose := 0.0
var landing_pose := 0.0
var previous_grounded := true
var previous_vertical := 0.0
var camera_height := 1.65
var quad_camera_reach := 1.0
var damage_left := 0.0
var damage_heading := 0.0
var hurt_time := 0.0
var hit_left := 0.0
var menu := PanelContainer.new()
var settings_panel := SettingsPanel.new()
var radio_bus: StringName
var pause_panel := PanelContainer.new()
var hud := Control.new()
var status := Label.new()
var ping_label := Label.new()
var fps_label := Label.new()
var fps_refresh := 0.0
var address := LineEdit.new()
var port := SpinBox.new()
var code := LineEdit.new()
var player_limit := SpinBox.new()
var respawn_seconds := SpinBox.new()
var slot_checks: Array[CheckBox] = []
var room_list := ItemList.new()
var room_list_status := Label.new()
var deploy_panel := PanelContainer.new()
var deploy_button := Button.new()
var weapon_pickers: Array[OptionButton] = []
var awaiting_deploy := false
var create_button := Button.new()
var join_button := Button.new()
var connect_button := Button.new()
var room_label := Label.new()
var scores := Label.new()
var scoreboard := PanelContainer.new()
var score_rows: Array = []
var objective_labels: Array[Label] = []
var weapon_label := Label.new()
var health_label := Label.new()
var middle := Label.new()
var crosshair := Reticle.new()
var announcement := Label.new()
var announcement_left := 0.0
var stain := ColorRect.new()
var damage_material := ShaderMaterial.new()
var scope := ColorRect.new()
var kill_feed := VBoxContainer.new()
var feed_entries: Array = []
var death_caption := Label.new()

func _ready() -> void:
	Preferences.load_settings()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	world_audio_bus = StringName("BreakwaterWorld%d" % get_instance_id())
	var bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, world_audio_bus)
	AudioServer.add_bus_effect(bus, flash_filter)
	AudioServer.set_bus_effect_enabled(bus, 0, false)
	report_bus = StringName("BreakwaterReports%d" % get_instance_id())
	var reports := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(reports, report_bus)
	AudioServer.set_bus_send(reports, world_audio_bus)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -3.0
	AudioServer.add_bus_effect(reports, limiter)
	radio_bus = StringName("BreakwaterRadio%d" % get_instance_id())
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, radio_bus)
	make_world()
	add_child(blood)
	make_interface()
	apply_preferences()
	flash_overlay.color = Color(1.0, 0.99, 0.93, 0.0)
	flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var flash_canvas := CanvasLayer.new()
	flash_canvas.layer = 20
	add_child(flash_canvas)
	flash_canvas.add_child(flash_overlay)
	flash_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	make_smoke_material()
	warm_up_effects()
	make_muzzle_flare()
	pellet_mesh.radius = 0.021
	pellet_mesh.height = 0.27
	pellet_mesh.radial_segments = 6
	pellet_mesh.rings = 3
	var pellet_material := material(Color("#ffdf9a"))
	pellet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pellet_mesh.material = pellet_material
	tracer_mesh.radius = 0.035
	tracer_mesh.height = 0.23
	tracer_mesh.radial_segments = 10
	tracer_mesh.rings = 4
	tracer_tail.bottom_radius = tracer_mesh.radius * 0.78
	tracer_tail.top_radius = 0.002
	tracer_tail.height = 0.47
	tracer_tail.radial_segments = 8
	for mesh: PrimitiveMesh in [tracer_mesh, tracer_tail]:
		var tint := Color("#ffde8e")
		var glow := material(tint if mesh == tracer_mesh else tint.darkened(0.15))
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.material = glow
	for pistol: bool in [true, false]:
		var brass := CylinderMesh.new()
		brass.top_radius = 0.009 if pistol else 0.019
		brass.bottom_radius = brass.top_radius
		brass.height = 0.035 if pistol else 0.072
		brass.radial_segments = 12
		brass.material = material(Color("#b08c4b"))
		brass_meshes[pistol] = brass
	for kind in range(12):
		sounds.append(make_sound(kind))
	for variant in 4:
		sounds.append(WeaponAudio.knife_effect(variant))
	for weapon: int in Equipment.SUPPRESSED:
		distant_gun_sounds[weapon] = WeaponAudio.suppressed_shot(weapon, false)
	for weapon: int in [Equipment.GLOCK, Equipment.M4A4]:
		var name := "glock" if weapon == Equipment.GLOCK else "m4a4"
		var takes: Array[AudioStreamWAV] = []
		for variant in range(1, 4):
			takes.append(AudioStreamWAV.load_from_file("res://audio/shot_%s_%d.wav" % [name, variant]))
		service_shots[weapon] = takes
		distant_gun_sounds[weapon] = AudioStreamWAV.load_from_file("res://audio/shot_%s_distant.wav" % name)
	for weapon in [Equipment.TEC9, Equipment.P90, Equipment.MAC10]:
		var takes: Array[AudioStreamWAV] = []
		for variant in 3:
			takes.append(WeaponAudio.compact_report(weapon,variant))
		service_shots[weapon] = takes
		distant_gun_sounds[weapon] = WeaponAudio.compact_report(weapon,0,true)
	for weapon in range(Equipment.NAMES.size()):
		if weapon not in Equipment.TOOLS:
			gun_sounds[weapon] = make_gun_sound(weapon)
			var handles: Array[AudioStreamWAV] = []
			for phase in range(4):
				handles.append(WeaponAudio.handling(weapon, phase))
			reload_sounds[weapon] = handles
	for line: String in VOICE_FILES:
		var path := "res://audio/%s.wav" % line
		var stream: AudioStream
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
		elif FileAccess.file_exists(path):
			stream = AudioStreamWAV.load_from_file(path)
		voice_tracks.append(stream)
	voice_player.bus = radio_bus
	voice_player.volume_db = -4
	add_child(voice_player)
	voice_player.finished.connect(play_announcement)

func _exit_tree() -> void:
	var radio := AudioServer.get_bus_index(radio_bus)
	if radio > 0:
		AudioServer.remove_bus(radio)
	var reports := AudioServer.get_bus_index(report_bus)
	if reports > 0:
		AudioServer.remove_bus(reports)
	var bus := AudioServer.get_bus_index(world_audio_bus)
	if bus > 0:
		AudioServer.remove_bus(bus)

func make_world() -> void:
	third_person_material.vertex_color_use_as_albedo = true
	third_person_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	load_map(0)
	climb_hands.assign([$Camera/Left,$Camera/Right])
	for slot in range(Equipment.NAMES.size()):
		var weapon := Armory.build(self, weapon_model, slot)
		weapons.append(weapon)
		if slot in Equipment.THROWN:
			weapon.set_meta("throw_shell", weapon.get_children())
		var grip := 1 if Equipment.slot_for(slot)==1 else 0
		if slot == Equipment.KNIFE:
			grip = 1
		elif slot==Equipment.DUAL:
			grip = 10
		elif slot in Equipment.TOOLS:
			grip = 3
		var hands := (load("res://src/shared/scenes/characters/hands_%d.tscn" % grip) as PackedScene).instantiate()
		for part in hands.find_children("*","",true,false):
			part.owner = null
		for hand in hands.get_children():
			var parent := weapon.get_node(NodePath(hand.name)) if slot==Equipment.DUAL else weapon
			hand.reparent(parent,false)
		hands.free()
		if slot == Equipment.KNIFE:
			var sleeves := []
			for label in ["SupportHand", "Grip20"]:
				var arm := weapon.get_node(label).get_child(0) as MeshInstance3D
				sleeves.append([arm, arm.transform, arm.mesh.get_aabb().end.y])
			weapon.set_meta("sleeves", sleeves)
	overview()

	# Camera-only meshes must not cast dozens of shadows onto world geometry.
	for part: MeshInstance3D in camera.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func pose_dual_pistols(held: Node3D, cycle: float, irons: float, reload_pose: float, swing: float) -> void:
	var kick := (1.0 - smoothstep(0.10, 0.88, cycle)) * lerpf(1.0, 0.15, irons)
	var settle := sin(PI * smoothstep(0.58, 1.0, cycle)) * 0.09
	for side: int in [-1, 1]:
		var pistol := held.get_node("LeftPistol" if side < 0 else "RightPistol") as Node3D
		var impulse := kick - settle if (side < 0) == dual_left else 0.0
		var stride := side * swing * (0.013 + sprint_pose * 0.053) * (1.0 - irons)
		var width := lerpf(0.30, 0.168, irons) - reload_pose * 0.045
		var wrist := Vector3(side * width, stride + impulse * 0.018, impulse * 0.075 - stride)
		pistol.rotation = Vector3(0.065 + impulse * 0.245 + stride, side * (0.085 - impulse * 0.028),
			side * (0.062 - impulse * 0.095 + reload_pose * 0.32))
		var pivot := Vector3(0, -0.124, 0.089)
		pistol.position = wrist + pivot - pistol.basis * pivot

func animate_climb_hands(actor: Dictionary, _delta: float) -> void:
	for arm in climb_hands:
		arm.visible = actor.ladder > 0 and actor.hp > 0 and actor.down == 0
	if actor.ladder == 0:
		climb_rung = -999
		return
	var height: float = actor.p.y - Forest.ladders[actor.ladder - 1][0].y
	var rung := floori(height / Forest.RUNG_SPACING)
	if climb_rung != rung and climb_rung != -999:
		play_local_sound(7, -23.0)
	climb_rung = rung
	Armory.sample(camera,"climb",fposmod(height/Forest.RUNG_SPACING,1.0))

func load_map(id: int) -> void:
	Arena.select_map(id)
	blood.map_id = id
	minimap.set_map(id)
	full_map.set_map(id)
	if map_id == id:
		return
	if map_id == -1:
		daylight_direction = sun.rotation
	sun.rotation = daylight_direction
	map_environment.ambient_light_color = Color("#d4e4e6")
	map_environment.ambient_light_energy = 0.55
	map_id = id
	var trench := id == Arena.TRENCH_MAP
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if id in [1,Arena.DISTRICT] else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 43.0 if id in [1,Arena.DISTRICT] else 67.0
	sun.light_color = Color("#d2d1c7") if trench else Color("#ffdbaf")
	sun.light_energy = 0.79 if trench else 1.0
	var atmosphere := map_environment.sky.sky_material as ProceduralSkyMaterial
	atmosphere.sky_top_color = Color("#686d6b") if trench else Color("#547c91")
	atmosphere.sky_horizon_color = Color("#a5a29a") if trench else Color("#b4bdb4")
	map_environment.fog_enabled = trench
	map_environment.fog_light_color = Color("#a4a19a")
	map_environment.fog_density = 0.0024
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	glass_bits.clear()
	map_root = Arena.Maps.scenes[id].instantiate()
	add_child(map_root)
	if id == Arena.DISTRICT:
		shatter = AudioStreamWAV.load_from_file("res://audio/glass.wav")
		add_snow()
		light_step = -1
		district_time(0)
	flags.clear()
	quad_models.clear()
	gun_models.clear()
	visible_quads.clear()
	if id == 1:
		ForestSite.optimize(self)
	var mounts := Arena.gun_mounts()
	for index in range(mounts.size()):
		var gun := VehicleModels.gun(self, mounts[index])
		gun.rotation.y = Arena.gun_heading(index)
		gun_models[-index - 1] = gun
	flag_markers = Node3D.new()
	flag_markers.visible = Rules.uses_flags(match_mode)
	map_root.add_child(flag_markers)
	for point: Vector3 in Arena.flags():
		var pad := MeshInstance3D.new()
		var ring := TorusMesh.new()
		ring.outer_radius = 1.24
		ring.inner_radius = 1.17
		pad.mesh = ring
		pad.material_override = material(Color("#d1a96c"))
		pad.position = point + Vector3.UP * 0.075
		flag_markers.add_child(pad)
		box(flag_markers, point + Vector3.UP * 1.04, Vector3(0.06, 2.08, 0.06), Color("#273f44"))
		flags.append(box(flag_markers, point + Vector3(0.44, 1.91, 0), Vector3(0.86, 0.48, 0.07), NEUTRAL))
		var letter := Label3D.new()
		letter.text = char(64 + flags.size())
		letter.position = point + Vector3.UP * 2.40
		letter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		letter.font_size = 60
		letter.pixel_size = 0.012
		flag_markers.add_child(letter)

func material(color: Color) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.roughness = 0.88
	return result

func box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var geometry := BoxMesh.new()
	geometry.size = size
	node.position = at
	node.mesh = geometry
	node.material_override = material(color)
	parent.add_child(node)
	return node

func cylinder(parent: Node3D, at: Vector3, radius: float, length: float, color: Color) -> MeshInstance3D:
	var geometry := CylinderMesh.new()
	geometry.top_radius = radius
	geometry.bottom_radius = radius
	geometry.height = length
	geometry.radial_segments = 12
	return mesh_at(parent, at, geometry, color)

func mesh_at(parent: Node3D, at: Vector3, geometry: Mesh, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.position = at
	node.mesh = geometry
	node.material_override = material(color)
	parent.add_child(node)
	return node

func overview() -> void:
	camera.position = Vector3(56, 35, 57) if map_id == 1 else Vector3(29, 21, 31)
	if map_id == Arena.TRENCH_MAP:
		camera.position = Vector3(25, 30, 43)
	camera.look_at(Vector3(4, 3.2, 1) if map_id == 1 else Vector3(0, 2.6, 0))
	weapon_model.hide()

func make_interface() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	canvas.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	theme.default_font_size = 19
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_outline_color", "Label", INK)
	theme.set_constant("outline_size", "Label", 4)
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	root.theme = theme
	root.add_child(ping_label)
	ping_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	ping_label.offset_left = -158
	ping_label.offset_right = -24
	ping_label.offset_top = 12
	ping_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ping_label.add_theme_font_size_override("font_size", 15)
	ping_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fps_label)
	fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	fps_label.offset_left = -158
	fps_label.offset_right = -24
	fps_label.offset_top = 32
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_label.add_theme_font_size_override("font_size", 15)
	fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	set_ping()

	root.add_child(menu)
	menu.anchor_left = 0.16
	menu.anchor_right = 0.84
	menu.anchor_top = 0.08
	menu.anchor_bottom = 0.92
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation",10)
	menu.add_child(frame)
	var header := HBoxContainer.new()
	frame.add_child(header)
	var title := label("BREAKWATER")
	title.add_theme_font_size_override("font_size", 32)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(make_settings_button())
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(tabs)
	var browser := MarginContainer.new()
	browser.name = "Комнаты"
	for side in ["top","bottom","left","right"]:
		browser.add_theme_constant_override("margin_"+side,12)
	tabs.add_child(browser)
	var directory := VBoxContainer.new()
	browser.add_child(directory)
	var lobby := settings_panel.page(tabs, "Создать комнату")
	var server_row := HBoxContainer.new()
	directory.add_child(label("Сервер"))
	directory.add_child(server_row)
	address.text = DEFAULT_SERVER_HOST
	address.placeholder_text = "IP или имя сервера"
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	server_row.add_child(address)
	port.min_value = 1024
	port.max_value = 65535
	port.value = DEFAULT_SERVER_PORT
	port.custom_minimum_size.x = 95
	server_row.add_child(port)
	connect_button.text = "Подключиться"
	server_row.add_child(connect_button)
	style_primary(connect_button)
	connect_button.pressed.connect(connect_clicked)
	address.text_submitted.connect(func(_value: String):
		if not connect_button.disabled:
			connect_clicked())
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size",16)
	frame.add_child(status)
	directory.add_child(HSeparator.new())
	directory.add_child(label("Доступные комнаты"))
	directory.add_child(room_list_status)
	room_list_status.text = "Список появится после подключения"
	room_list.custom_minimum_size.y = 72
	room_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_list.item_activated.connect(func(index: int) -> void: join_room(str(room_list.get_item_metadata(index))))
	room_list.item_selected.connect(func(index: int) -> void: code.text = str(room_list.get_item_metadata(index)))
	directory.add_child(room_list)
	var refresh := Button.new()
	refresh.text = "Обновить список"
	refresh.pressed.connect(func() -> void:
		if get_parent().connected:
			get_parent().directory_request.rpc_id(1))
	var join_row := HBoxContainer.new()
	directory.add_child(join_row)
	var settings := GridContainer.new()
	settings.columns = 2
	settings.add_theme_constant_override("h_separation", 12)
	lobby.add_child(settings)
	settings.add_child(label("Участников с ботами"))
	player_limit.min_value = 1
	player_limit.max_value = Arena.MAX_ACTORS
	player_limit.value = 8
	player_limit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings.add_child(player_limit)
	settings.add_child(label("Раунд, мин."))
	round_minutes.min_value = 1
	round_minutes.max_value = Rules.MAX_MINUTES
	round_minutes.value = Rules.DEFAULT_MINUTES
	settings.add_child(round_minutes)
	settings.add_child(label("Респавн, сек."))
	respawn_seconds.min_value = 0
	respawn_seconds.max_value = 30
	respawn_seconds.value = 3
	settings.add_child(respawn_seconds)
	settings.add_child(label("Карта"))
	for map_name: String in Arena.MAP_NAMES:
		map_picker.add_item(map_name)
	settings.add_child(map_picker)
	settings.add_child(label("Режим"))
	for mode_name: String in Rules.NAMES:
		mode_picker.add_item(mode_name)
	settings.add_child(mode_picker)
	var slot_grid := GridContainer.new()
	slot_grid.columns = 2
	lobby.add_child(slot_grid)
	for slot_name: String in Equipment.SLOT_NAMES:
		var check := CheckBox.new()
		check.text = slot_name
		check.button_pressed = true
		slot_checks.append(check)
		slot_grid.add_child(check)
	create_button.text = "Создать комнату"
	lobby.add_child(create_button)
	style_primary(create_button)
	create_button.pressed.connect(create_room)
	code.placeholder_text = "Код комнаты"
	code.max_length = 5
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(code)
	join_button.text = "Войти по коду"
	join_row.add_child(join_button)
	join_row.add_child(refresh)
	join_button.pressed.connect(func() -> void: join_room(code.text))
	set_status("Подключитесь к выделенному серверу", false)
	frame.add_child(make_quit_button())

	root.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(stain)
	stain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var damage_shader := Shader.new()
	damage_shader.code = """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform float burn = 0.0;
void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * vec2(0.82, 0.90);
	float rim = smoothstep(0.23, 1.18, length(p));
	float heat = burn * smoothstep(0.35, 1.0, length(p)) * (0.81 + 0.19 * sin(TIME * 12.0 + UV.x * 17.0));
	COLOR = vec4(mix(vec3(0.67, 0.047, 0.065), vec3(1.0, 0.33, 0.045), heat),
		max(intensity * (0.055 + 0.87 * rim), heat * 0.48));
}
"""
	damage_material.shader = damage_shader
	stain.material = damage_material
	var optic := Shader.new()
	optic.code = """
shader_type canvas_item;
void fragment() {
	vec2 p = UV - 0.5;
	p.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float rim = smoothstep(0.337, 0.355, length(p));
	float lines = step(min(abs(p.x), abs(p.y)), 0.0011);
	COLOR = vec4(0.015, 0.018, 0.022, max(rim * 0.98, lines * 0.77));
}
"""
	var optic_material := ShaderMaterial.new()
	optic_material.shader = optic
	scope.material = optic_material
	scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(scope)
	scope.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scope.hide()
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 25)
	hud.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	bar.offset_left = -435
	bar.offset_right = 435
	bar.offset_top = 22
	room_label.add_theme_color_override("font_color", NEUTRAL)
	bar.add_child(room_label)
	bar.add_child(scores)
	for index in range(8):
		var indicator := label("")
		objective_labels.append(indicator)
		bar.add_child(indicator)

	hud.add_child(health_label)
	health_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	health_label.position += Vector2(28, -65)
	health_label.add_theme_font_size_override("font_size", 27)
	hud.add_child(weapon_label)
	weapon_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	weapon_label.offset_left = -444
	weapon_label.offset_right = -28
	weapon_label.offset_top = -86
	weapon_label.add_theme_color_override("font_outline_color", Color(0,0,0,0.8))
	weapon_label.add_theme_constant_override("outline_size", 4)
	weapon_label.offset_bottom = -18
	weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	weapon_label.add_theme_font_size_override("font_size", 21)
	middle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_theme_font_size_override("font_size", 31)
	hud.add_child(middle)
	middle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	middle.offset_left = -300
	middle.offset_right = 300
	middle.offset_top = -76
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -20
	crosshair.offset_right = 20
	crosshair.offset_top = -20
	crosshair.offset_bottom = 20
	announcement.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	announcement.add_theme_font_size_override("font_size", 30)
	announcement.add_theme_color_override("font_color", Color("#ffd18c"))
	hud.add_child(announcement)
	announcement.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	announcement.offset_left = -195
	announcement.offset_right = 195
	announcement.offset_top = 81
	hud.add_child(kill_feed)
	kill_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kill_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	kill_feed.offset_left = -430
	kill_feed.offset_right = -24
	kill_feed.offset_top = 68
	kill_feed.add_theme_constant_override("separation", 4)
	hud.add_child(death_caption)
	death_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	death_caption.offset_left = -210
	death_caption.offset_right = 210
	death_caption.offset_top = -121
	death_caption.offset_bottom = -83
	death_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_caption.add_theme_font_size_override("font_size", 22)

	root.add_child(pause_panel)
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_panel.offset_left = -165
	pause_panel.offset_right = 165
	pause_panel.offset_top = -110
	var pause_items := VBoxContainer.new()
	pause_panel.add_child(pause_items)
	pause_items.add_child(label("Меню матча"))
	pause_items.add_child(make_settings_button())
	var resume := Button.new()
	resume.text = "Вернуться в матч"
	pause_items.add_child(resume)
	resume.pressed.connect(toggle_pause)
	var leave := Button.new()
	leave.text = "Выйти из комнаты"
	pause_items.add_child(leave)
	leave.pressed.connect(func() -> void: get_parent().room_request.rpc_id(1, 0, "", 0, 0, 0, 0))
	pause_items.add_child(make_quit_button())
	hud.add_child(interaction_hint)
	interaction_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	interaction_hint.offset_left = -300
	interaction_hint.offset_right = 300
	interaction_hint.offset_top = -76
	interaction_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(repair_bar)
	repair_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	repair_bar.offset_left = -103
	repair_bar.offset_right = 103
	repair_bar.offset_top = -112
	repair_bar.offset_bottom = -89
	repair_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	repair_bar.hide()
	make_deploy_interface(root)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.position = Vector2(20, 66)
	minimap.size = Vector2(190, 211)
	hud.add_child(minimap)
	full_map.large = true
	full_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(full_map)
	hud.move_child(full_map, 0)
	full_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full_map.hide()
	full_map.spawn_chosen.connect(choose_spawn)
	hud.hide()
	pause_panel.hide()
	make_scoreboard()
	root.add_child(settings_panel)
	settings_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_panel.changed.connect(apply_preferences)
	settings_panel.closed.connect(restore_pointer)

func make_scoreboard() -> void:
	hud.add_child(scoreboard)
	scoreboard.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	scoreboard.offset_left = -454
	scoreboard.offset_right = 454
	scoreboard.offset_top = -230
	scoreboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var columns := HBoxContainer.new()
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_theme_constant_override("separation", 22)
	scoreboard.add_child(columns)
	for count: int in [ceili(Arena.MAX_ACTORS / 2.0), floori(Arena.MAX_ACTORS / 2.0)]:
		var rows := VBoxContainer.new()
		rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rows.add_theme_constant_override("separation", 1)
		columns.add_child(rows)
		for index in range(count + 1):
			var row := HBoxContainer.new()
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rows.add_child(row)
			var cells := []
			for column in range(4):
				var cell := label(["Боец", "Убийства", "Смерти", "Ассисты"][column] if index == 0 else "")
				cell.add_theme_font_size_override("font_size", 16)
				cell.custom_minimum_size.x = 150 if column == 0 else 74
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if column == 0 else HORIZONTAL_ALIGNMENT_CENTER
				cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row.add_child(cell)
				cells.append(cell)
			if index > 0:
				score_rows.append([row, cells])
	scoreboard.hide()

func update_scoreboard(actors: Dictionary, own: int) -> void:
	var order := Rules.standings(actors, match_mode != Rules.DEATHMATCH, match_mode != Rules.CONQUEST)
	for index in range(score_rows.size()):
		var row: Array = score_rows[index]
		row[0].visible = index < order.size()
		if index >= order.size():
			continue
		var id: int = order[index]
		var actor: Dictionary = actors[id]
		var cells: Array = row[1]
		var rank := "%d. " % (index + 1) if match_mode == Rules.DEATHMATCH else ""
		cells[0].text = "%s%s%s %02d" % [rank, "• " if id == own else "", "Бот" if id < 0 else "Боец", actor.number]
		cells[0].modulate = (Color.WHITE if id == own else NEUTRAL) if match_mode == Rules.DEATHMATCH else TEAM_COLORS[actor.team]
		cells[1].text = str(actor.kills)
		cells[2].text = str(actor.deaths)
		cells[3].text = str(actor.assists)

func make_deploy_interface(root: Control) -> void:
	hud.add_child(deploy_button)
	deploy_button.text = "Снаряжение"
	deploy_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	deploy_button.position += Vector2(26, -115)
	deploy_button.pressed.connect(func() -> void: deploy_panel.visible = not deploy_panel.visible)
	deploy_button.hide()
	hud.add_child(team_button)
	team_button.text = "Команда"
	team_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	team_button.position += Vector2(157, -115)
	team_button.pressed.connect(func() -> void:
		deploy_panel.show()
		team_picker.grab_focus()
	)
	team_button.hide()
	hud.add_child(spawn_map_button)
	spawn_map_button.text = "Точка высадки"
	spawn_map_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	spawn_map_button.position += Vector2(255, -115)
	spawn_map_button.pressed.connect(func() -> void:
		deploy_panel.hide()
		toggle_tactical(not tactical_open))
	spawn_map_button.hide()
	hud.add_child(spawn_now_button)
	spawn_now_button.text = "Высадиться"
	spawn_now_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	spawn_now_button.position += Vector2(420, -115)
	spawn_now_button.pressed.connect(func() -> void: get_parent().request_deploy())
	spawn_now_button.hide()
	root.add_child(deploy_panel)
	deploy_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	deploy_panel.position += Vector2(25, -136)
	var kit := VBoxContainer.new()
	kit.custom_minimum_size.x = 250
	deploy_panel.add_child(kit)
	team_picker.tooltip_text = "Команда при высадке"
	team_picker.add_item("Текущая команда")
	team_picker.add_item("Синие", 10)
	team_picker.add_item("Красные", 11)
	team_picker.item_selected.connect(func(_index: int) -> void: sync_spawn_selection())
	kit.add_child(team_picker)
	for index in range(Equipment.DEFAULT.size()):
		if index == 2:
			kit.add_child(label("%s · %s" % [Preferences.binding_text("knife"), Equipment.NAMES[Equipment.KNIFE]]))
		kit.add_child(label(Equipment.SLOT_NAMES[index]))
		var picker := OptionButton.new()
		for weapon: int in Equipment.SLOTS[index]:
			picker.add_item(Equipment.NAMES[weapon], weapon)
		weapon_pickers.append(picker)
		kit.add_child(picker)
	var close := Button.new()
	close.text = "Закрыть"
	close.pressed.connect(deploy_panel.hide)
	kit.add_child(close)
	deploy_panel.hide()

func show_rooms(listings: Array) -> void:
	room_list.clear()
	for entry: Array in listings:
		var listed_map := int(entry[5] if entry.size() > 5 else entry[4])
		if listed_map < 0 or listed_map >= Arena.MAP_NAMES.size():
			continue
		var mode := clampi(int(entry[6]), 0, Rules.NAMES.size() - 1) if entry.size() > 6 else Rules.CONQUEST
		var capacity := int(entry[7]) if entry.size() > 7 else Arena.MAX_ACTORS
		var index := room_list.add_item("%s · %s · %s · %d/%d" %
			[entry[0], Arena.MAP_NAMES[listed_map], Rules.SHORT_NAMES[mode], entry[1], capacity])
		room_list.set_item_tooltip(index, "%s · %d игроков · %d ботов" % [Rules.NAMES[mode], entry[1], entry[2]])
		room_list.set_item_metadata(index, entry[0])
	var status_text := "Открытых комнат пока нет" if room_list.item_count == 0 else "Двойной щелчок для входа"
	room_list_status.text = status_text if get_parent().connected else "Список появится после подключения"

func join_room(token: String) -> void:
	if get_parent().connected:
		get_parent().room_request.rpc_id(1, 2, token, 0, 0, Rules.JOIN_CAPABILITY, Arena.LOBBY_PROTOCOL)

func create_room() -> void:
	var allowed := 0
	for index in range(slot_checks.size()):
		if slot_checks[index].button_pressed:
			allowed |= 1 << index
	if (allowed & 3) == 0:
		status.text = "Включите основное или второе оружие"
		return
	var settings := "%d:%d" % [mode_picker.selected, int(round_minutes.value)]
	get_parent().room_request.rpc_id(1, 1, settings, int(player_limit.value) - 1, int(respawn_seconds.value), allowed,
		Arena.LOBBY_PROTOCOL + map_picker.selected)

func selected_loadout() -> Array:
	var kit := []
	for picker: OptionButton in weapon_pickers:
		kit.append(picker.get_selected_id())
	return kit

func selected_team() -> int:
	if match_mode == Rules.DEATHMATCH:
		return -1
	return -1 if team_picker.selected <= 0 else team_picker.get_selected_id() - 10

func selected_spawn() -> int:
	return spawn_choice if Rules.uses_flags(match_mode) else Arena.SPAWN_AUTO

func choose_spawn(point: int) -> void:
	spawn_choice = point
	sync_spawn_selection()

func sync_spawn_selection() -> void:
	var picked_team := selected_team()
	var team := deploy_team if picked_team < 0 else picked_team
	if spawn_choice >= 0 and not full_map.flag_available(spawn_choice, team):
		spawn_choice = Arena.SPAWN_BASE
	full_map.set_spawn_mode(team if awaiting_deploy and tactical_open and Rules.uses_flags(match_mode) else -1, spawn_choice)
	var site := ""
	if spawn_choice >= 0:
		site = "Флаг " + char(65 + spawn_choice)
	elif spawn_choice == Arena.SPAWN_BASE:
		site = "База"
	var name := "Точка высадки" if site.is_empty() else site
	if spawn_map_button.text != name:
		spawn_map_button.text = name

func toggle_tactical(open: bool) -> void:
	tactical_open = open
	full_map.visible = open
	minimap.visible = not open
	sync_spawn_selection()

func label(value: String) -> Label:
	var result := Label.new()
	result.text = value
	return result

func panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#14282e")
	style.set_corner_radius_all(8)
	style.content_margin_top = 23
	style.content_margin_bottom = 23
	style.content_margin_left = 25
	style.content_margin_right = 25
	return style

func set_status(message: String, online: bool, busy: bool = false) -> void:
	status.text = message
	create_button.disabled = not online
	join_button.disabled = not online
	connect_button.disabled = online or busy

func refresh_fps(delta: float) -> void:
	fps_refresh -= delta
	if fps_refresh <= 0.0:
		fps_refresh = 0.5
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()

func set_ping(milliseconds: int = -1) -> void:
	ping_label.text = "Пинг: —" if milliseconds < 0 else "Пинг: %d мс" % milliseconds

func connect_clicked() -> void:
	if address.text.strip_edges().is_empty():
		return
	set_status("Подключение…", false, true)
	get_parent().connect_to_server(address.text.strip_edges(), int(port.value))

func enter_room(token: String, allowed: int, kit: Array, selected_map: int) -> void:
	glass_bits.clear()
	load_map(selected_map)
	menu.hide()
	hud.show()
	room_label.text = Arena.MAP_NAMES[selected_map] + " · " + token
	team_picker.select(0)
	for index in range(weapon_pickers.size()):
		var picker := weapon_pickers[index]
		picker.select(picker.get_item_index(Equipment.selection(kit, index)))
		picker.disabled = (allowed & (1 << index)) == 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func leave_room() -> void:
	set_match_mode(Rules.CONQUEST)
	action_command = 0
	action_weapon = -1
	action_sequence = 0
	dual_left = false
	action_phase = 1.0
	flash_visual_left = 0.0
	flash_audio_left = 0.0
	update_flash(0.0)
	sync_packs({}, 0)
	team_button.hide()
	spawn_map_button.hide()
	spawn_now_button.hide()
	spawn_choice = Arena.SPAWN_AUTO
	repair_bar.hide()
	toggle_tactical(false)
	menu.show()
	hud.hide()
	scoreboard.hide()
	awaiting_deploy = false
	deploy_panel.hide()
	deploy_button.hide()
	pause_panel.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for model: Node3D in models.values():
		model.queue_free()
	models.clear()
	for quad: Node3D in quad_models.values():
		quad.queue_free()
	quad_models.clear()
	visible_quads.clear()
	for item: Array in effects:
		item[0].queue_free()
	effects.clear()
	bullet_marks.clear()
	for voice in remote_gun_audio:
		voice.stop()
	for shell: Array in shells:
		shell[0].queue_free()
	shells.clear()
	for projectile: Array in projectiles.values():
		projectile[0].queue_free()
	projectiles.clear()
	predicted_shots.clear()
	for blast: Array in blasts:
		blast[0].queue_free()
	blasts.clear()
	blood.clear_match()
	pending_pools.clear()
	throw_gestures.clear()
	knife_gestures.clear()
	for id: int in ragdolls.keys():
		remove_ragdoll(id)
	for grenade: Node3D in grenade_models.values():
		grenade.queue_free()
	grenade_models.clear()
	for cloud: Node3D in zone_models.values():
		cloud.queue_free()
	zone_models.clear()
	for fire: Node3D in body_fires.values():
		fire.queue_free()
	body_fires.clear()
	burn_glow = 0.0
	damage_material.set_shader_parameter("burn", burn_glow)
	for flag: MeshInstance3D in flags:
		flag.material_override.albedo_color = NEUTRAL
	announcement.text = ""
	announcement_left = 0.0
	voice_player.stop()
	voice_queue.clear()
	lean_view = 0.0
	knock_view = 0.0
	knock_life = 0
	reload_progress = 0.0
	sprint_pose = 0.0
	landing_pose = 0.0
	previous_grounded = true
	previous_vertical = 0.0
	weapon_transition.reset()
	aim_weight = 0.0
	gait_weight = 0.0
	jump_pose = 0.0
	damage_left = 0.0
	hurt_time = 0.0
	hit_left = 0.0
	for entry: Array in feed_entries:
		entry[0].queue_free()
	feed_entries.clear()
	killer_id = 0
	killer_name = ""
	death_time = 0.0
	death_caption.hide()
	damage_material.set_shader_parameter("intensity", 0.0)
	overview()

func style_primary(button: Button) -> void:
	for pair in [["normal","#216468"],["hover","#2c797b"],["pressed","#184c51"],["disabled","#273c41"]]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(pair[1])
		style.set_corner_radius_all(4)
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		style.content_margin_left = 12
		style.content_margin_right = 12
		button.add_theme_stylebox_override(pair[0],style)

func make_settings_button() -> Button:
	var button := Button.new()
	button.text = "Настройки"
	button.pressed.connect(func():
		settings_panel.refresh()
		settings_panel.show()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	return button

func restore_pointer() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu.visible or pause_panel.visible or awaiting_deploy else Input.MOUSE_MODE_CAPTURED

func apply_preferences() -> void:
	for entry in [[&"Master","master"],[world_audio_bus,"effects"],[radio_bus,"radio"]]:
		var bus := AudioServer.get_bus_index(entry[0])
		if bus >= 0:
			var volume: float = Preferences.values[entry[1]] / 100.0
			AudioServer.set_bus_mute(bus,volume <= 0.0)
			AudioServer.set_bus_volume_db(bus,linear_to_db(maxf(volume,0.001)))
	sun.shadow_enabled = Preferences.values.shadows
	fps_label.visible = Preferences.values.fps
	Engine.max_fps = int(Preferences.values.fps_limit)
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if Preferences.values.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)

func make_quit_button() -> Button:
	var button := Button.new()
	button.text = "Выйти из игры"
	button.pressed.connect(func() -> void:
		if multiplayer.has_multiplayer_peer():
			multiplayer.multiplayer_peer.close()
		get_tree().quit())
	return button

func toggle_pause() -> void:
	pause_panel.visible = not pause_panel.visible
	if pause_panel.visible:
		deploy_panel.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause_panel.visible or awaiting_deploy else Input.MOUSE_MODE_CAPTURED

func set_match_mode(mode: int) -> void:
	if mode == match_mode:
		return
	match_mode = mode
	if is_instance_valid(flag_markers):
		flag_markers.visible = Rules.uses_flags(mode)
	minimap.show_flags = Rules.uses_flags(mode)
	full_map.show_flags = Rules.uses_flags(mode)
	minimap.show_allies = mode != Rules.DEATHMATCH
	full_map.show_allies = mode != Rules.DEATHMATCH
	if not get_parent().room_code.is_empty():
		room_label.text = "%s · %s · %s" % [Arena.MAP_NAMES[map_id], Rules.NAMES[mode], get_parent().room_code]
	team_picker.visible = mode != Rules.DEATHMATCH
	team_button.visible = awaiting_deploy and mode != Rules.DEATHMATCH
	spawn_map_button.visible = awaiting_deploy and Rules.uses_flags(mode)
	sync_spawn_selection()

func update_hud(actor: Dictionary, score: Vector2i, objectives: Array, winner: int, seconds_left: int,
		team_deaths: Vector2i, podium: Array) -> void:
	minimap.objectives = objectives
	full_map.objectives = objectives
	deploy_team = actor.team
	team_picker.set_item_text(0, "Текущая · " + ("Синие" if actor.team == 0 else "Красные"))
	var clock := "%02d:%02d" % [floori(seconds_left / 60.0), seconds_left % 60]
	match match_mode:
		Rules.DEATHMATCH:
			scores.text = "%d У / %d С    %s" % [actor.kills, actor.deaths, clock]
		Rules.TEAM_DEATHMATCH:
			scores.text = "%d:%d    %s    %d:%d" % [score.x, team_deaths.x, clock, score.y, team_deaths.y]
		_:
			scores.text = "%d   /   %d    %s" % [score.x, score.y, clock]
	health_label.text = "%d HP" % actor.hp
	health_label.modulate = Color.WHITE if match_mode == Rules.DEATHMATCH else TEAM_COLORS[actor.team]
	update_weapon_label(actor)
	var ready_menu: bool = actor.hp <= 0 and winner < 0
	if awaiting_deploy != ready_menu:
		awaiting_deploy = ready_menu
		deploy_button.visible = ready_menu
		team_button.visible = ready_menu and match_mode != Rules.DEATHMATCH
		spawn_map_button.visible = ready_menu and Rules.uses_flags(match_mode)
		spawn_now_button.visible = ready_menu
		spawn_choice = Arena.SPAWN_AUTO
		if not ready_menu and tactical_open:
			toggle_tactical(false)
		deploy_panel.visible = ready_menu and actor.waiting and not pause_panel.visible
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if ready_menu or pause_panel.visible or settings_panel.visible else Input.MOUSE_MODE_CAPTURED
	if ready_menu:
		spawn_now_button.disabled = actor.respawn_left > 0
		sync_spawn_selection()
	middle.text = ""
	if winner == Rules.FREE_FOR_ALL_RESULT:
		var results := PackedStringArray(["ИТОГИ МАТЧА"])
		for result: Array in podium:
			results.append("%d. %s %02d · %.2f К/Д" % [results.size(), "Бот" if result[0] < 0 else "Боец",
				result[1], float(result[2]) / maxi(1, result[3])])
		results.append("Следующий раунд через %d с" % seconds_left)
		middle.text = "\n".join(results)
	elif winner >= 0:
		var result := "НИЧЬЯ" if winner == 2 else ("ПОБЕДА" if winner == actor.team else "ПОРАЖЕНИЕ")
		middle.text = "%s\nСледующий раунд через %d с" % [result, seconds_left]
	elif actor.hp <= 0:
		var prompt := "ЛКМ — высадиться"
		if Rules.uses_flags(match_mode):
			prompt = "Выберите точку или нажмите «Высадиться»" if tactical_open else "ЛКМ — высадиться · %s — выбор точки" % Preferences.binding_text("map")
		middle.text = prompt if actor.respawn_left == 0 else "Высадка через %.1f с" % (actor.respawn_left / 60.0)
	elif actor.down > 0:
		middle.text = "Оглушён" if actor.quiet_ticks >= Arena.SETTLE_START else "Сбит с ног"
	elif actor.recover > 0:
		middle.text = "Подъём"
	for index in range(objective_labels.size()):
		objective_labels[index].visible = Rules.uses_flags(match_mode) and index < objectives.size()
	for index in range(objectives.size()):
		var objective: Array = objectives[index]
		var team: int = objective[0]
		var color: Color = TEAM_COLORS[team] if team >= 0 else NEUTRAL
		flags[index].material_override.albedo_color = color
		var indicator := objective_labels[index]
		indicator.text = "%s %02d%%" % [char(65 + index), roundi(absf(objective[1]) * 100)]
		if map_id == Arena.DISTRICT:
			indicator.text = char(65+index) if absf(objective[1]) in [0.0,1.0] else indicator.text
		indicator.modulate = color

func update_weapon_label(actor: Dictionary) -> void:
	var name_text: String = Equipment.NAMES[actor.weapon]
	if actor.weapon == Equipment.VSS and get_parent().supports_fire_mode:
		name_text += " · %s [%s]" % ["Авто" if actor.vss_auto else "Одиночный",Preferences.binding_text("fire_mode")]
	elif actor.weapon == Equipment.GLOCK and get_parent().supports_fire_mode:
		name_text += " · %s [%s]" % ["Очередь по 3" if actor.glock_burst else "Одиночный",Preferences.binding_text("fire_mode")]
	elif actor.weapon == Equipment.REVOLVER:
		name_text += " · %s [%s]" % ["Быстрый" if actor.get("fan",false) else "Удерживай " + Preferences.binding_text("fire"),Preferences.binding_text("fire_mode")]
	var ammo_text := str(actor.ammo) if actor.weapon in Equipment.THROWN else "%d / %d" % [actor.ammo, actor.reserve]
	if actor.weapon == Equipment.KNIFE:
		ammo_text = "%s удар  ·  %s укол" % [Preferences.binding_text("fire"), Preferences.binding_text("aim")]
	elif actor.weapon == Equipment.DRILL:
		ammo_text = "%s — ремонт" % Preferences.binding_text("fire")
	if actor.reload:
		ammo_text = "перезарядка"
	weapon_label.text = "%s\n%s   ·   Гранаты %d" % [name_text, ammo_text, actor.grenades_left]

func render_match(local: Dictionary, yaw: float, pitch: float, offset: Vector3,
		previous: Dictionary, next: Dictionary, blend: float, own: int, delta: float) -> void:
	minimap.track(local, yaw, next, own)
	if tactical_open:
		full_map.track(local, yaw, next, own)
	for id: int in throw_gestures.keys():
		var gesture: Array = throw_gestures[id]
		gesture[1] += delta
		if gesture[1] >= Grenade.GESTURE_SECONDS:
			throw_gestures.erase(id)
	for id: int in knife_gestures.keys():
		var strike: Array = knife_gestures[id]
		strike[1] += delta
		if strike[1] >= Knife.duration(strike[0], true) * Arena.TICK:
			knife_gestures.erase(id)
	var p: Vector3 = local.p
	var fallen: bool = local.hp <= 0 or local.down > 0
	var recovery: bool = local.recover > 0
	var down_view := fallen or recovery
	if knock_life != local.life:
		if knock_life != 0:
			killer_id = 0
			killer_name = ""
			death_time = 0.0
		knock_life = local.life
		weapon_transition.reset(local.weapon)
		knock_view = 0.0
		knock_center = p + Vector3.UP
		landing_pose = 0.0
		previous_grounded = true
		remove_ragdoll(own)
	if knock_view == 0.0:
		knock_center = p + Vector3.UP
	knock_view = lerpf(knock_view, 1.0 if down_view else 0.0,
		1.0 - exp(-delta * (24.0 if down_view else 12.0)))
	if knock_view < 0.005:
		knock_view = 0.0
	var local_model := render_soldier(own, local, p, yaw, delta, false)
	var driving: bool = local.mount > 0 and local.seat == 0
	if not driving:
		quad_camera_reach = 1.0
	local_model.visible = not fallen and not ragdolls.has(own) and (driving or knock_view > 0.30)
	sync_body_fire(own, local, local_model, driving or knock_view > 0.30)

	camera_height = lerpf(camera_height, Arena.actor_eye(local),
		1.0 - exp(-delta * 18.0))
	lean_view = lerpf(lean_view, local.lean if not down_view else 0.0, 1.0 - exp(-delta * 16.0))
	var lateral := Vector3.RIGHT.rotated(Vector3.UP, yaw) * lean_view * 0.43
	camera.position = p + offset + Vector3.UP * camera_height + lateral
	recoil *= exp(-delta * 15.0)
	camera.rotation = Vector3(pitch, yaw, lean_view * -0.15)
	if local.waiting:
		overview()
	elif driving:
		var center := p + offset + Vector3.UP * 1.20
		var arm := Vector3(0, 1.20, 3.95).rotated(Vector3.UP, yaw)
		var clear := Arena.world_hit(center, center + arm, 0.14)
		var reach := maxf(0.0, (center.distance_to(clear) - 0.10) / arm.length())
		quad_camera_reach = minf(reach, lerpf(quad_camera_reach, reach, 1.0 - exp(-delta * 7.0)))
		camera.position = center + arm * quad_camera_reach
		camera.look_at(center + Arena.direction(yaw, pitch) * 1.6)
		if visible_quads.has(local.mount):
			camera.rotate_object_local(Vector3.BACK, float(visible_quads[local.mount].roll) * 0.16)
	elif knock_view > 0:
		move_knock_camera(own, local_model, yaw, delta)
	elif local.mount < 0:
		camera.position = Arena.turret_eye(p, yaw, pitch)
		if gun_models.has(local.mount):
			gun_models[local.mount].rotation = Vector3(pitch, yaw, 0)
	var weapon_ready: bool = not driving and not down_view and knock_view < 0.26 and local.ladder == 0
	animate_climb_hands(local, delta)
	var gesture: Array = throw_gestures.get(own, [])
	var aiming := animate_first_person(local, weapon_ready, gesture, delta)
	interaction_hint.text = ""
	repair_bar.hide()
	if local.hp > 0 and map_id != 0:
		if local.ladder != 0:
			interaction_hint.text = "%s / %s — вверх / вниз  ·  %s — спрыгнуть" % [Preferences.binding_text("forward"),Preferences.binding_text("back"),Preferences.binding_text("jump")]
		elif local.mount > 0:
			var quad: Dictionary = visible_quads.get(local.mount, {})
			var health := roundi(float(quad.get("hp", 0)) * 100.0 / 280.0)
			interaction_hint.text = "Квадроцикл %d%%  ·  %s — выйти" % [health,Preferences.binding_text("use")]
			if driving:
				interaction_hint.text += "  ·  %s — тормоз" % Preferences.binding_text("jump")
		elif local.mount < 0:
			interaction_hint.text = "%s — покинуть пулемёт" % Preferences.binding_text("use")
		else:
			if Arena.ladder_at(p, true) > 0:
				interaction_hint.text = "Спиной к краю  ·  S — спуститься"
			elif Arena.ladder_at(p, false) > 0:
				interaction_hint.text = "W — подняться по лестнице"
			var quad_score := INF
			var eye := Arena.sight_position(local, yaw)
			var look := Arena.direction(yaw, pitch)
			for quad: Dictionary in visible_quads.values():
				var rightable := VehiclePhysics.can_right(quad)
				if not rightable and (not VehiclePhysics.can_board(quad) or (quad.driver != 0 and quad.passenger != 0)):
					continue
				var score := VehiclePhysics.use_score(quad, p, eye, look)
				if score < quad_score:
					quad_score = score
					var action := "поставить квадроцикл на колёса" if rightable else ("сесть пассажиром" if quad.driver != 0 else "сесть за руль")
					interaction_hint.text = "%s — %s" % [Preferences.binding_text("use"), action]
			if not is_finite(quad_score):
				for gun: Vector3 in Arena.gun_mounts():
					if p.distance_squared_to(gun) < 9:
						interaction_hint.text = "%s — занять пулемёт" % Preferences.binding_text("use")
						break
	if weapon_ready and local.weapon == Equipment.DRILL:
		show_repair_progress(local, yaw, pitch)
	death_caption.visible = local.hp <= 0 and killer_id != 0
	if death_caption.visible:
		var before: Dictionary = previous.get(killer_id, {})
		var current: Dictionary = next.get(killer_id, {})
		var focus := killer_focus
		if not current.is_empty() and current.hp > 0:
			var standing := Arena.sight_position(current, current.yaw) - Vector3.UP * 0.24
			if not before.is_empty() and before.life == current.life:
				var old := Arena.sight_position(before, before.yaw) - Vector3.UP * 0.24
				standing = old.lerp(standing, blend)
			focus = standing
		focus_killer(focus, delta)
	camera.position = Arena.clear_camera_ground(camera.position)

	for index in range(feed_entries.size() - 1, -1, -1):
		var entry: Array = feed_entries[index]
		entry[1] -= delta
		entry[0].modulate.a = minf(1.0, entry[1] * 2.5)
		if entry[1] <= 0.0:
			entry[0].queue_free()
			feed_entries.remove_at(index)

	for id: int in next:
		if id == own:
			continue
		var actor: Dictionary = next[id]
		var before: Dictionary = previous.get(id, actor)
		if before.life != actor.life:
			before = actor
		var pose := actor.duplicate()
		if match_mode == Rules.DEATHMATCH:
			pose.team = 1
		if before.has("bones") and actor.has("bones"):
			pose.bones = []
			for i in actor.bones.size():
				pose.bones.append(before.bones[i].interpolate_with(actor.bones[i],blend))
		pose.pitch = lerpf(before.pitch, actor.pitch, blend)
		pose.lean = lerpf(before.lean, actor.lean, blend)
		pose.p = before.p.lerp(actor.p, blend)
		pose.v = lerpf(before.v, actor.v, blend)
		if actor.recover > 0 or before.recover > 0 and actor.down == 0:
			var start: float = before.recover if before.down == 0 else Arena.GET_UP_TICKS
			pose.recover = lerpf(start, actor.recover, blend)
		var model := render_soldier(id, pose, before.p.lerp(actor.p, blend),
			lerp_angle(before.yaw, actor.yaw, blend), delta)
		sync_body_fire(id, pose, model, model.position.distance_squared_to(camera.position) < 48.0 * 48.0)
	for id: int in models.keys():
		if id != own and not next.has(id):
			models[id].queue_free()
			models.erase(id)
			remove_ragdoll(id)
			if body_fires.has(id):
				body_fires[id].queue_free()
				body_fires.erase(id)
	for id: int in pending_pools.keys():
		var pending: Array = pending_pools[id]
		pending[1] += delta
		var at: Vector3 = pending[0]
		if ragdolls.has(id):
			var torso := ragdolls[id][0].get_child(0) as RigidBody3D
			if pending[1] < 1.85 and (pending[1] < 0.70 or torso.linear_velocity.length_squared() > 0.9):
				continue
			at = torso.global_position + Vector3.UP * 0.16
		elif pending[1] < 0.55:
			continue
		blood.pool_below(at, randf_range(0.66, 0.92), 10.0)
		pending_pools.erase(id)

	damage_left = move_toward(damage_left, 0.0, delta * (0.42 + damage_left * 0.65))
	hurt_time = move_toward(hurt_time, 0.0, delta * 1.25)
	hit_left = maxf(0, hit_left - delta)
	damage_material.set_shader_parameter("intensity", damage_left)
	burn_glow = move_toward(burn_glow, 1.0 if local.burning and not local.waiting else 0.0, delta * 4.0)
	damage_material.set_shader_parameter("burn", burn_glow)
	crosshair.impact = hit_left
	crosshair.aimed = aiming and local.weapon != Equipment.DUAL
	var angular_spread := Equipment.spread(local.weapon, aiming, local.stance, local.planar.length(),
		not Arena.grounded_at(p, local.v), local.kick,local.pressure,local.get("fan",false))
	crosshair.spread = lerpf(crosshair.spread, clampf(angular_spread * 215.0, 0.0, 21.0), minf(delta * 16.0, 1.0))
	crosshair.show_aim = weapon_ready and not local.sprint and gesture.is_empty()
	crosshair.hurt = hurt_time
	var source := Vector3(-sin(damage_heading), 0.0, -cos(damage_heading))
	var forward := -camera.global_basis.z.slide(Vector3.UP).normalized()
	var right := forward.cross(Vector3.UP)
	crosshair.hurt_angle = Vector2(source.dot(right), -source.dot(forward)).angle()
	crosshair.visible = weapon_ready or hurt_time > 0.0
	crosshair.queue_redraw()
	update_flash(delta)
	announcement_left = maxf(0.0, announcement_left - delta)
	announcement.modulate.a = minf(1.0, announcement_left * 4.0)
	animate_projectiles(delta)
	animate_shells(delta)
	for index in range(effects.size() - 1, -1, -1):
		effects[index][1] -= delta
		if effects[index][1] <= 0:
			effects[index][0].queue_free()
			effects.remove_at(index)
	for index in range(blasts.size() - 1, -1, -1):
		var item: Array = blasts[index]
		item[1] += delta
		var mesh: MeshInstance3D = item[0]
		var age: float = item[1]
		mesh.material_override.set_shader_parameter("progress",minf(1,age/0.55))
		if age >= 0.55:
			mesh.queue_free()
			blasts.remove_at(index)

func begin_throw(id: int, weapon: int, elapsed: float, short: bool = false) -> void:
	throw_gestures[id] = [weapon, elapsed, short]

func sync_weapon_cycle(weapon: int, remaining: int, ack: int, sequence: int, left: bool) -> void:
	if ack < action_command:
		return
	if action_sequence != sequence or action_weapon != weapon:
		action_clicks = 0
	action_weapon = weapon
	action_sequence = sequence
	dual_left = left
	action_phase = clampf(1.0 - float(remaining) / maxf(1, Equipment.COOLDOWN[weapon]), 0.0, 1.0)

func animate_first_person(actor: Dictionary, weapon_ready: bool, gesture: Array, delta: float) -> bool:
	var p: Vector3 = actor.p
	var speed: float = actor.planar.length()
	var grounded: bool = actor.mount == 0 and Arena.grounded_at(p, actor.v)
	var vertical: float = actor.v
	var throwing := not gesture.is_empty()
	var throw_time := float(gesture[1]) if throwing else 1.0
	var hand_throw := throwing and throw_time < 0.30
	var old_shown := weapon_transition.shown
	var old_phase := weapon_transition.phase
	weapon_transition.update(actor.weapon, Equipment.equip_ticks(actor.weapon), actor.equip_remaining, delta)
	var shown: int = weapon_transition.shown
	var switching: float = weapon_transition.lowered()
	var use_weapon: bool = shown == actor.weapon and weapon_transition.phase > 0.89
	var held := weapons[shown]
	var sidearm := Equipment.slot_for(shown) == 1
	var manual_cycle := shown in Equipment.MANUAL_ACTIONS
	var cycle := action_phase if action_weapon == shown else 1.0
	var cycle_pose := (1.0 - cycle) if not manual_cycle else (1.0 - smoothstep(0.72, 1.0, cycle))
	if old_shown >= 0 and shown != old_shown and weapon_ready:
		play_local_sound(7, -23.5)
	elif old_phase < 0.84 and weapon_transition.phase >= 0.84 and weapon_ready:
		play_local_sound(7, -27.0)
	sprint_pose = lerpf(sprint_pose, 1.0 if actor.sprint and weapon_ready else 0.0,
		1.0 - exp(-delta * (12.0 if actor.sprint else 23.0)))
	landing_pose *= exp(-delta * 9.0)
	if weapon_ready and grounded and not previous_grounded and previous_vertical < -1.0:
		landing_pose = clampf(-previous_vertical / 6.0, 0.0, 1.0)
		play_local_sound(6, lerpf(-28.5, -19.0, landing_pose))
	var in_air := 0.0 if grounded or actor.mount != 0 else clampf(vertical / 6.0, -0.75, 0.9)
	jump_pose = lerpf(jump_pose, in_air, 1.0 - exp(-delta * 11.0))
	previous_grounded = grounded
	previous_vertical = actor.v
	var aiming: bool = Preferences.pressed("aim") and not pause_panel.visible and not settings_panel.visible \
		and weapon_ready and use_weapon and not throwing and actor.weapon not in Equipment.TOOLS \
		and actor.mount >= 0 and not actor.reload and sprint_pose < 0.18
	if actor.weapon in Equipment.SNIPERS and cycle < 1.0:
		aiming = false
	aim_weight = lerpf(aim_weight, 1.0 if aiming else 0.0, 1.0 - exp(-delta * (20.0 if aiming else 26.0)))
	scope.visible = aiming and aim_weight > 0.70 and actor.weapon in Equipment.SCOPED
	var aimed_fov := 23.0 if actor.weapon == Equipment.AWP else (43.0 if actor.weapon == Equipment.VSS else (32.0 if scope.visible else 62.0))
	var travel_fov: float = actor.planar.length() * 0.34 if actor.mount > 0 and actor.seat == 0 else sprint_pose * 4.0
	camera.fov = lerpf(camera.fov, aimed_fov if aiming else float(Preferences.values.fov) + travel_fov, 1.0 - exp(-delta * 14.0))
	var step_before := floori(step_phase / PI)
	if grounded and weapon_ready:
		step_phase += delta * speed * lerpf(1.95, 1.76, sprint_pose)
		if speed > 1.8 and floori(step_phase / PI) != step_before:
			play_local_sound(6, -23.0 + sprint_pose * 2.2)
	gait_weight = lerpf(gait_weight, clampf(speed / Arena.SPRINT_SPEED, 0.0, 1.0) if grounded else 0.0,
		1.0 - exp(-delta * 12.0))
	var swing := sin(step_phase) * gait_weight
	var lift := (sin(step_phase * 2.0 - 0.53) * 0.82 + cos(step_phase * 4.0) * 0.18) * gait_weight
	if knock_view == 0.0:
		camera.position.y += lift * lerpf(0.009, 0.022, sprint_pose) * (1.0 - aim_weight * 0.65) - landing_pose * 0.048
		camera.rotation.z += swing * sprint_pose * 0.012 * (1.0 - aim_weight)
	var previous_reload := reload_progress
	reload_progress = advance_reload(actor, reload_progress, delta)
	reload_beats(actor.weapon, previous_reload, reload_progress)
	var presentation_pose := smoothstep(0.0, 0.22, reload_progress) * (1.0 - smoothstep(0.83, 1.0, reload_progress))
	var stowed := Vector3(0.29, -0.40, -0.29)
	var rest := Vector3(0.155, -0.20, -0.52) if sidearm else Arena.weapon_rest(false)
	if shown == Equipment.KNIFE:
		rest = Vector3(0.205, -0.12, -0.52)
	var carry_sprint := sprint_pose * 0.33 if shown == Equipment.KNIFE else sprint_pose
	var gun_pos := rest.lerp(stowed, carry_sprint)
	var bob := lerpf(0.020, 0.058, carry_sprint)
	gun_pos += Vector3(swing * bob, lift * bob * 0.57 - landing_pose * 0.104, recoil)
	gun_pos += Vector3(-0.027 * jump_pose, -0.055 * jump_pose, 0.031 * absf(jump_pose))
	Armory.sample(camera,"reload",reload_progress)
	gun_pos += gesture_pose.position
	var gun_rotation := Vector3(-0.54, 0.20, 0.39) * carry_sprint + gesture_pose.rotation
	Armory.sample(camera,"switch",weapon_transition.phase)
	gun_pos += gesture_pose.position
	gun_rotation += gesture_pose.rotation
	gun_rotation += Vector3(lift * 0.042, swing * -0.08, swing * 0.10) * sprint_pose
	gun_rotation.x += recoil * 0.34 - landing_pose * 0.14 - jump_pose * 0.12
	var sight := Vector3(0, 0, -0.41 if sidearm else -0.31) - Armory.aim_point(held, shown)
	var irons := smoothstep(0.10, 0.995, aim_weight)
	gun_pos = gun_pos.lerp(sight, irons)
	gun_pos.z += recoil * irons * 0.12
	cycle_pose *= lerpf(1.0, 0.38 if shown in Equipment.SHOTGUNS else 0.09, irons)
	gun_rotation *= 1.0 - irons
	if shown == Equipment.DUAL:
		gun_pos = Vector3(0, -0.19, -0.47).lerp(Vector3(0, -0.133, -0.51), irons)
		gun_pos += Vector3(swing * 0.009, lift * 0.009 - landing_pose * 0.07 - jump_pose * 0.038, 0)
		gun_pos.y -= switching * 0.34 + sprint_pose * 0.12
		gun_pos.y += presentation_pose * 0.062
		gun_rotation = Vector3(-0.49 * sprint_pose - 0.45 * switching + presentation_pose * 0.24, 0, 0)
		pose_dual_pistols(held, cycle, irons, presentation_pose, swing)
	else:
		Armory.sample(camera,"pump" if manual_cycle else "recoil",cycle_pose)
		gun_pos += gesture_pose.position
		gun_rotation += gesture_pose.rotation
	if hand_throw:
		Armory.sample(camera,"underhand" if gesture[2] else "throw",clampf(throw_time,0.0,1.0))
		gun_pos = gesture_pose.position
		gun_rotation = gesture_pose.rotation
	elif throwing:
		var recover := 1.0 - smoothstep(0.30, Grenade.GESTURE_SECONDS, throw_time)
		gun_pos += Vector3(0.11, -0.26, 0.06) * recover
		gun_rotation.z += 0.35 * recover
	var knife_guard := Transform3D.IDENTITY
	var steady_knife_guard := false
	if shown == Equipment.KNIFE and not throwing:
		var strike: Array = knife_gestures.get(multiplayer.get_unique_id(), [])
		var heavy := not strike.is_empty() and bool(strike[0])
		var length := Knife.duration(heavy, true) * Arena.TICK
		Armory.sample(held, "stab" if heavy else "slash", 0.0 if strike.is_empty() else clampf(strike[1] / length, 0.0, 1.0))
		var swing_pose := held.get_node("Swing") as Node3D
		gun_rotation += Vector3(0.18, 0.23, -0.32)
		steady_knife_guard = not heavy
		# The free hand stays in its own guard pose while the blade crosses the view.
		knife_guard = Transform3D(Basis.from_euler(gun_rotation), gun_pos)
		if steady_knife_guard and not strike.is_empty():
			var time: float = strike[1]
			var tuck := smoothstep(0.035, 0.12, time) * (1.0 - smoothstep(0.22, 0.38, time))
			knife_guard.origin += Vector3(-0.094, -0.051, 0.0) * tuck
		gun_pos += swing_pose.position
		gun_rotation += swing_pose.rotation
	var damping := 43.0 if shown == Equipment.KNIFE else 23.0
	weapon_model.position = weapon_model.position.lerp(gun_pos, 1.0 - exp(-delta * damping))
	weapon_model.rotation = weapon_model.rotation.lerp(gun_rotation, 1.0 - exp(-delta * damping))
	weapon_model.visible = weapon_ready and not scope.visible and actor.mount >= 0
	var display: int = gesture[0] if hand_throw else shown
	for slot in range(weapons.size()):
		var grenade := slot in Equipment.THROWN
		var count: int = actor.grenades_left if slot in Equipment.HAND_GRENADES else 0
		if slot in Equipment.PACKS:
			count = actor.supplies_left[slot - Equipment.AMMO_PACK]
		weapons[slot].visible = display == slot and (not grenade or count > 0 or hand_throw)
		if slot == display and grenade:
			for piece: Node3D in weapons[slot].get_meta("throw_shell"):
				piece.visible = not hand_throw or throw_time < Grenade.RELEASE_TICKS * Arena.TICK
	var empty: bool = shown == actor.weapon and actor.ammo == 0
	Armory.pose_reload(held, shown, reload_progress if use_weapon else 0.0, empty)
	if shown == Equipment.LAUNCHER:
		held.get_node("LoadedRound").visible = actor.ammo > 0 and use_weapon
	if shown == Equipment.DRILL and actor.repair_vehicle > 0:
		held.get_node("Chuck").rotate_z(delta * 38.0)
	if action_weapon == shown:
		action_phase = minf(1.0, action_phase + delta * 60.0 / maxf(1.0, Equipment.COOLDOWN[shown]))
	if reload_progress == 0.0:
		Armory.pose_action(held, shown, cycle, int(dual_left) if shown == Equipment.DUAL else action_sequence, empty)
		if manual_cycle and weapon_ready and cycle < 1.0:
			if cycle >= 0.44 and (action_clicks & 1) == 0:
				play_handling(shown, 2, Vector3.ZERO, true)
				action_clicks |= 1
			if cycle >= 0.87 and (action_clicks & 2) == 0:
				play_handling(shown, 3, Vector3.ZERO, true)
				action_clicks |= 2
	var hand := held.get_node_or_null("SupportHand") as Node3D
	if hand != null:
		var pull := smoothstep(0.12, 0.37, reload_progress) * (1.0 - smoothstep(0.65, 0.88, reload_progress))
		var release: float = weapon_transition.hand_release()
		hand.position = Vector3(0.07, -0.20, 0.20) * pull + Vector3(-0.16, -0.18, 0.17) * release
		hand.rotation = Vector3(-0.45, 0.20, -0.29) * pull + Vector3(-0.31, 0.33, -0.50) * release
		if shown == Equipment.KNIFE:
			hand.position += Vector3(-0.235, 0.015, 0.015)
			if steady_knife_guard:
				hand.global_transform = camera.global_transform * knife_guard * hand.transform
			elif not throwing:
				var swing_pose := held.get_node("Swing") as Node3D
				hand.position -= swing_pose.position * 0.64
			pose_knife_sleeves(held)
		elif shown == Equipment.NOVA and reload_progress == 0.0:
			var pump := held.get_node("ChargingPart") as Node3D
			hand.position += pump.position - Vector3(pump.get_meta("rest"))
	return aiming

func pose_knife_sleeves(model: Node3D) -> void:
	var sleeves: Array = model.get_meta("sleeves")
	for index in sleeves.size():
		var arm: MeshInstance3D = sleeves[index][0]
		var rest: Transform3D = sleeves[index][1]
		var size: float = sleeves[index][2]
		var side := -1.0 if index == 0 else 1.0
		var bottom := camera.to_global(Vector3(side * 0.27, -0.37, -0.17))
		var base := (arm.get_parent() as Node3D).to_local(bottom)
		var wrist := rest * Vector3(0.0, size, 0.0)
		var span := wrist - base
		var turn := Quaternion(rest.basis.y.normalized(), span.normalized())
		arm.transform = Transform3D((Basis(turn) * rest.basis).scaled_local(Vector3(1.0, span.length() / size, 1.0)), base)

func advance_reload(actor: Dictionary, previous: float, delta: float) -> float:
	if actor.reload_remaining <= 0:
		return 0.0
	var duration: float = Equipment.RELOAD[actor.weapon]
	var confirmed := 1.0 - float(actor.reload_remaining) / duration
	if actor.weapon in Equipment.SHOTGUNS and previous > confirmed + 0.17:
		return confirmed
	return clampf(previous + delta * 60.0 / duration, confirmed, minf(1.0, confirmed + 0.05))

func shell_inserted(at: Vector3, local_shot: bool) -> void:
	if local_shot:
		play_local_sound(8, -14.5)
	else:
		positional_sound(8, at, -24.0)

func render_soldier(id: int, actor: Dictionary, place: Vector3, facing: float, delta: float, audible: bool = true) -> Node3D:
	if models.has(id) and models[id].get_meta("team") != actor.team:
		models[id].queue_free()
		models.erase(id)
		remove_ragdoll(id)
	if not models.has(id):
		models[id] = new_soldier(actor.team)
	var model: Node3D = models[id]
	if actor.waiting:
		model.hide()
		return model
	var grounded_actor: bool = actor.hp <= 0 or actor.down > 0
	if model.get_meta("life", 0) != actor.life:
		model.set_meta("life", actor.life)
		model.set_meta("motion", InfantryMotion.new())
		var transition: RefCounted = model.get_meta("switch")
		transition.reset(actor.weapon)
		model.get_node("Rig").transform = Transform3D.IDENTITY
		model.remove_meta("recovery_heading")
		model.remove_meta("recovery_face_up")
		model.remove_meta("recovery_side")
		remove_ragdoll(id)
	model.position = place
	var remaining: float = actor.recover
	if remaining > 0.0 and not audible:
		remaining = minf(float(Arena.GET_UP_TICKS), remaining + 1.0 - Engine.get_physics_interpolation_fraction())
	var visual_recovery: bool = not grounded_actor and actor.recover > 0
	var waiting_for_landing := false
	if not grounded_actor and ragdolls.has(id):
		var assembly: Node3D = ragdolls[id][0]
		if visual_recovery or assembly.has_meta("visual_get_up") or assembly.has_meta("landing_wait"):
			var torso := assembly.get_child(0) as RagdollBody
			if not assembly.has_meta("remote") and not assembly.has_meta("visual_get_up") and not torso.freeze and float(assembly.get_meta("physical_rest", 0.0)) < Arena.DOWN_REST_TICKS * Arena.TICK:
				assembly.set_meta("landing_wait", true)
				waiting_for_landing = true
			if not waiting_for_landing:
				if not assembly.has_meta("visual_get_up"):
					var basis: Basis = torso.get_node("Skin").global_basis.orthonormalized()
					model.set_meta("recovery_face_up", (-basis.z).dot(Vector3.UP) > 0.18)
					model.set_meta("recovery_side", -1.0 if basis.x.dot(Vector3.UP) > 0.0 else 1.0)
					var direction := basis.y.slide(Vector3.UP)
					model.set_meta("recovery_heading", atan2(-direction.x, -direction.z) if direction.length_squared() > 0.1 else actor.fall_yaw)
				var previous := float(assembly.get_meta("visual_get_up", Arena.GET_UP_TICKS))
				remaining = maxf(0.0, previous - delta * 60.0)
				assembly.set_meta("visual_get_up", remaining)
				visual_recovery = true
	var turn := smoothstep(0.50, 0.96, 1.0 - remaining / Arena.GET_UP_TICKS)
	var heading := lerp_angle(float(model.get_meta("recovery_heading", actor.fall_yaw)), facing, turn) if visual_recovery else (0.0 if actor.ladder else facing)
	model.basis = Basis.looking_at(Arena.direction(heading, 0.0))
	if visual_recovery and not waiting_for_landing:
		pose_get_up(model, remaining, actor.planar.length(), delta)
		model.get_meta("weapon").hide()
	var detailed_body := not audible or place.distance_squared_to(camera.position) < 42.0 * 42.0
	if grounded_actor and (detailed_body or actor.has("bones")) and not ragdolls.has(id):
		ragdolls[id] = [make_ragdoll(actor, model, place), actor.life]
	if grounded_actor and ragdolls.has(id):
		update_ragdoll(ragdolls[id][0], actor, delta)
	elif grounded_actor:
		model.rotation.y = actor.fall_yaw
		pose_get_up(model, Arena.GET_UP_TICKS, 0.0, delta)
		model.get_meta("weapon").hide()
	elif ragdolls.has(id) and waiting_for_landing:
		update_ragdoll(ragdolls[id][0], actor, delta)
	elif ragdolls.has(id) and visual_recovery:
		var assembly: Node3D = ragdolls[id][0]
		if blend_ragdoll_to_stand(assembly, model, remaining, delta):
			remove_ragdoll(id)
	elif ragdolls.has(id):
		remove_ragdoll(id)
	model.visible = not ragdolls.has(id)
	var driving: bool = actor.mount > 0 and actor.seat == 0
	if not grounded_actor and driving:
		model.get_meta("weapon").hide()
	elif not grounded_actor and actor.ladder > 0:
		var rig: Node3D = model.get_node("Rig")
		var motion: RefCounted = model.get_meta("motion")
		motion.pose_ladder(rig, place, Forest.ladders[actor.ladder - 1], delta)
		model.get_meta("weapon").hide()
	elif not grounded_actor and actor.recover == 0:
		animate_soldier(model, actor, throw_gestures.get(id, []), delta, audible, knife_gestures.get(id, []))
	if actor.mount > 0 and visible_quads.has(actor.mount):
		var quad: Dictionary = visible_quads[actor.mount]
		model.position = VehiclePhysics.seat(quad, actor.seat == 1)
		if driving:
			model.basis = VehiclePhysics.orientation(quad)
		var rig: Node3D = model.get_node("Rig")
		rig.rotation = Vector3(-0.24 if driving else 0.10, 0.0, 0.0)
		# Tilt about the hips instead of the feet, keeping the pelvis on the saddle.
		rig.position = Vector3.UP*(0.515 if driving else 0.545) - rig.basis*Vector3.UP*0.88
		var motion: RefCounted = model.get_meta("motion")
		var handlebar := quad_models[actor.mount].get_node("Handlebar") as Node3D
		if driving:
			rig.get_node("Head").rotation = Vector3(clampf(actor.pitch * 0.28 + 0.15, -0.35, 0.40),
				clampf(angle_difference(quad.yaw, facing), -0.55, 0.55), 0.0)
			rig.get_node("Torso").rotation = Vector3.ZERO
			var throw_prop := rig.get_node_or_null("ArmRight/Forearm/ThrowProp") as Node3D
			if throw_prop != null:
				throw_prop.queue_free()
		for side: int in [-1, 1]:
			var left := side < 0
			var leg := rig.get_node("LegLeft" if left else "LegRight") as Node3D
			var shin := leg.get_node("Shin") as Node3D
			var foot_at: Vector3 = quad.p + VehiclePhysics.orientation(quad) * Vector3(side * 0.40, 0.04, 0.54 if not driving else -0.25)
			motion.solve_leg(rig, leg, shin, shin.get_node("Foot"), foot_at, 1.0)
			if driving:
				motion.hold_foregrip(rig, handlebar.to_global(VehicleModels.HANDLE_GRIP * side), 1.0, left)
	elif actor.mount < 0:
		var rig: Node3D = model.get_node("Rig")
		model.position = Arena.turret_operator(place, facing)
		rig.position.y = -0.16
		if gun_models.has(actor.mount):
			var gun: Node3D = gun_models[actor.mount]
			if audible:
				gun.rotation = Vector3(actor.pitch + actor.kick.y, facing + actor.kick.x, 0)
			var motion: RefCounted = model.get_meta("motion")
			motion.hold_foregrip(rig, gun.to_global(Vector3(-0.105, -0.065, 0.12)), 1.0)
			motion.hold_foregrip(rig, gun.to_global(Vector3(0.105, -0.065, 0.12)), 1.0, false)
	return model

func move_knock_camera(own: int, body: Node3D, yaw: float, delta: float) -> void:
	var torso: Node3D = body.get_node("Rig/Torso")
	if ragdolls.has(own):
		torso = ragdolls[own][0].get_child(0)
	var center := torso.get_global_transform_interpolated().origin + Vector3.UP * 0.21
	knock_center = knock_center.lerp(center, 1.0 - exp(-delta * 18.0))
	var pivot := knock_center + Vector3.UP * 0.19
	pivot.y = maxf(pivot.y, Arena.floor_height(pivot, pivot.y + 0.026, 0.0) + 0.20)
	var arm := Vector3(1.75, 1.02, 2.40).rotated(Vector3.UP, yaw)
	var chase := Arena.world_hit(pivot, pivot + arm)
	if chase.distance_squared_to(pivot) < 0.95:
		var alternate := Vector3(-1.75, 1.06, 2.35).rotated(Vector3.UP, yaw)
		var other := Arena.world_hit(pivot, pivot + alternate)
		if other.distance_squared_to(pivot) > chase.distance_squared_to(pivot):
			chase = other
	if chase.distance_squared_to(pivot) < 0.15:
		chase = pivot + Vector3.UP * 0.56
	else:
		chase = chase.move_toward(pivot, 0.13)
	var chase_forward := knock_center - chase
	var up := Vector3.FORWARD if absf(chase_forward.normalized().y) > 0.98 else Vector3.UP
	var camera_basis := Basis.looking_at(chase_forward, up)
	camera.position = camera.position.lerp(chase, knock_view)
	camera.basis = camera.basis.slerp(camera_basis, knock_view).orthonormalized()

func pose_get_up(model: Node3D, remaining: float, speed: float, delta: float) -> void:
	var rig: Node3D = model.get_node("Rig")
	var time := 1.0 - float(remaining) / Arena.GET_UP_TICKS
	var face_up: bool = model.get_meta("recovery_face_up", false)
	var brace_side: float = model.get_meta("recovery_side", 1.0)
	var clip := "rise_" + ("back" if face_up else "front") + ("_left" if brace_side < 0 else "_right")
	Armory.sample(model, clip, time)
	var motion: RefCounted = model.get_meta("motion")
	motion.phase += speed * delta * 0.27
	var step := sin(motion.phase * TAU) * clampf(speed * 0.22, 0.0, 0.38)
	rig.get_node("LegLeft").rotation.x -= step
	rig.get_node("LegRight").rotation.x += step
	# Anchor the initial chest over the last physical torso, then transfer
	# weight to the bracing wrist, knee and finally the leading boot.
	var chest: Vector3 = rig.get_node("Torso").to_global(Vector3.UP*0.23)
	var offset := model.to_local(chest).slide(Vector3.UP)
	rig.position -= offset * (1.0-smootherstep(0.26,0.81,time))
	var brace := smootherstep(0.22,0.44,time)*(1.0-smootherstep(0.56,0.75,time))
	if brace>0.0:
		var hand_at := model.to_global(Vector3(brace_side*0.33,0.08,-0.38))
		hand_at.y = Arena.floor_height(hand_at,model.global_position.y+0.22,0.07)+0.06
		motion.hold_foregrip(rig,hand_at,brace,brace_side<0)
	var support_weight := smootherstep(0.31, 0.58, time) * (1.0 - smootherstep(0.90, 1.0, time))
	if support_weight > 0.0:
		# Follow the lower knee during the tuck and the sole on the final push.
		var gap := INF
		for side in ["Left", "Right"]:
			var foot := rig.get_node("Leg" + side + "/Shin/Foot") as Node3D
			var sole := foot.to_global(Vector3(0.0, -0.035, -0.025))
			var floor_y := Arena.floor_height(sole, model.global_position.y + Arena.STEP_HEIGHT, 0.08)
			gap = minf(gap, sole.y - floor_y)
			var knee: Vector3 = foot.get_parent().global_position
			gap = minf(gap,knee.y-0.075-Arena.floor_height(knee,model.global_position.y+0.22,0.07))
		rig.position.y -= clampf(gap, -0.18, 0.40) * support_weight

func smootherstep(from: float, to: float, value: float) -> float:
	var t := clampf(inverse_lerp(from, to, value), 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

func new_soldier(team: int) -> Node3D:
	var body := SOLDIERS[team].instantiate() as Node3D
	add_child(body)
	body.show()
	var carried := build_carried_weapon(body.get_node("Rig"), 0)
	body.set_meta("weapon", carried)
	body.set_meta("weapon_slot", 0)
	body.set_meta("motion", InfantryMotion.new())
	body.set_meta("switch", WeaponTransition.new())
	body.set_meta("kick", 0.0)
	return body

func build_carried_weapon(rig: Node3D, slot: int) -> Node3D:
	if not carried_templates.has(slot):
		carried_templates[slot] = make_carried_template(slot)
	var instance := carried_templates[slot].duplicate(Node.DUPLICATE_SCRIPTS) as Node3D
	rig.add_child(instance)
	return instance

func make_carried_template(slot: int) -> Node3D:
	var carried := Armory.build(self, self, slot)
	InfantryMesh.bake_parts(carried, third_person_material)
	if Equipment.slot_for(slot) == 1:
		carried.scale *= 0.91
		if slot == Equipment.DUAL:
			carried.get_node("RightPistol").position.x = 0.0
	else:
		carried.scale = Vector3.ONE * 0.68
	carried.set_meta("size", carried.scale)
	carried.hide()
	return carried

func animate_soldier(model: Node3D, actor: Dictionary, gesture: Array, delta: float, audible: bool, knife: Array = []) -> void:
	var rig: Node3D = model.get_node("Rig")
	var motion: RefCounted = model.get_meta("motion")
	var near := camera.position.distance_squared_to(model.position) < 23.0 * 23.0
	if model.get_meta("near_shadow",true) != near:
		model.set_meta("near_shadow",near)
		for piece: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var contact: bool = motion.update(rig, actor, delta, not audible or near)
	var running: float = motion.run
	var gait: float = sin(motion.phase * TAU) * motion.moving * (1.0 - motion.air)
	if contact and audible and model.visible and camera.position.distance_squared_to(model.position) < 625:
		positional_sound(6, model.position + Vector3.UP * 0.08, -19.0 + motion.load * 4.0 - (6.0 if actor.stance > 0 else 0.0))
	var previous_reload := float(model.get_meta("reload_progress", 0.0))
	var reload := advance_reload(actor, previous_reload, delta)
	if audible and model.visible and camera.position.distance_squared_to(model.position) < 225:
		reload_beats(actor.weapon, previous_reload, reload, model.position + Vector3.UP)
	model.set_meta("reload_progress", reload)
	var handling := smoothstep(0.0, 0.35, reload) * (1.0 - smoothstep(0.69, 1.0, reload))
	var kick := move_toward(float(model.get_meta("kick")), 0.0, delta * 5.0)
	model.set_meta("kick", kick)
	var smoothing := 1.0 - exp(-delta * 16.0)
	var prone: bool = actor.stance == 2
	var head: Node3D = rig.get_node("Head")
	var glance: float = clampf(actor.pitch, -0.65, 0.65) * 0.60 + (1.1 if prone else 0.0) - motion.load * 0.09
	head.rotation = head.rotation.lerp(Vector3(glance, 0.0, -rig.rotation.z * 0.65), smoothing)
	rig.get_node("Torso").rotation.y = gait * 0.065
	var transition: RefCounted = model.get_meta("switch")
	transition.update(actor.weapon, Equipment.equip_ticks(actor.weapon), actor.equip_remaining, delta)
	var shown: int = transition.shown
	var lowered: float = transition.lowered()
	var release: float = transition.hand_release()
	var throw_time := float(gesture[1]) if not gesture.is_empty() else 1.0
	var throw_weight := smoothstep(0.0, 0.13, throw_time) * (1.0 - smoothstep(0.24, Grenade.GESTURE_SECONDS, throw_time))
	if shown != model.get_meta("weapon_slot"):
		model.get_meta("weapon").queue_free()
		var carried := build_carried_weapon(rig, shown)
		model.set_meta("weapon", carried)
		model.set_meta("weapon_slot", shown)
	var carried: Node3D = model.get_meta("weapon")
	carried.visible = throw_time > 0.30 and actor.mount >= 0
	if shown == Equipment.LAUNCHER:
		carried.get_node("LoadedRound").visible = shown == actor.weapon and actor.ammo > 0
	var forearm_right := rig.get_node("ArmRight/Forearm") as Node3D
	var grenade := forearm_right.get_node_or_null("ThrowProp") as Node3D
	if not gesture.is_empty() and grenade == null and throw_time < Grenade.RELEASE_TICKS * Arena.TICK:
		grenade = Armory.build(self, forearm_right, gesture[0])
		grenade.name = "ThrowProp"
		grenade.position = Vector3(-0.15, 0.13, -0.12)
		grenade.scale = Vector3.ONE * 0.68
	elif grenade != null and throw_time >= Grenade.RELEASE_TICKS * Arena.TICK:
		grenade.queue_free()
	var empty: bool = shown == actor.weapon and actor.ammo == 0
	Armory.pose_reload(model.get_meta("weapon"), shown, reload if transition.phase > 0.86 else 0.0, empty)
	if reload == 0:
		var phase := 1.0 - float(actor.cycle_remaining) / maxf(1.0, Equipment.COOLDOWN[shown]) if shown == actor.weapon else 1.0
		var sequence: int = int(actor.dual_left) if shown == Equipment.DUAL else actor.shots_fired
		Armory.pose_action(carried, shown, clampf(phase, 0.0, 1.0), sequence, empty)
	for side in ["Left", "Right"]:
		var factor := -1.0 if side == "Left" else 1.0
		var arm: Node3D = rig.get_node("Arm" + side)
		var forearm: Node3D = arm.get_node("Forearm")
		var arm_kick := kick if shown != Equipment.DUAL or (factor < 0) == actor.dual_left else 0.0
		var arm_pitch: float = (actor.pitch * 0.66 * (1.0 - running)
			- gait * factor * (0.09 + running * (0.45 if factor < 0 else 0.17))
			+ arm_kick * 0.28 - running * 0.47 - handling * (0.64 if factor < 0 else 0.30)
			- lowered * (0.36 if factor > 0 else 0.64) + motion.air * 0.16 - motion.load * 0.32)
		if factor > 0:
			var short := not gesture.is_empty() and bool(gesture[2])
			var swing := lerpf(-0.5, 0.66, smoothstep(0.11, 0.24, throw_time)) if short \
				else lerpf(1.48, 0.48, smoothstep(0.11, 0.24, throw_time))
			arm_pitch = lerpf(arm_pitch, swing, throw_weight)
		arm.rotation.x = lerpf(arm.rotation.x, arm_pitch + (1.3 if prone else 0.0), smoothing)
		arm.rotation.z = lerpf(arm.rotation.z, factor * (0.05 + handling * 0.32 + running * 0.13 + release * 0.27), smoothing)
		var bend: float = handling * (0.73 if factor < 0 else 0.20) + running * 0.24 + lowered * 0.33 + motion.air * 0.11
		if Equipment.slot_for(shown) == 1:
			bend += 0.17 * (1.0 - running) * (1.0 - handling)
		forearm.rotation.x = lerpf(forearm.rotation.x, bend + arm_kick * 0.10 * factor, smoothing)
	if carried.visible:
		var slash := 0.0
		var extension := 0.0
		if shown == Equipment.KNIFE and not knife.is_empty():
			var impact_time := (Knife.STAB_WINDUP if knife[0] else Knife.SLASH_WINDUP) * Arena.TICK
			extension = smoothstep(impact_time * 0.12, impact_time, knife[1]) * (1.0 - smoothstep(impact_time + 0.035, impact_time + 0.29, knife[1]))
			slash = lerpf(-0.82, 0.70, smoothstep(0.025, impact_time + 0.075, knife[1])) * extension if not knife[0] else 0.0
		var base_tilt: float = actor.pitch * 0.68 - running * 0.48 - lowered * 0.59 - handling * 0.24
		var right_kick := 0.0 if shown == Equipment.DUAL and actor.dual_left else kick
		var tilt := clampf(base_tilt + right_kick * 0.16, -0.92, 0.78)
		var frame := model.global_basis.orthonormalized()
		var size: Vector3 = carried.get_meta("size")
		var aim := frame * Basis.from_euler(Vector3(tilt - extension * 0.15, running * 0.28 + slash, running * 0.30 - extension * 0.17)).scaled_local(size)
		var shoulder := rig.get_node("ArmRight") as Node3D
		var reach := Vector3(-0.065, -0.10 - lowered * 0.15 - running * 0.07, -0.33 - extension * 0.15).rotated(Vector3.RIGHT, tilt).rotated(Vector3.UP, slash)
		motion.hold_foregrip(rig, shoulder.global_position + frame * reach, 1.0, false)
		var grip := Armory.trigger_grip(shown)
		var right_wrist := forearm_right.to_global(forearm_right.get_meta("wrist"))
		carried.global_transform = Transform3D(aim, right_wrist - aim * grip)
		if shown == Equipment.DUAL:
			var left_shoulder := rig.get_node("ArmLeft") as Node3D
			var left_tilt := clampf(base_tilt + (kick * 0.16 if actor.dual_left else 0.0), -0.92, 0.78)
			reach = reach.rotated(Vector3.RIGHT, left_tilt - tilt)
			reach.x *= -1.0
			aim = frame * Basis.from_euler(Vector3(left_tilt, -running * 0.28, -running * 0.30)).scaled_local(size)
			motion.hold_foregrip(rig, left_shoulder.global_position + frame * reach, 1.0)
			var left := left_shoulder.get_node("Forearm") as Node3D
			var left_wrist := left.to_global(left.get_meta("wrist"))
			var pistol := carried.get_node("LeftPistol") as Node3D
			pistol.global_transform = Transform3D(aim, left_wrist - aim * grip)
		elif shown not in Equipment.TOOLS:
			var grip_weight: float = (1.0 - running * 0.92) * (1.0 - release) * (1.0 - handling)
			motion.hold_foregrip(rig, carried.to_global(Armory.support_grip(shown)), clampf(grip_weight, 0.0, 1.0))

func blend_ragdoll_to_stand(assembly: Node3D, model: Node3D, remaining: float, delta: float) -> bool:
	var blend := smootherstep(0.0, 0.55, 1.0 - remaining / Arena.GET_UP_TICKS)
	var rig := model.get_node("Rig")
	for node in assembly.get_children():
		var body := node as RigidBody3D
		if body == null:
			continue
		var part: Node3D = rig.get_node(body.get_meta("segment"))
		var target := Transform3D(part.global_basis.orthonormalized(), part.to_global(body.get_meta("center")))
		var target_rotation := target.basis.get_rotation_quaternion()
		if not body.has_meta("recovery_origin"):
			var skin := body.get_node("Skin") as Node3D
			body.set_meta("recovery_origin", skin.to_global(body.get_meta("center")))
			# Keep the correction in the first animation pose's local frame.
			# Rechoosing the shortest arc to a moving target can flip at 180 degrees.
			body.set_meta("recovery_offset", target_rotation.inverse() * skin.global_basis.orthonormalized().get_rotation_quaternion())
			body.freeze = true
			body.collision_layer = 0
			body.collision_mask = 0
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var offset: Quaternion = body.get_meta("recovery_offset")
		var rotation := target_rotation * Quaternion.IDENTITY.slerp(offset, 1.0 - blend)
		var skin_basis: Basis = body.get_node("Skin").global_basis.orthonormalized()
		var displayed := skin_basis.get_rotation_quaternion()
		var angle := displayed.angle_to(rotation)
		if angle > 0.001:
			rotation = displayed.slerp(rotation, minf(1.0, delta * 10.0 / angle))
		var origin: Vector3 = body.get_meta("recovery_origin")
		body.global_transform = Transform3D(Basis(rotation), origin.lerp(target.origin, blend))
		var initial_scale: Vector3 = body.get_meta("skin_scale")
		body.set_meta("visual_scale", initial_scale.lerp(part.global_basis.get_scale().abs(), blend))
		if part.name == &"Shin":
			var foot := body.get_node("Skin/Foot") as Node3D
			if not foot.has_meta("recovery_rotation"):
				foot.set_meta("recovery_rotation", foot.quaternion)
			foot.quaternion = Quaternion(foot.get_meta("recovery_rotation")).slerp(part.get_node("Foot").quaternion, blend)
	sync_ragdoll_skin(assembly)
	return remaining <= 0.0

func render_vehicles(previous: Dictionary, next: Dictionary, predicted: Dictionary,
		blend: float, delta: float) -> void:
	visible_quads.clear()
	for id: int in next:
		var current: Dictionary = next[id]
		if not quad_models.has(id):
			quad_models[id] = VehicleModels.quad(self)
		var model: Node3D = quad_models[id]
		var before: Dictionary = previous.get(id, current)
		var quad: Dictionary = current.duplicate()
		if predicted.get("id", 0) == id:
			quad = predicted
		elif before.hp > 0 and current.hp > 0:
			quad.p = before.p.lerp(current.p, blend)
			var rotation := VehiclePhysics.orientation(before).slerp(VehiclePhysics.orientation(current), blend).get_euler()
			quad.pitch = rotation.x
			quad.yaw = rotation.y
			quad.roll = rotation.z
			quad.steer = lerpf(before.steer, current.steer, blend)
			quad.speed = lerpf(before.speed, current.speed, blend)
		visible_quads[id] = quad
		model.position = quad.p
		var vehicle_basis := VehiclePhysics.orientation(quad)
		model.basis = vehicle_basis
		model.get_node("Handlebar").rotation.y = float(quad.steer) * 0.48
		var wheels: Array[Node3D] = model.get_meta("wheels")
		for wheel: Node3D in wheels:
			var anchor := Vector3(wheel.position.x, 0.0, wheel.position.z)
			var spring := VehiclePhysics.suspension(quad.p, vehicle_basis, anchor)
			var travel := clampf(spring.w, -VehiclePhysics.DROOP, VehiclePhysics.BUMP)
			wheel.position.y = lerpf(wheel.position.y, VehiclePhysics.WHEEL_REST + travel, minf(delta * 18.0, 1.0))
			var steering := VehiclePhysics.steering_angle(VehiclePhysics.world_velocity(quad), vehicle_basis)
			wheel.rotation.y = float(quad.steer) * steering if wheel.get_meta("front") else 0.0
			wheel.get_node("Tire").rotate_object_local(Vector3.RIGHT, -float(quad.speed) * delta / VehiclePhysics.WHEEL_RADIUS)
		var engine := model.get_node("Engine") as AudioStreamPlayer3D
		engine.bus = world_audio_bus
		var running: bool = quad.hp > 0 and quad.driver != 0
		if running and not engine.playing:
			engine.play()
		if not running and engine.playing:
			engine.stop()
		engine.pitch_scale = lerpf(engine.pitch_scale, 0.66 + absf(quad.speed) * 0.071, minf(delta * 6.0, 1.0))
		var wreck: Node3D = model.get_node_or_null("Wreck")
		if quad.hp <= 0 and wreck == null:
			wreck = Node3D.new()
			wreck.name = "Wreck"
			model.add_child(wreck)
			box(wreck, Vector3(0, 0.13, -0.5), Vector3(0.75, 0.28, 0.72), Color("#35312b"))
			box(wreck, Vector3(0, 0.17, 0.39), Vector3(0.89, 0.18, 0.82), Color("#383128"))
		elif quad.hp > 0 and wreck != null:
			wreck.queue_free()
func render_grenades(previous: Dictionary, next: Dictionary, blend: float) -> void:
	for id: int in next:
		if zone_models.has(id):
			continue
		var p: Vector3 = next[id][0]
		if not grenade_models.has(id):
			var kind: int = next[id][1]
			var grenade := Node3D.new()
			grenade.position = p
			add_child(grenade)
			if kind == Equipment.FRAG:
				var geometry := SphereMesh.new()
				geometry.radius = Arena.GRENADE_RADIUS
				geometry.height = 0.24
				geometry.radial_segments = 12
				mesh_at(grenade, Vector3.ZERO, geometry, Color("#59633f"))
				cylinder(grenade, Vector3(0, 0.089, 0), 0.058, 0.059, Color("#424444"))
				box(grenade, Vector3(0.07, 0.048, 0), Vector3(0.035, 0.146, 0.05), Color("#323835"))
			else:
				Armory.build(self, grenade, kind).position.z = 0.16
			grenade_models[id] = grenade
		var from: Vector3 = previous.get(id, next[id])[0]
		var model: Node3D = grenade_models[id]
		var at := from.lerp(p, blend)
		var travel := at - model.position
		var roll := Vector3.UP.cross(travel)
		if roll.length_squared() > 0.000001:
			model.rotate(roll.normalized(), minf(travel.length() * 5.3, 0.62))
		model.position = at
	for id: int in grenade_models.keys():
		if not next.has(id) or zone_models.has(id):
			grenade_models[id].queue_free()
			grenade_models.erase(id)

func sync_packs(packs: Dictionary, team: int) -> void:
	for id: int in packs:
		var supply: Dictionary = packs[id]
		if not pack_models.has(id):
			var body := Node3D.new()
			body.position = supply.p + Vector3.UP * 0.11
			add_child(body)
			Armory.build(self, body, supply.weapon).position.z = 0.16
			var marker := Label3D.new()
			marker.name = "Stock"
			marker.position.y = 0.49
			marker.pixel_size = 0.008
			marker.font_size = 30
			marker.outline_size = 5
			marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			body.add_child(marker)
			pack_models[id] = body
		var label := pack_models[id].get_node("Stock") as Label3D
		label.visible = supply.get("owner", 0) == multiplayer.get_unique_id() if match_mode == Rules.DEATHMATCH else team == supply.team
		label.modulate = TEAM_COLORS[supply.team].lightened(0.35)
		label.text = ("Аптечка · %d HP" if supply.weapon == Equipment.MED_PACK else "Боеприпасы · %d ед.") % supply.stock
	for id: int in pack_models.keys():
		if not packs.has(id):
			pack_models[id].queue_free()
			pack_models.erase(id)

func show_repair_progress(actor: Dictionary, yaw: float, pitch: float) -> void:
	var from := Arena.sight_position(actor, yaw)
	var end := Arena.world_hit(from, from + Arena.direction(yaw, pitch) * Equipment.REPAIR_RANGE)
	var best := from.distance_to(end)
	var closest: Dictionary = {}
	for quad: Dictionary in visible_quads.values():
		if quad.hp <= 0:
			continue
		var inverse := VehiclePhysics.orientation(quad).transposed()
		var start: Vector3 = inverse * (from - quad.p)
		var hit: Variant = VehiclePhysics.BODY.intersects_segment(start, inverse * (end - quad.p))
		if hit != null and start.distance_to(hit) < best:
			best = start.distance_to(hit)
			closest = quad
	if closest.is_empty():
		return
	var progress := roundi(float(closest.hp) / VehiclePhysics.MAX_HEALTH * 100.0)
	repair_bar.value = progress
	repair_bar.show()
	interaction_hint.text = "Техника исправна" if progress == 100 else "%s — ремонт" % Preferences.binding_text("fire")

func repair_sparks(at: Vector3) -> void:
	sparks(at, Vector3.UP, 8, 0.18, Color("#ffd599"), 2.45)
	positional_sound(11, at, -22.0)

func sync_body_fire(id: int, actor: Dictionary, model: Node3D, visible_body: bool) -> void:
	var active: bool = actor.burning and actor.hp > 0 and not actor.waiting and visible_body
	if not body_fires.has(id):
		if not active:
			return
		var fire := Node3D.new()
		fire.add_child(body_fire_particles(false))
		fire.add_child(body_fire_particles(true))
		add_child(fire)
		body_fires[id] = fire
	var effect := body_fires[id]
	if active:
		if ragdolls.has(id):
			var torso := ragdolls[id][0].get_child(0) as RigidBody3D
			effect.position = torso.global_position
		else:
			effect.position = model.position + Vector3.UP * Arena.actor_eye(actor) * 0.55
	for particles: CPUParticles3D in effect.get_children():
		if particles.emitting != active:
			particles.emitting = active

func body_fire_particles(smoke: bool) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.emitting = false
	particles.local_coords = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.amount = 7 if smoke else 18
	particles.lifetime = 0.85 if smoke else 0.44
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	particles.emission_box_extents = Vector3(0.23, 0.30, 0.15)
	particles.direction = Vector3.UP
	particles.spread = 27.0
	particles.initial_velocity_min = 0.60
	particles.initial_velocity_max = 1.65
	particles.gravity = Vector3.UP * (0.38 if smoke else 2.8)
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.3
	var quad := QuadMesh.new()
	quad.size = Vector2(0.66, 0.74) if smoke else Vector2(0.34, 0.56)
	quad.material = smoke_material if smoke else flame_material
	particles.mesh = quad
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.18, 0.63, 1.0])
	ramp.colors = PackedColorArray([Color(0.22, 0.18, 0.17, 0.0), Color(0.24, 0.20, 0.19, 0.56),
		Color(0.24, 0.21, 0.20, 0.36), Color(0.29, 0.27, 0.26, 0.0)]) if smoke else PackedColorArray([
		Color("#fff0a3"), Color("#ffb132"), Color(1.0, 0.25, 0.03, 0.82), Color(0.55, 0.13, 0.025, 0.0)])
	particles.color_ramp = ramp
	return particles

func sync_zones(zones: Dictionary) -> void:
	for id: int in zones:
		if zone_models.has(id):
			continue
		var zone: Array = zones[id]
		var cloud := CPUParticles3D.new()
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var smoke: bool = zone[1] == Equipment.SMOKE
		var emission := Fields.samples(zone[0], smoke)
		cloud.position = emission[0] + Vector3.UP * (0.50 if smoke else 0.0)
		cloud.amount = 125 if smoke else 98
		cloud.lifetime = 3.8 if smoke else 0.78
		cloud.explosiveness = 0.09 if smoke else 0.18
		cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
		var offsets := PackedVector3Array()
		for point in emission:
			offsets.append(point-emission[0])
		cloud.emission_points = offsets
		cloud.direction = Vector3.UP
		cloud.spread = 32.0
		cloud.gravity = Vector3(0, 0.15 if smoke else 1.8, 0)
		cloud.initial_velocity_min = 0.18
		cloud.initial_velocity_max = 0.9 if smoke else 2.8
		cloud.scale_amount_min = 0.69
		cloud.scale_amount_max = 1.28
		var quad := QuadMesh.new()
		quad.size = Vector2(3.0, 2.5) if smoke else Vector2(0.68, 0.91)
		quad.material = screen_smoke_material if smoke else flame_material
		cloud.mesh = quad
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.19, 0.66, 1.0])
		gradient.colors = PackedColorArray([Color(0.83, 0.86, 0.88, 0), Color(0.87, 0.90, 0.91, 0.92),
			Color(0.77, 0.81, 0.83, 0.82), Color(0.77, 0.81, 0.83, 0)]) if smoke else PackedColorArray([
			Color("#fff364"), Color("#ffbb21"), Color(1.0, 0.28, 0.05, 0.78), Color(0.19, 0.10, 0.07, 0)])
		cloud.color_ramp = gradient
		add_child(cloud)
		zone_models[id] = cloud
		if grenade_models.has(id):
			var grenade: Node3D = grenade_models[id]
			grenade.hide()
			grenade.queue_free()
			grenade_models.erase(id)
		if not smoke:
			var light := OmniLight3D.new()
			light.light_color = Color("#ff8b23")
			light.light_energy = 1.8
			light.omni_range = 5
			light.position.y = 0.7
			cloud.add_child(light)
			sparks(emission[0], Vector3.UP, 32, 0.48, Color("#ffb53d"), 5.3)
		positional_sound(2 if smoke else 3, zone[0], -18)
	for id: int in zone_models.keys():
		if not zones.has(id):
			var cloud: CPUParticles3D = zone_models[id]
			cloud.emitting = false
			effects.append([cloud, cloud.lifetime])
			zone_models.erase(id)

func show_blast(at: Vector3, weapon := Equipment.FRAG, normal := Vector3.ZERO) -> void:
	positional_sound(3, at, -7.0)
	var direction := normal.normalized() if normal.length_squared()>0.01 else Vector3.UP
	var radius := Fields.RPG_RADIUS if weapon == Equipment.LAUNCHER else Fields.FRAG_RADIUS
	sparks(at, direction, 32, 0.56, Color("#ffa257"), 12.0)
	sparks(at, direction, 17, 0.78, Color("#665c50"), 3.5)
	smoke_cloud(at)
	var flash := OmniLight3D.new()
	flash.position = at
	flash.light_color = Color("#ffad55")
	flash.omni_range = radius
	flash.light_energy = 4.0
	add_child(flash)
	flash.create_tween().tween_property(flash,"light_energy",0.0,0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	effects.append([flash,0.25])
	var shell := SphereMesh.new()
	shell.radial_segments = 20
	shell.rings = 10
	shell.radius = 1.0
	shell.height = 2.0
	var arrays := shell.surface_get_arrays(0)
	var colors := PackedColorArray()
	for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		var limit := Arena.world_hit(at,at+vertex*radius)
		colors.append(Color(limit.distance_to(at)/radius,0,0))
	arrays[Mesh.ARRAY_COLOR] = colors
	var shape := ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var wave := MeshInstance3D.new()
	wave.mesh = shape
	wave.position = at
	wave.extra_cull_margin = radius
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pressure := ShaderMaterial.new()
	pressure.shader = preload("res://src/client/effects/pressure.gdshader")
	pressure.set_shader_parameter("radius",radius)
	wave.material_override = pressure
	add_child(wave)
	blasts.append([wave, 0.0])
	var distance := camera.position.distance_to(at)
	if distance < 8:
		recoil = maxf(recoil, (1.0 - distance / 8.0) * 0.17)

# Exercise the particle and local light shader variants while the lobby is opening.
func warm_up_effects() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var holder := Node3D.new()
	camera.add_child(holder)
	holder.position = Vector3(0, 0, -2)
	var light := OmniLight3D.new()
	light.light_energy = 0.001
	light.omni_range = 5.0
	holder.add_child(light)
	for surface: Material in [smoke_material, screen_smoke_material, material(Color.WHITE)]:
		var particles := CPUParticles3D.new()
		particles.amount = 1
		particles.gravity = Vector3.ZERO
		particles.preprocess = 0.1
		var quad := QuadMesh.new()
		quad.size = Vector2(0.0001, 0.0001)
		quad.material = surface
		particles.mesh = quad
		holder.add_child(particles)
	await RenderingServer.frame_post_draw
	holder.queue_free()

func make_smoke_material() -> void:
	configure_smoke_material(smoke_material, PackedColorArray([Color(0.65, 0.62, 0.58, 0.82),
		Color(0.63, 0.60, 0.56, 0.50), Color(0.60, 0.57, 0.52, 0.0)]))
	configure_smoke_material(screen_smoke_material, PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.65), Color(1.0, 1.0, 1.0, 0.36), Color(1.0, 1.0, 1.0, 0.0)]))
	flame_material.shader = preload("res://src/client/effects/flames.gdshader")
	smoke_material.billboard_keep_scale = true
	# Inactive CPU particles have zero scale. Preserve it when constructing the billboard.
	screen_smoke_material.billboard_keep_scale = true

func configure_smoke_material(smoke: StandardMaterial3D, colors: PackedColorArray) -> void:
	var edge := Gradient.new()
	edge.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	edge.colors = colors
	var texture := GradientTexture2D.new()
	texture.width = 64
	texture.height = 64
	texture.gradient = edge
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	smoke.albedo_texture = texture
	smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke.vertex_color_use_as_albedo = true

func smoke_cloud(at: Vector3) -> void:
	var particles := CPUParticles3D.new()
	particles.position = at + Vector3.UP * 0.29
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.emitting = false
	particles.one_shot = true
	particles.amount = 16
	particles.lifetime = 2.8
	particles.explosiveness = 0.94
	particles.direction = Vector3.UP
	particles.spread = 78.0
	particles.initial_velocity_min = 0.72
	particles.initial_velocity_max = 2.45
	particles.gravity = Vector3(0, 0.12, 0)
	particles.damping_min = 0.58
	particles.damping_max = 0.87
	particles.scale_amount_min = 0.54
	particles.scale_amount_max = 1.39
	var expansion := Curve.new()
	expansion.add_point(Vector2(0.0, 0.40))
	expansion.add_point(Vector2(0.33, 1.25))
	expansion.add_point(Vector2(1.0, 2.35))
	particles.scale_amount_curve = expansion
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.22, 0.62, 1.0])
	fade.colors = PackedColorArray([Color(0.52, 0.49, 0.45, 0.73), Color(0.71, 0.68, 0.63, 0.86),
		Color(0.79, 0.76, 0.71, 0.38), Color(0.79, 0.76, 0.71, 0.0)])
	particles.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(1.7, 1.7)
	quad.material = smoke_material
	particles.mesh = quad
	add_child(particles)
	particles.emitting = true
	effects.append([particles, 3.05])

func projectile_fired(id: int, shooter: int, own: bool, weapon: int, from: Vector3, velocity: Vector3,
		age: float, command: int) -> void:
	if own and confirm_projectile(id, command, shooter, weapon, from, velocity):
		return
	if not own:
		play_gun(weapon, from, false)
		if models.has(shooter):
			models[shooter].set_meta("kick", 1.0)
		if camera.position.distance_squared_to(from) < 34.0 * 34.0:
			remote_muzzle(from,velocity.normalized(),weapon)
	elif weapon in [Equipment.GLOCK, Equipment.USP, Equipment.M4A4]:
		play_gun(weapon, from, true)
	if own and camera.to_local(Arena.world_hit(from, from + velocity * age)).z >= -0.20:
		return
	spawn_tracers(id, shooter, command, weapon, from, velocity, age, not own)

func spawn_tracers(id: int, shooter: int, command: int, weapon: int, from: Vector3, velocity: Vector3, age: float, remote := false) -> void:
	var count := Equipment.PELLET_COUNT if weapon in Equipment.SHOTGUNS else 1
	if remote and count > 1:
		count = 3 if camera.position.distance_squared_to(from) < 625.0 else 1
	for index in range(count):
		var travel := Equipment.pellet_velocity(weapon, velocity, shooter, command, index, id)
		var state := advance_tracer(from, travel, weapon, age)
		create_projectile(id * 16 + index, state[0], state[1], weapon, age)

func advance_tracer(from: Vector3, velocity: Vector3, weapon: int, age: float, clip: bool = true) -> Array:
	var elapsed := 0.0
	while elapsed < age - 0.00001:
		var dt := minf(Arena.TICK, age - elapsed)
		velocity = Equipment.projectile_velocity(weapon, velocity, elapsed, dt)
		var next := from + velocity * dt
		from = Arena.world_hit(from, next) if clip else next
		if not from.is_equal_approx(next):
			break
		elapsed += dt
	return [from, velocity]

func confirm_projectile(id: int, command: int, shooter: int, weapon: int, from: Vector3, velocity: Vector3) -> bool:
	if not predicted_shots.has(command) or predicted_shots[command][0] != weapon:
		return false
	predicted_shots.erase(command)
	for index in range(Equipment.PELLET_COUNT if weapon in Equipment.SHOTGUNS else 1):
		var predicted_id := -command * 16 + index
		if projectiles.has(predicted_id):
			var item: Array = projectiles[predicted_id]
			projectiles.erase(predicted_id)
			var launch := Equipment.pellet_velocity(weapon, velocity, shooter, command, index, id)
			var state := advance_tracer(from, launch, weapon, item[5])
			if item[0].position.distance_squared_to(state[0]) > 0.0025:
				item[0].position = state[0]
			item[1] = state[1]
			projectiles[id * 16 + index] = item
	return true

func create_projectile(id: int, from: Vector3, velocity: Vector3, weapon: int, age: float) -> void:
	var body := Node3D.new()
	add_child(body)
	body.position = from
	if weapon in Equipment.SHOTGUNS:
		var grain := MeshInstance3D.new()
		grain.mesh = pellet_mesh
		grain.rotation.x = PI * 0.5
		grain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(grain)
		point_projectile(body, velocity)
		projectiles[id] = [body, velocity, 0.38 - age, weapon, null, age]
		return
	if weapon == Equipment.LAUNCHER:
		body.add_child(preload("res://src/shared/scenes/weapons/rocket.tscn").instantiate())
		cylinder(body, Vector3(0, 0, 0.27), 0.032, 0.35, Color("#4b5042")).rotation.x = PI * 0.5
		for side in [-1, 1]:
			box(body, Vector3(0.07 * side, 0, 0.39), Vector3(0.13, 0.018, 0.20), Color("#5b5e4d"))
		point_projectile(body, velocity)
		var trail := rocket_trail(body)
		trail.emitting = age >= 0.055
		projectiles[id] = [body, velocity, 116.0 / 60.0 - age, weapon, trail, age]
		return
	for geometry: PrimitiveMesh in [tracer_mesh, tracer_tail]:
		var part := MeshInstance3D.new()
		part.mesh = geometry
		part.rotation.x = PI * 0.5
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if geometry == tracer_tail:
			part.position.z = tracer_mesh.height * 0.4 + tracer_tail.height * 0.43
		body.add_child(part)
	point_projectile(body, velocity)
	projectiles[id] = [body, velocity, 1.2 - age, weapon, null, age]

func point_projectile(body: Node3D, velocity: Vector3) -> void:
	var up := Vector3.FORWARD if absf(velocity.normalized().y) > 0.97 else Vector3.UP
	body.look_at(body.position + velocity, up)

func rocket_trail(body: Node3D) -> CPUParticles3D:
	var trail := CPUParticles3D.new()
	trail.position.z = 0.35
	trail.amount = 22
	trail.lifetime = 0.75
	trail.initial_velocity_min = 0.30
	trail.initial_velocity_max = 0.68
	trail.direction = Vector3(0.0, 0.3, 1.0)
	trail.spread = 32.0
	trail.gravity = Vector3(0.0, 0.45, 0.0)
	trail.local_coords = false
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.37, 0.34, 0.31, 0.9), Color(0.60, 0.57, 0.54, 0.0)])
	trail.color_ramp = fade
	var expansion := Curve.new()
	expansion.add_point(Vector2(0, 0.24))
	expansion.add_point(Vector2(1, 1.0))
	trail.scale_amount_curve = expansion
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.8, 0.8)
	mesh.material = smoke_material
	trail.mesh = mesh
	body.add_child(trail)
	return trail

func remove_projectile(id: int) -> void:
	if not projectiles.has(id):
		return
	var item: Array = projectiles[id]
	var trail: CPUParticles3D = item[4]
	if trail != null:
		trail.reparent(self)
		trail.emitting = false
		effects.append([trail, trail.lifetime + 0.1])
	item[0].queue_free()
	projectiles.erase(id)

func animate_projectiles(delta: float) -> void:
	var now := Time.get_ticks_msec()
	for command: int in predicted_shots.keys():
		if predicted_shots[command][1] <= now:
			predicted_shots.erase(command)
	for id: int in projectiles.keys():
		var item: Array = projectiles[id]
		var projectile: Node3D = item[0]
		item[2] -= delta
		var velocity := Equipment.projectile_velocity(item[3], item[1], item[5], delta)
		item[5] += delta
		if item[4] != null and item[5] >= 0.055:
			item[4].emitting = true
		var end := projectile.position + velocity * delta
		var clipped := Arena.world_hit(projectile.position, end)
		if item[2] <= 0.0 or not clipped.is_equal_approx(end):
			if item[3] in Equipment.SHOTGUNS and not clipped.is_equal_approx(end):
				impact_mark(clipped, velocity.normalized(), 0.027)
			remove_projectile(id)
			continue
		projectile.position = end
		point_projectile(projectile, velocity)
		item[1] = velocity

func begin_knife(id: int, heavy: bool, age: float, at: Vector3, own: bool, predicted := false) -> void:
	var current: Array = knife_gestures.get(id, [])
	if not predicted and own and not current.is_empty() and current[2] and current[0] == heavy:
		if absf(float(current[1]) - age) < 0.32:
			current[2] = false
			return
	var rate := Knife.duration(heavy, true) * Arena.TICK
	if age >= rate:
		return
	knife_gestures[id] = [heavy, age, predicted]
	if own:
		play_local_sound(13 if heavy else 12, -18.0)
	else:
		positional_sound(13 if heavy else 12, at, -23.0)

func knife_impact(at: Vector3, direction: Vector3, heavy: bool) -> void:
	if camera.position.distance_squared_to(at) > 39.0 * 39.0:
		return
	positional_sound(15 if heavy else 14, at, -13.0)
	blood.knife_spray(at, direction, heavy)

func knife_wall(at: Vector3, direction: Vector3) -> void:
	positional_sound(2, at, -21.0)
	if camera.position.distance_squared_to(at) < 18.0 * 18.0:
		sparks(at - direction * 0.045, -direction, 3, 0.09, Color("#ffe4bb"), 2.8)

func projectile_impact(id: int, target: int, hit: Vector3, direction: Vector3) -> void:
	remove_projectile(id * 16)
	if camera.position.distance_squared_to(hit) > 48.0 * 48.0:
		return
	positional_sound(2, hit, -24.0)
	if target != 0:
		blood.spray(hit, direction)
	else:
		if camera.position.distance_squared_to(hit) < 20.0 * 20.0:
			sparks(hit - direction * 0.06, -direction, 5, 0.20, Color("#edc187"), 4.8)
		impact_mark(hit, direction, 0.061)

func impact_mark(hit: Vector3, direction: Vector3, radius: float) -> void:
	if not impact_meshes.has(radius):
		var geometry := SphereMesh.new()
		geometry.radius = radius
		geometry.height = radius * 0.7
		geometry.radial_segments = 8
		geometry.rings = 3
		impact_meshes[radius] = geometry
	if impact_material == null:
		impact_material = material(Color("#302e27"))
	var normal := Arena.surface_normal(hit, direction)
	var mark := MeshInstance3D.new()
	mark.mesh = impact_meshes[radius]
	mark.position = hit + normal * 0.012
	mark.material_override = impact_material
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mark)
	mark.quaternion = Quaternion(Vector3.UP, normal)
	mark.scale.y = 0.3
	while not bullet_marks.is_empty() and not is_instance_valid(bullet_marks.front()):
		bullet_marks.pop_front()
	if bullet_marks.size() >= 48:
		var oldest: MeshInstance3D = bullet_marks.pop_front()
		for item: Array in effects:
			if item[0] == oldest:
				item[1] = 0.0
				break
	bullet_marks.append(mark)
	effects.append([mark, 3.2])

func show_death(id: int, at: Vector3, direction: Vector3) -> void:
	blood.spray(at, direction, true)
	pending_pools[id] = [at, 0.0]

func show_elimination(entry: Array, own: int) -> void:
	var local_event: bool = entry[0] == own or entry[1] == own
	var by: String = entry[2]
	var victim: String = entry[3]
	var tool: String = Equipment.NAMES[entry[4]] if entry[4] >= 0 and entry[4] < Equipment.NAMES.size() else ""
	var caption := HBoxContainer.new()
	caption.alignment = BoxContainer.ALIGNMENT_END
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parts := []
	if by.is_empty() or entry[0] == entry[1]:
		parts = [[victim,entry[8]],["погиб",-1]]
	else:
		parts = [[by,entry[7]],[" › ",-1],[victim,entry[8]]]
		if not tool.is_empty():
			parts.append([" ["+tool+"]",-1])
		if entry[5]:
			parts.append([" • В голову",-1])
	if local_event:
		parts.push_front(["★ ",-1])
	for part in parts:
		var piece := label(part[0])
		var color := Color("#ffe4b2") if local_event else Color.WHITE
		if part[1] in [0,1] and match_mode != Rules.DEATHMATCH:
			color = TEAM_COLORS[part[1]].lightened(0.18)
		piece.add_theme_font_size_override("font_size",16)
		piece.add_theme_color_override("font_color",color)
		piece.add_theme_constant_override("outline_size",3)
		caption.add_child(piece)
	kill_feed.add_child(caption)
	feed_entries.append([caption, 5.8])
	if feed_entries.size() > 5:
		feed_entries.pop_front()[0].queue_free()
	if entry[1] == own and entry[0] != own and not by.is_empty():
		killer_id = entry[0]
		killer_name = by
		killer_focus = entry[6]
		death_time = 0.0
		death_caption.text = "Убил %s" % killer_name

func focus_killer(target: Vector3, delta: float) -> void:
	var weight := smootherstep(0.16, 1.0, death_time)
	if death_time <= 0.0:
		killer_view = camera.quaternion
	death_time += delta
	killer_focus = killer_focus.lerp(target, 1.0 - exp(-delta * 9.0))
	var look := killer_focus - camera.position
	if look.length_squared() < 0.09:
		return
	var up := Vector3.RIGHT if absf(look.normalized().y) > 0.97 else Vector3.UP
	var desired := Basis.looking_at(look, up).get_rotation_quaternion()
	killer_view = killer_view.slerp(desired, 1.0 - exp(-delta * 7.0))
	camera.quaternion = camera.quaternion.slerp(killer_view, weight)
	camera.fov = lerpf(79.0, 41.0, weight)

func sparks(at: Vector3, direction: Vector3, count: int, lifetime: float, color: Color, speed: float,
		radius: float = 0.0) -> void:
	var particles := CPUParticles3D.new()
	particles.position = at
	particles.emitting = false
	particles.one_shot = true
	particles.amount = count
	particles.lifetime = lifetime
	particles.explosiveness = 1.0
	particles.direction = direction
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.spread = 47.0
	particles.gravity = Vector3(0, -9.0, 0)
	particles.initial_velocity_min = speed * 0.35
	particles.initial_velocity_max = speed
	particles.scale_amount_min = 0.7
	particles.scale_amount_max = 2.4
	var size := radius if radius > 0.0 else (0.014 if lifetime < 0.4 else 0.028)
	var mesh_key := Vector2i(color.to_rgba32(),roundi(size * 10000))
	if not spark_meshes.has(mesh_key):
		var shape := SphereMesh.new()
		shape.radius = size
		shape.height = size * 2.0
		shape.radial_segments = 7
		shape.rings = 3
		shape.material = material(color)
		shape.material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_meshes[mesh_key] = shape
	particles.mesh = spark_meshes[mesh_key]
	add_child(particles)
	particles.emitting = true
	effects.append([particles, lifetime + 0.10])

func flash_burst(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color("#fff9df")
	light.light_energy = 5.2
	light.omni_range = 15.0
	add_child(light)
	var fade := light.create_tween()
	fade.tween_property(light, "light_energy", 0.0, 0.16)
	fade.finished.connect(light.queue_free)
	sparks(at, Vector3.UP, 24, 0.18, Color("#fff6e2"), 8.0)
	positional_sound(10, at, -9.0)

func update_flash(delta: float) -> void:
	flash_visual_left = maxf(0.0, flash_visual_left - delta)
	flash_audio_left = maxf(0.0, flash_audio_left - delta)
	var opacity := flash_visual * pow(smoothstep(0.0, 2.4, flash_visual_left), 0.72)
	flash_overlay.color.a = opacity
	flash_overlay.visible = opacity > 0.002
	var muffled := flash_audio * smoothstep(0.0, 2.75, flash_audio_left)
	var bus := AudioServer.get_bus_index(world_audio_bus)
	if bus > 0:
		AudioServer.set_bus_effect_enabled(bus, 0, muffled > 0.005)
		AudioServer.set_bus_volume_db(bus, -37.0 * muffled)
		flash_filter.cutoff_hz = lerpf(17000.0, 310.0, pow(muffled, 0.50))

func combat_feedback(kind: int, heading: float, damages: int) -> void:
	match kind:
		0:
			var severity := clampf(damages / 65.0, 0.0, 1.0)
			damage_left = maxf(damage_left, lerpf(0.075, 0.44, severity))
			damage_heading = heading
			hurt_time = 1.0
		10:
			damage_left = maxf(damage_left, 0.16)
		1, 2:
			hit_left = 0.48 if kind == 2 else 0.19
			crosshair.eliminated = kind == 2
			play_local_sound(5, -17.0)
		3, 4, 5, 6:
			voice_queue.append(kind - 3)
			if not voice_player.playing:
				play_announcement()
		9:
			if heading > 0.01:
				flash_visual = maxf(heading, flash_overlay.color.a)
				flash_visual_left = maxf(flash_visual_left, 0.30 + heading * 4.8)
			var hearing := clampf(damages * 0.01, 0.0, 1.0)
			if hearing > 0.03:
				flash_audio = maxf(hearing, flash_audio * smoothstep(0.0, 2.0, flash_audio_left))
				flash_audio_left = maxf(flash_audio_left, 0.32 + hearing * 5.3)
				play_local_sound(9, lerpf(-27.0, -8.0, sqrt(hearing)))
			update_flash(0.0)

func play_announcement() -> void:
	if voice_queue.is_empty():
		return
	var index := voice_queue[0]
	voice_queue.remove_at(0)
	announcement.text = VOICE_LINES[index]
	announcement_left = 1.35
	if voice_tracks[index] != null:
		voice_player.stream = voice_tracks[index]
		voice_player.play()

func make_muzzle_flare() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(12):
		var angle := TAU * index / 12
		var next := TAU * (index + 1) / 12
		var radius := 0.38 if index % 2 == 0 else 0.11
		var next_radius := 0.11 if index % 2 == 0 else 0.38
		surface.add_vertex(Vector3.ZERO)
		surface.add_vertex(Vector3(cos(angle) * radius, sin(angle) * radius, 0))
		surface.add_vertex(Vector3(cos(next) * next_radius, sin(next) * next_radius, 0))
	muzzle_flare = surface.commit()
	flare_material.albedo_color = Color("#ffe89a")
	flare_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flare_material.cull_mode = BaseMaterial3D.CULL_DISABLED

func local_fire(weapon: int, command: int, actor: Dictionary, yaw: float, pitch: float, view_yaw := INF) -> void:
	var tip := Equipment.tip(weapon)
	var eye_position := Arena.sight_position(actor, view_yaw if is_finite(view_yaw) else yaw)
	var velocity := Arena.direction(yaw, pitch) * float(Equipment.SPEED[weapon])
	predicted_shots[command] = [weapon, Time.get_ticks_msec() + 550]
	spawn_tracers(-command, multiplayer.get_unique_id(), command, weapon, eye_position, velocity, 0.0)
	recoil = minf(recoil + (0.11 if weapon in Equipment.SHOTGUNS or weapon in Equipment.SNIPERS
		or weapon == Equipment.LAUNCHER else 0.05), 0.20)
	action_phase = 0.0
	action_weapon = weapon
	action_command = command
	action_sequence = maxi(action_sequence, actor.shots_fired) + 1
	action_clicks = 0
	var muzzle_parent := weapons[weapon]
	var eject_side := 1.0
	if weapon == Equipment.DUAL:
		dual_left = not dual_left
		muzzle_parent = muzzle_parent.get_node("LeftPistol" if dual_left else "RightPistol")
		tip = Vector3(0, 0.023, -0.185)
		eject_side = -1.0 if dual_left else 1.0
	if weapon == Equipment.MG and gun_models.has(actor.mount):
		muzzle_parent = gun_models[actor.mount]
		tip = Vector3(0, 0.021, -1.11)
	var muzzle := mesh_at(muzzle_parent, tip - Vector3.BACK * 0.025, muzzle_flare, Color("#ffeab7"))
	muzzle.material_override = flare_material
	muzzle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle.rotation.z = float(posmod(command, 7)) * 0.55
	muzzle.scale *= 1.31 if weapon == Equipment.LAUNCHER else (0.58 if weapon == Equipment.MG or Equipment.slot_for(weapon) == 1 else 0.87)
	if weapon in Equipment.SUPPRESSED:
		muzzle.scale *= 0.29
	effects.append([muzzle, 0.035])
	if weapon != Equipment.LAUNCHER and weapon != Equipment.REVOLVER:
		var pistol := Equipment.slot_for(weapon) == 1
		var brass := MeshInstance3D.new()
		brass.mesh = brass_meshes[pistol]
		brass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		brass.position = muzzle_parent.to_global(Vector3(eject_side * 0.06, 0.04, -0.03))
		add_child(brass)
		var eject := camera.global_basis * Vector3(eject_side * 2.4, 2.15, 0.65)
		shells.append([brass, eject, 0.42])
	play_gun(weapon, eye_position, true)

func animate_shells(delta: float) -> void:
	for index in range(shells.size() - 1, -1, -1):
		var shell: Array = shells[index]
		shell[2] -= delta
		var node: MeshInstance3D = shell[0]
		if shell[2] <= 0.0:
			node.queue_free()
			shells.remove_at(index)
			continue
		var velocity: Vector3 = shell[1]
		velocity.y -= delta * 10.0
		node.position += velocity * delta
		node.rotate_object_local(Vector3(1, 0, 1).normalized(), delta * 16)
		shell[1] = velocity

# Preserve stereo direction. Use different spectral cues for floors above/below.
func spatial_cues(source: AudioStreamPlayer3D, at: Vector3) -> void:
	var ear := camera.global_position
	var offset := at - ear
	var distance := offset.length()
	source.panning_strength = 1.65
	var behind := camera.global_basis.z.dot(offset.normalized()) > 0.35
	var blocked := distance < 48.0 and not Arena.world_hit(ear, at).is_equal_approx(at)
	var floor_change := absf(offset.y) > 2.15 and absf(offset.y) > distance * 0.13
	source.attenuation_filter_cutoff_hz = 4200.0 if behind else 10500.0
	source.attenuation_filter_db = -12.0 if behind else -6.0
	if blocked:
		source.volume_db -= 1.8
		source.attenuation_filter_cutoff_hz = 5200.0
		source.attenuation_filter_db = -9.0
	if floor_change:
		source.pitch_scale *= 1.065 if offset.y > 0 else 0.93
		source.attenuation_filter_cutoff_hz *= 1.14 if offset.y > 0 else 0.84

func play_gun(weapon: int, at: Vector3, local_shot: bool) -> void:
	var player: Node
	if local_shot:
		player = AudioStreamPlayer.new()
	else:
		var limit := 51.0 if weapon in Equipment.SUPPRESSED else 88.0
		if camera.position.distance_squared_to(at) > limit * limit:
			return
		var spatial := gun_voice(at)
		if spatial == null:
			return
		spatial.position = at
		spatial.unit_size = 9
		spatial.max_distance = 51 if weapon in Equipment.SUPPRESSED else 88
		player = spatial
	var recorded := service_shots.has(weapon)
	var nearby := local_shot or camera.global_position.distance_squared_to(at) < 225.0
	if recorded and nearby:
		var takes: Array = service_shots[weapon]
		var take := randi_range(0, takes.size() - 1)
		if takes.size() > 1 and take == last_take.get(weapon, -1):
			take = (take + randi_range(1, takes.size() - 1)) % takes.size()
		last_take[weapon] = take
		player.stream = takes[take]
	elif local_shot:
		player.stream = gun_sounds[weapon]
	else:
		player.stream = distant_gun_sounds.get(weapon, gun_sounds[weapon])
	player.bus = report_bus if recorded else world_audio_bus
	player.volume_db = (-12.0 if local_shot else -17.0) if weapon in Equipment.SUPPRESSED else (-7.0 if local_shot else -10.0)
	if weapon == Equipment.VSS:
		player.volume_db = -8.0 if local_shot else -15.0
	elif recorded:
		player.volume_db = -3.5 if local_shot else -8.5
	player.pitch_scale = randf_range(0.989, 1.011) if recorded else randf_range(0.96, 1.04)
	if not local_shot:
		spatial_cues(player, at)
	if local_shot:
		add_child(player)
		player.finished.connect(player.queue_free)
	player.play()

func gun_voice(at: Vector3) -> AudioStreamPlayer3D:
	var farthest: AudioStreamPlayer3D
	var farthest_distance := camera.position.distance_squared_to(at)
	for voice in remote_gun_audio:
		if not voice.playing:
			return voice
		var distance := camera.position.distance_squared_to(voice.position)
		if distance > farthest_distance:
			farthest = voice
			farthest_distance = distance
	if remote_gun_audio.size() < 24:
		var voice := AudioStreamPlayer3D.new()
		add_child(voice)
		remote_gun_audio.append(voice)
		return voice
	if farthest:
		farthest.stop()
	return farthest

func remote_muzzle(from: Vector3, direction: Vector3, weapon: int) -> void:
	var flare := MeshInstance3D.new()
	flare.mesh = muzzle_flare
	flare.material_override = flare_material
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.position = from + direction * 0.48
	add_child(flare)
	flare.look_at(flare.position + direction, Vector3.RIGHT if absf(direction.y)>0.98 else Vector3.UP)
	flare.scale = Vector3.ONE * (0.18 if weapon in Equipment.SUPPRESSED else 0.44)
	effects.append([flare, 0.032])

func make_gun_sound(weapon: int) -> AudioStreamWAV:
	if weapon in Equipment.SUPPRESSED:
		return WeaponAudio.suppressed_shot(weapon, true)
	if service_shots.has(weapon):
		return service_shots[weapon][0]
	var recording := "res://audio/shot_%s.wav" % GUN_RECORDINGS[weapon]
	var source: AudioStreamWAV
	if weapon in [Equipment.UMP,Equipment.DEAGLE,Equipment.MG3] and FileAccess.file_exists(recording):
		# The editor may import WAV as QOA. The transient filter needs PCM samples.
		source = AudioStreamWAV.load_from_file(recording,{"compress/mode":0})
	elif ResourceLoader.exists(recording):
		source = load(recording) as AudioStreamWAV
	elif FileAccess.file_exists(recording):
		source = AudioStreamWAV.load_from_file(recording)
	if source != null:
		if weapon in [Equipment.UMP, Equipment.MG3, Equipment.DEAGLE]:
			return WeaponAudio.shot(source, weapon)
		return source
	if weapon < 3:
		return sounds[4 if weapon == Equipment.LAUNCHER else weapon]
	var tones := [0.0, 0.0, 0.0, 0.0, 71.0, 92.0, 154.0, 53.0, 86.0, 93.0, 164.0, 110.0, 0.0, 0.0, 108.0,
		169.0, 135.0, 91.0, 0.0]
	var bottom: float = tones[weapon]
	var heavy := weapon in Equipment.SHOTGUNS or weapon in Equipment.SNIPERS
	var suppressed := weapon in Equipment.SUPPRESSED
	var decay := 10.0 if weapon == Equipment.AWP else (18.0 if heavy else 31.0)
	var length := 12300 if heavy else 5300
	var bytes := PackedByteArray()
	bytes.resize(length * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7499 + weapon * 103
	var filter := 0.0
	for index in range(length):
		var time := index / 24000.0
		var noise := rng.randf_range(-1, 1)
		filter = lerpf(filter, noise, 0.17 if heavy else 0.31)
		var transient := noise * exp(-time * (264.0 if suppressed else 120.0))
		var bass := sin(TAU * bottom * time) * exp(-time * (decay * 2.0)) * (0.75 if heavy else 0.46)
		var tail := filter * exp(-time * decay) * (1.52 if heavy else 0.91)
		if weapon == Equipment.NOVA or weapon in Equipment.SNIPERS:
			var action := time - (0.245 if weapon == Equipment.NOVA else 0.32)
			if action > 0.0:
				tail += (noise * 0.20 + sin(TAU * 1090.0 * action) * 0.20) * exp(-action * 58.0)
		bytes.encode_s16(index * 2, roundi(clampf(transient + bass + tail, -1.0, 1.0) * 24600))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 24000
	stream.data = bytes
	return stream

func play_local_sound(kind: int, level: float) -> void:
	var audio := AudioStreamPlayer.new()
	audio.stream = sounds[kind]
	audio.volume_db = level
	if kind != 9:
		audio.bus = world_audio_bus
	if kind in [0, 1, 4, 6]:
		audio.pitch_scale = randf_range(0.95, 1.05)
	add_child(audio)
	audio.finished.connect(audio.queue_free)
	audio.play()

var impact_voices: Array[AudioStreamPlayer3D] = []

func positional_sound(kind: int, at: Vector3, level: float) -> void:
	if camera.position.distance_squared_to(at) > 55.0 * 55.0:
		return
	var audio: AudioStreamPlayer3D
	if kind == 2:
		for voice in impact_voices:
			if not voice.playing:
				audio = voice
				break
		if audio == null and impact_voices.size() >= 16:
			return
	if audio == null:
		audio = AudioStreamPlayer3D.new()
		add_child(audio)
		if kind == 2:
			impact_voices.append(audio)
		else:
			audio.finished.connect(audio.queue_free)
	audio.pitch_scale = 1.0
	audio.position = at
	audio.stream = sounds[kind]
	audio.bus = world_audio_bus
	audio.volume_db = level
	audio.unit_size = 4
	audio.max_distance = 55
	spatial_cues(audio, at)
	audio.play()

func reload_beats(weapon: int, before: float, progress: float, at: Vector3 = Vector3.INF) -> void:
	if not reload_sounds.has(weapon) or weapon in Equipment.SHOTGUNS:
		return
	for index in range(RELOAD_BEATS.size()):
		if before < RELOAD_BEATS[index] and progress >= RELOAD_BEATS[index]:
			play_handling(weapon, index, at, at == Vector3.INF)

func play_handling(weapon: int, step: int, at: Vector3, local: bool) -> void:
	var player: Node
	if local:
		player = AudioStreamPlayer.new()
	else:
		var spatial := AudioStreamPlayer3D.new()
		spatial.position = at
		spatial.unit_size = 3.5
		spatial.max_distance = 28.0
		player = spatial
	player.stream = reload_sounds[weapon][step]
	player.bus = world_audio_bus
	player.volume_db = -16.0 if local else -25.0
	if not local:
		spatial_cues(player, at)
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

func make_sound(kind: int) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 24000
	var data := PackedByteArray()
	var length: int = [6520, 4500, 3500, 18000, 10400, 2350, 3100, 2900, 4400, 80000, 9800, 4600][kind]
	data.resize(length * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 245 + kind * 29
	var filtered := 0.0
	for sample in range(length):
		var time := sample / 24000.0
		var noise := rng.randf_range(-1, 1)
		filtered = lerpf(filtered, noise, 0.13)
		var crack := noise * exp(-time * (135 if kind == 2 else 74))
		var tail := filtered * 1.8 * exp(-time * 21)
		var tone := sin(TAU * (100 + 50 * kind) * time) * exp(-time * 42) * 0.48
		if kind == 0 or kind == 1:
			var ring := maxf(0.0, time - 0.019)
			var action := sin(TAU * 1850.0 * ring) * exp(-ring * 140.0) if time >= 0.019 else 0.0
			crack = noise * 1.23 * exp(-time * (158.0 if kind == 0 else 186.0))
			tail = filtered * exp(-time * (20.0 if kind == 0 else 32.0)) * 1.26 + action * 0.20
			tone = sin(TAU * (107.0 if kind == 0 else 162.0) * time) * exp(-time * 43.0) * 0.63
		elif kind == 3:
			tail = filtered * exp(-time * 6.5) * 3.1
			tone = sin(TAU * (62.0 * time - 18.0 * time * time)) * exp(-time * 8) * 0.72
		elif kind == 4:
			tail = filtered * exp(-time * 11.0) * 2.6
			tone = sin(TAU * 79.0 * time) * exp(-time * 17.0) * 0.73
		elif kind == 5:
			tail = 0.0
			tone = sin(TAU * 980.0 * time) * exp(-time * 61.0) * 0.48
		elif kind == 6:
			crack *= 0.23
			tail = filtered * exp(-time * 36.0) * 1.65
			tone = sin(TAU * 85.0 * time) * exp(-time * 29.0) * 0.32
		elif kind == 7:
			crack = noise * 0.44 * exp(-time * 140.0)
			tail = filtered * exp(-time * 53.0) * 0.64
			tone = sin(TAU * 1310.0 * time) * exp(-time * 92.0) * 0.27
		elif kind == 8:
			var touch := exp(-time * 130.0)
			var scrape := smoothstep(0.008, 0.028, time) * (1.0 - smoothstep(0.045, 0.082, time))
			var seat := time - 0.073
			var latch := exp(-maxf(0.0, seat) * 96.0) if seat >= 0.0 else 0.0
			crack = noise * (touch * 0.19 + scrape * 0.27 + latch * 0.41)
			tail = filtered * (0.25 * scrape + 0.58 * latch)
			tone = sin(TAU * 390.0 * time) * touch * 0.26
			tone += (sin(TAU * 1710.0 * seat) * 0.25 + sin(TAU * 2670.0 * seat) * 0.15) * latch
		elif kind == 9:
			crack = 0.0
			tail = filtered * exp(-time * 3.2) * 0.15
			tone = (sin(TAU * 2800.0 * time) * 0.28 + sin(TAU * 3560.0 * time) * 0.115) * exp(-time * 1.50)
		elif kind == 10:
			crack = noise * 1.7 * exp(-time * 165.0)
			tail = filtered * exp(-time * 19.0) * 1.03
			tone = sin(TAU * 192.0 * time) * exp(-time * 74.0) * 0.58
		elif kind == 11:
			var run := smoothstep(0.0, 0.018, time) * (1.0 - smoothstep(0.098, 0.184, time))
			crack = noise * 0.16 * run
			tail = filtered * run * 0.24
			tone = (sin(TAU * (420.0 * time + 170.0 * time * time)) * 0.39 + sin(TAU * 1043.0 * time) * 0.19) * run
		data.encode_s16(sample * 2, roundi(clampf(crack + tail + tone, -1, 1) * 25000))
	stream.data = data
	return stream
