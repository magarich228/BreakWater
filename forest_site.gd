extends RefCounted

const Arena = preload("res://arena.gd")
const Forest = preload("res://forest_layout.gd")
const Site = preload("res://construction_site.gd")
const Hull = preload("res://map_hull.gd")
const PALETTE := {
	"wall": Color("#a6a394"), "floor": Color("#807d6d"), "roof": Color("#3d5354"),
	"timber": Color("#715342"), "sand": Color("#988362"), "crate": Color("#8d7047"),
	"ladder": Color("#405051"), "rung": Color("#81816b"),
}

static func build(view: Node3D) -> void:
	Forest.build()
	Site.make_terrain(view, PackedColorArray([Color("#354a25"), Color("#728046"), Color("#8a7660")]), Forest.TERRAIN_STRIDE)
	for item: Array in Forest.objects:
		var box: AABB = item[0]
		if item[1] == "border":
			view.ragdoll_surface(box.get_center(), box.size)
			continue
		view.ragdoll_surface(box.get_center(), box.size)
		if item[1] == "sand":
			sandbags(view, box)
		else:
			view.box(view.map_root, box.get_center(), box.size, PALETTE[item[1]])
			if item[1] == "wall" and box.size.x > 3.0:
				view.box(view.map_root, box.get_center() + Vector3(0, -0.25, box.size.z * 0.5),
					Vector3(box.size.x * 0.98, 0.055, 0.04), PALETTE["floor"])
	for hull: Hull in Forest.hulls.values():
		hull.add_static_body(view.map_root)
	populate(view)
	for side in [-1, 1]:
		for index in range(-int(Forest.LIMIT) + 2, int(Forest.LIMIT) - 1, 4):
			for swap in [false, true]:
				var x: float = float(index) if swap else side * (Forest.LIMIT - 0.1)
				var z: float = side * (Forest.LIMIT - 0.1) if swap else float(index)
				var g := Forest.ground(x, z)
				view.cylinder(view.map_root, Vector3(x, g + 0.95, z), 0.065, 2.0, Color("#6a6b60"))
				if index < Forest.LIMIT - 2.0:
					for y in [0.49, 1.24, 1.84]:
						var end := Vector3(x + (4 if swap else 0), 0, z + (0 if swap else 4))
						end.y = Forest.ground(end.x, end.z) + y
						Site.beam(view, Vector3(x, g + y, z), end, 0.027, Color("#5f6257"))

static func sandbags(view: Node3D, bounds: AABB) -> void:
	var along_x := bounds.size.x > bounds.size.z
	var size := maxf(bounds.size.x, bounds.size.z)
	var depth := minf(bounds.size.x, bounds.size.z)
	view.box(view.map_root, bounds.get_center(), bounds.size, PALETTE["sand"].darkened(0.22))
	var count := maxi(2, roundi(size / 0.54))
	var rows := maxi(2, roundi(bounds.size.y / 0.24))
	var bag := CapsuleMesh.new()
	bag.radius = 0.155
	bag.height = 0.54
	bag.radial_segments = 8
	bag.rings = 3
	bag.material = view.material(PALETTE["sand"])
	for row in range(rows):
		for index in range(count):
			var segment := (float(index) + 0.5) * size / count - size * 0.5
			var at := bounds.get_center() + Vector3(segment if along_x else 0.0, 0, 0.0 if along_x else segment)
			at.y = bounds.position.y + (row + 0.5) * bounds.size.y / rows
			var part: MeshInstance3D = view.mesh_at(view.map_root, at, bag, PALETTE["sand"])
			part.rotation.z = PI * 0.5 if along_x else 0.0
			part.rotation.x = 0.0 if along_x else PI * 0.5
			var width_scale := (depth + 0.055) / (bag.radius * 2.0)
			var height_scale := bounds.size.y / rows / (bag.radius * 2.0)
			var length_scale := size / count / bag.height
			part.scale = Vector3(height_scale, length_scale, width_scale) if along_x else Vector3(width_scale, length_scale, height_scale)

static func populate(view: Node3D) -> void:
	var wood: Array = []
	var greens: Array = []
	var stones: Array = []
	for item: Array in Forest.trees:
		wood.append([item[0].pose, Color("#5d4530").lightened(float(item[1]) * 0.19)])
	for item: Array in Forest.canopies:
		greens.append([item[0], Color("#1f4030").lerp(Color("#5e734b"), float(item[1]) * 0.75 + int(item[2]) * 0.075)])
	for item: Array in Forest.rocks:
		var tone: float = item[1]
		stones.append([item[0].pose, Color("#696d64").lerp(Color("#b1aa91"), tone)])
	batch(view, Forest.trunk_mesh, wood)
	batch(view, Forest.canopy_mesh, greens)
	batch(view, Forest.rock_mesh, stones)
	var rails: Array = []
	for hull: Hull in Forest.stair_rails:
		rails.append([hull.pose, PALETTE["timber"].lightened(0.13)])
	batch(view, Forest.stair_rail_mesh, rails)
	var grass := PrismMesh.new()
	grass.size = Vector3(0.21, 0.43, 0.025)
	var blades: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 252
	for index in range(7400):
		var x := rng.randf_range(-101.0, 101.0)
		var z := rng.randf_range(-101.0, 101.0)
		if Forest.road_distance(Vector2(x, z)) < 2.45:
			continue
		var at := Vector3(x, Forest.ground(x, z) + 0.16, z)
		var scale := rng.randf_range(0.61, 1.28)
		blades.append([Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale), at),
			Color("#4a622d").lerp(Color("#91944a"), rng.randf())])
	batch(view, grass, blades, false)

static func batch(view: Node3D, mesh: Mesh, items: Array, shadows: bool = true) -> void:
	var inst := MultiMeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.92
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if mesh is PrimitiveMesh:
		mesh.material = material
	else:
		mesh.surface_set_material(0, material)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = items.size()
	for index in range(items.size()):
		multi.set_instance_transform(index, items[index][0])
		multi.set_instance_color(index, items[index][1])
	inst.multimesh = multi
	if not shadows:
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.map_root.add_child(inst)
