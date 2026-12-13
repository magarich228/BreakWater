extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Forest = preload("res://src/shared/maps/forest_layout.gd")
const Site = preload("res://src/client/maps/construction_site.gd")
const Hull = preload("res://src/shared/maps/map_hull.gd")
const PALETTE := {
	"wall": Color("#a6a394"), "floor": Color("#807d6d"), "roof": Color("#3d5354"),
	"timber": Color("#715342"), "sand": Color("#988362"), "crate": Color("#8d7047"),
	"ladder": Color("#405051"), "rung": Color("#81816b"),
	"brick": Color("#896458"), "steel": Color("#65746d"),
}

static func build(view: Node3D) -> void:
	Forest.build()
	Site.make_terrain(view, PackedColorArray([Color("#354a25"), Color("#728046"), Color("#8a7660")]), Forest.TERRAIN_STRIDE)
	var structures := []
	var bags := []
	for item: Array in Forest.objects:
		var box: AABB = item[0]
		view.ragdoll_surface(box.get_center(), box.size)
		if item[1] == "border":
			continue
		var color: Color = PALETTE[item[1]]
		if item[1] == "sand":
			sandbags(bags, box)
			color = color.darkened(0.22)
		structures.append([Transform3D(Basis.from_scale(box.size), box.get_center()), color])
	var blocks := BoxMesh.new()
	blocks.size = Vector3.ONE
	batch(view, blocks, structures)
	var bag := CapsuleMesh.new()
	bag.radius = 0.155
	bag.height = 0.54
	bag.radial_segments = 8
	bag.rings = 3
	batch(view, bag, bags, false, 62.0)
	for hull: Hull in Forest.hulls.values():
		hull.add_static_body(view.map_root)
	populate(view)
	var fence := []
	for side in [-1, 1]:
		for index in range(-int(Forest.LIMIT) + 2, int(Forest.LIMIT) - 1, 4):
			for swap in [false, true]:
				var x: float = float(index) if swap else side * (Forest.LIMIT - 0.1)
				var z: float = side * (Forest.LIMIT - 0.1) if swap else float(index)
				var g := Forest.ground(x, z)
				fence.append([Transform3D(Basis.from_scale(Vector3(0.092, 2.0, 0.092)), Vector3(x, g + 0.95, z)), Color("#6a6b60")])
				if index < Forest.LIMIT - 2.0:
					for y in [0.49, 1.24, 1.84]:
						var end := Vector3(x + (4 if swap else 0), 0, z + (0 if swap else 4))
						end.y = Forest.ground(end.x, end.z) + y
						var start := Vector3(x, g + y, z)
						var axis := end - start
						var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(0.027, axis.length(), 0.027))
						fence.append([Transform3D(basis, start.lerp(end, 0.5)), Color("#5f6257")])
	batch(view, blocks, fence, false, 109.0)

static func sandbags(items: Array, bounds: AABB) -> void:
	var along_x := bounds.size.x > bounds.size.z
	var size := maxf(bounds.size.x, bounds.size.z)
	var depth := minf(bounds.size.x, bounds.size.z)
	var count := maxi(2, roundi(size / 0.54))
	var rows := maxi(2, roundi(bounds.size.y / 0.24))
	for row in range(rows):
		for index in range(count):
			var segment := (float(index) + 0.5) * size / count - size * 0.5
			var at := bounds.get_center() + Vector3(segment if along_x else 0.0, 0, 0.0 if along_x else segment)
			at.y = bounds.position.y + (row + 0.5) * bounds.size.y / rows
			var width_scale := (depth + 0.055) / 0.31
			var height_scale := bounds.size.y / rows / 0.31
			var length_scale := size / count / 0.54
			var scale := Vector3(height_scale, length_scale, width_scale) if along_x else Vector3(width_scale, length_scale, height_scale)
			var axis := Vector3.BACK if along_x else Vector3.RIGHT
			items.append([Transform3D(Basis(axis, PI * 0.5).scaled_local(scale), at), PALETTE["sand"]])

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
	batch(view, grass, blades, false, 43.0, 16.0)

static func batch(view: Node3D, mesh: Mesh, items: Array, shadows: bool = true, view_range := 0.0, span := 26.0) -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.92
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var chunks := {}
	for item: Array in items:
		var pose: Transform3D = item[0]
		var key := Vector2i(floori(pose.origin.x / span), floori(pose.origin.z / span))
		if not chunks.has(key):
			chunks[key] = []
		chunks[key].append(item)
	for key: Vector2i in chunks:
		var center := Vector3((key.x + 0.5) * span, 0, (key.y + 0.5) * span)
		var inst := MultiMeshInstance3D.new()
		inst.position = center
		inst.material_override = material
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = mesh
		var entries: Array = chunks[key]
		multi.instance_count = entries.size()
		for index in range(entries.size()):
			var pose: Transform3D = entries[index][0]
			pose.origin -= center
			multi.set_instance_transform(index, pose)
			multi.set_instance_color(index, entries[index][1])
		inst.multimesh = multi
		inst.visibility_range_end = view_range
		if not shadows:
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.map_root.add_child(inst)
