extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Terrain = preload("res://src/client/maps/construction_site.gd")
const Trench = Arena.Trench
const CONCRETE := Color("#6a6b63")
const GRAY_WOOD := Color("#473f37")
const RUST := Color("#645148")
const CANVAS := Color("#766e58")
const BOX_COLORS := {
	"concrete": CONCRETE, "roof": Color("#54564f"), "boards": GRAY_WOOD,
	"sand": CANVAS, "crates": Color("#514b3c"), "boundary": Color("#47453f"),
}

static func build(view: Node3D) -> void:
	var soil := Terrain.make_terrain(view, [], 1, Trench.terrain_color)
	var noise := FastNoiseLite.new()
	noise.seed = 1943
	noise.frequency = 0.12
	var grain := NoiseTexture2D.new()
	grain.width = 128
	grain.height = 128
	grain.seamless = true
	grain.noise = noise
	var shades := Gradient.new()
	shades.colors = PackedColorArray([Color("#828078"), Color("#dfd9cf")])
	grain.color_ramp = shades
	var dirt_noise := FastNoiseLite.new()
	dirt_noise.seed = 1921
	dirt_noise.frequency = 0.16
	var dirt := NoiseTexture2D.new()
	dirt.width = 256
	dirt.height = 256
	dirt.seamless = true
	dirt.noise = dirt_noise
	var dirt_values := Gradient.new()
	dirt_values.offsets = PackedFloat32Array([0.0, 0.38, 0.68, 1.0])
	dirt_values.colors = PackedColorArray([Color("#60615b"), Color("#888578"), Color("#d0cdc1"), Color("#f0e9d8")])
	dirt.color_ramp = dirt_values
	var soil_material := soil.material_override as StandardMaterial3D
	soil_material.albedo_texture = dirt
	soil_material.uv1_triplanar = true
	soil_material.uv1_scale = Vector3(0.39, 0.39, 0.39)
	soil_material.roughness = 0.99
	var masonry := {}
	var bags: Array[Transform3D] = []
	for kind: String in BOX_COLORS:
		var material: StandardMaterial3D = view.material(BOX_COLORS[kind])
		material.albedo_texture = grain
		material.uv1_triplanar = true
		material.uv1_scale = Vector3(0.7, 0.7, 0.7)
		masonry[kind] = material
	for entry: Array in Trench.structures:
		var bounds: AABB = entry[0]
		var kind: String = entry[1]
		if kind == "sand":
			append_sandbags(bags, bounds)
		else:
			var wall: MeshInstance3D = view.box(view.map_root, bounds.get_center(), bounds.size, BOX_COLORS[kind])
			wall.material_override = masonry[kind]
			if kind == "boards":
				face_boards(view, bounds)
				if bounds.size.y < 2.0:
					for along in [-0.38, 0.38]:
						var at := bounds.get_center() + Vector3(0, 0.07, bounds.size.z * along)
						view.box(view.map_root, at, Vector3(0.29, bounds.size.y + 0.25, 0.14), GRAY_WOOD.darkened(0.19))
		view.ragdoll_surface(bounds.get_center(), bounds.size)
	var sack := SphereMesh.new()
	sack.radial_segments = 8
	sack.rings = 4
	sack.material = masonry["sand"]
	add_batch(view.map_root, sack, bags)
	floor_mats(view)
	field_details(view)
	for lane: int in range(Trench.LANES.size()):
		for side in [-1, 1]:
			var x: float = Trench.LANES[lane] - 2.0 * side
			var at := Vector3(x, 0.19, 6.81 * side)
			sign_at(view, at, "ПОСТ  " + char(65 + lane), side)
	for side in [-1, 1]:
		for door in [-4, 4]:
			sign_at(view, Vector3(door, -0.24, side * 49.81), "БЛИНДАЖ", -side)
			var at := Vector3(door, 0.13, side * 49.79)
			view.box(view.map_root, at, Vector3(0.23, 0.15, 0.16), Color("#e0c89b"))
		for x in [-5.7, 5.7]:
			var lamp := OmniLight3D.new()
			lamp.light_color = Color("#d0b181")
			lamp.light_energy = 0.55
			lamp.omni_range = 5.5
			lamp.position = Vector3(x, 0.05, 54.9 * side)
			view.map_root.add_child(lamp)

static func sign_at(view: Node3D, at: Vector3, caption: String, side: int) -> void:
	var sign := Label3D.new()
	sign.text = caption
	sign.font_size = 30
	sign.outline_size = 1
	sign.modulate = Color("#d8cbb1")
	sign.pixel_size = 0.007
	sign.position = at
	sign.rotation.y = PI if side < 0 else 0.0
	view.map_root.add_child(sign)

static func face_boards(view: Node3D, bounds: AABB) -> void:
	var long_z := bounds.size.z > bounds.size.x
	var width := bounds.size.z if long_z else bounds.size.x
	for index in range(1, floori(width / 0.37)):
		for side in [-1, 1]:
			var offset := index * 0.37 - width / 2.0
			var raised := Vector3(side * (bounds.size.x * 0.5 + 0.009), 0.0, offset) if long_z \
				else Vector3(offset, 0.0, side * (bounds.size.z * 0.5 + 0.009))
			var size := Vector3(0.019, bounds.size.y * 0.97, 0.032) if long_z else Vector3(0.032, bounds.size.y * 0.97, 0.019)
			view.box(view.map_root, bounds.get_center() + raised, size, GRAY_WOOD.darkened(0.23))

static func append_sandbags(bags: Array[Transform3D], bounds: AABB) -> void:
	var count := maxi(2, roundi(bounds.size.x / 0.68))
	var width := bounds.size.x / count
	for row in range(3):
		for col in range(count):
			var at := Vector3(bounds.position.x + (col + 0.5) * width, bounds.position.y + (row + 0.52) * bounds.size.y / 3.0,
				bounds.get_center().z + sin(col * 1.7 + row) * 0.035)
			var basis := Basis(Vector3.UP, sin(col * 2.1 + row) * 0.085)
			basis = basis.scaled_local(Vector3(width * 1.12, bounds.size.y * 0.39, bounds.size.z * 1.06))
			bags.append(Transform3D(basis, at))

static func add_batch(parent: Node3D, mesh: Mesh, pieces: Array[Transform3D]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = pieces.size()
	for index in range(pieces.size()):
		batch.set_instance_transform(index, pieces[index])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	parent.add_child(instance)

static func floor_mats(view: Node3D) -> void:
	var mat := BoxMesh.new()
	mat.size = Vector3(0.52, 0.045, 1.78)
	var wood: StandardMaterial3D = view.material(GRAY_WOOD.lightened(0.10))
	wood.vertex_color_use_as_albedo = true
	mat.material = wood
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mat
	batch.instance_count = Trench.duckboards.size() * 3
	for index in range(Trench.duckboards.size()):
		var board := Trench.duckboards[index]
		var basis := Basis(Vector3.UP, -board.z)
		for slat in range(3):
			var position := Vector3(board.x, 0, board.y) + basis.x * (slat - 1) * 0.53
			position.y = Trench.ground(position.x, position.z) + 0.023
			batch.set_instance_transform(index * 3 + slat, Transform3D(basis, position))
			batch.set_instance_color(index * 3 + slat, Color.WHITE.darkened(0.20 + 0.14 * sin(index + slat)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	view.map_root.add_child(node)

static func field_details(view: Node3D) -> void:
	var posts: Array[Transform3D] = []
	var wire: Array[Transform3D] = []
	for side in [-1, 1]:
		for offset in range(-60, 61, 4):
			posts.append(Transform3D(Basis.IDENTITY, Vector3(63.56 * side, 1.43, offset)))
			posts.append(Transform3D(Basis.IDENTITY, Vector3(offset, 1.43, 63.56 * side)))
			for y: float in [1.29, 1.78, 2.29]:
				wire.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(63.64 * side, y, offset)))
				wire.append(Transform3D(Basis.IDENTITY, Vector3(offset, y, 63.64 * side)))
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.18, 3.12, 0.18)
	post_mesh.material = view.material(GRAY_WOOD)
	add_batch(view.map_root, post_mesh, posts)
	var wire_mesh := BoxMesh.new()
	wire_mesh.size = Vector3(3.92, 0.028, 0.028)
	wire_mesh.material = view.material(RUST)
	add_batch(view.map_root, wire_mesh, wire)
	for crater: Vector3 in Trench.CRATERS:
		for side in [-1, 1]:
			var at := Vector3(crater.x * side, 0, crater.y * side)
			at.y = Trench.ground(at.x, at.z) + 0.045
			var water := CylinderMesh.new()
			water.top_radius = crater.z * 0.20
			water.bottom_radius = water.top_radius
			water.height = 0.015
			water.radial_segments = 14
			var puddle: MeshInstance3D = view.mesh_at(view.map_root, at, water, Color("#403e35"))
			puddle.scale.z = 0.73
			var metal: StandardMaterial3D = puddle.material_override
			metal.roughness = 0.22
