extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Layout = preload("res://src/shared/maps/construction_layout.gd")
const Hull = preload("res://src/shared/maps/map_hull.gd")
const CONCRETE := Color("#848a8b")
const SLAB := Color("#646d72")
const STEEL := Color("#40494c")
const GROUND := Color("#646361")
const PAINT := Color("#d2a64e")

static func build(view: Node3D) -> void:
	make_terrain(view)
	for deck: AABB in Layout.decks:
		solid(view, deck, SLAB)
		view.box(view.map_root, Vector3(deck.get_center().x, deck.end.y - 0.045, deck.position.z),
			Vector3(deck.size.x, 0.08, 0.055), CONCRETE.lightened(0.10))
	for wall: AABB in Layout.walls:
		solid(view, wall, CONCRETE if wall.size.y >= 1.4 else SLAB)
		if wall.size.y > 4.0:
			for y in [2.83, 5.83]:
				view.box(view.map_root, Vector3(wall.get_center().x, y, wall.get_center().z),
					Vector3(wall.size.x + 0.035, 0.18, wall.size.z + 0.035), SLAB)
		elif wall.size.x > 3.0 and wall.size.y < 3.1:
			for sign_z in [-1, 1]:
				var front := wall.get_center() + Vector3(0, 0.46, sign_z * (wall.size.z * 0.5 + 0.008))
				view.box(view.map_root, front, Vector3(wall.size.x * 0.84, 0.033, 0.014), SLAB.darkened(0.13))
	for step: AABB in Layout.steps:
		solid(view, step, CONCRETE.darkened(0.08))
	for pallet: AABB in Layout.climbable:
		solid(view, pallet, Color("#77716a"))
		for offset in [-0.32, 0.0, 0.32]:
			view.box(view.map_root, Vector3(pallet.get_center().x + offset * pallet.size.x, pallet.end.y - 0.02,
				pallet.get_center().z), Vector3(0.035, 0.055, pallet.size.z + 0.01), PAINT.darkened(0.32))

	var steel_colors := {"paint": PAINT, "steel": STEEL, "post": PAINT.darkened(0.18), "roof": STEEL.darkened(0.14)}
	for entry: Array in Layout.steel:
		var part: Hull = entry[0]
		var visual: MeshInstance3D = view.mesh_at(view.map_root, part.pose.origin, Layout.steel_mesh, steel_colors[entry[1]])
		visual.transform = part.pose
		part.add_static_body(view.map_root)
	for x in [-7.47, 7.57, 0.09]:
		for z in [-6.10, 6.05]:
			for bend in [-0.14, 0.12]:
				view.cylinder(view.map_root, Vector3(x + bend, 6.62, z) * Layout.FOOTPRINT, 0.020, 1.10, Color("#916044"))
	for panel: AABB in Layout.PERIMETER:
		solid(view, panel, STEEL)
		var center := panel.get_center()
		if panel.size.x < panel.size.z:
			for z in range(-30, 31, 5):
				view.box(view.map_root, Vector3(center.x - signf(center.x) * 0.41, 2.1, z),
					Vector3(0.06, 4.3, 0.12), CONCRETE.darkened(0.20))
		else:
			for x in range(-30, 31, 5):
				view.box(view.map_root, Vector3(x, 2.1, center.z - signf(center.z) * 0.41),
					Vector3(0.12, 4.3, 0.06), CONCRETE.darkened(0.20))

static func make_terrain(view: Node3D, colors: PackedColorArray = [], stride: int = Layout.TERRAIN_STRIDE,
		palette: Callable = Callable()) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var border := int(Arena.bounds()) + 4
	for x in range(-border, border, stride):
		for z in range(-border, border, stride):
			for corner: Vector2i in [Vector2i(x, z), Vector2i(x + stride, z), Vector2i(x, z + stride),
					Vector2i(x + stride, z), Vector2i(x + stride, z + stride), Vector2i(x, z + stride)]:
				var cx := float(corner.x)
				var cz := float(corner.y)
				var floor_y := Arena.ground(cx, cz)
				var color := GROUND.lerp(Color("#827766"), smoothstep(5.5, 15.5, absf(cx)) * 0.40)
				if palette.is_valid():
					color = palette.call(cx, cz, floor_y)
				elif not colors.is_empty():
					var road := Arena.Forest.road_distance(Vector2(cx, cz))
					var growth := sin(cx * 0.33 + cz * 0.2) * cos(cz * 0.21) * 0.5 + 0.5
					color = colors[0].lerp(colors[1], growth).lerp(colors[2], 1.0 - smoothstep(0.7, 3.2, road))
				var grain := sin(cx * 2.71 + cz * 0.79) * cos(cz * 1.22 - cx * 0.37) * 0.036
				surface.set_color(color.lightened(grain) if grain >= 0 else color.darkened(-grain))
				surface.set_normal(Vector3(Arena.ground(cx - 0.12, cz) - Arena.ground(cx + 0.12, cz),
					0.24, Arena.ground(cx, cz - 0.12) - Arena.ground(cx, cz + 0.12)).normalized())
				surface.add_vertex(Vector3(cx, floor_y, cz))
	surface.index()
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = surface.commit()
	var concrete := StandardMaterial3D.new()
	concrete.vertex_color_use_as_albedo = true
	concrete.cull_mode = BaseMaterial3D.CULL_DISABLED
	floor_mesh.material_override = concrete
	view.map_root.add_child(floor_mesh)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 2
	floor_body.collision_mask = 0
	view.map_root.add_child(floor_body)
	var terrain_collision := CollisionShape3D.new()
	var trimesh: ConcavePolygonShape3D = floor_mesh.mesh.create_trimesh_shape()
	trimesh.backface_collision = true
	terrain_collision.shape = trimesh
	floor_body.add_child(terrain_collision)
	return floor_mesh

static func solid(view: Node3D, box: AABB, color: Color) -> void:
	view.box(view.map_root, box.get_center(), box.size, color)
	view.ragdoll_surface(box.get_center(), box.size)

static func beam(view: Node3D, start: Vector3, end: Vector3, thickness: float, color: Color) -> void:
	var axis := end - start
	var piece: MeshInstance3D = view.box(view.map_root, start.lerp(end, 0.5),
		Vector3(thickness, axis.length(), thickness), color)
	piece.quaternion = Quaternion(Vector3.UP, axis.normalized())
