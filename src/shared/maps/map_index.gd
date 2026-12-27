extends RefCounted

# Read the editor scene once per map. Prediction, server queries and physics
# all use the same CollisionShape3D resources, including the terrain triangles.
const Hull = preload("res://src/shared/maps/map_hull.gd")
const F = preload("res://src/shared/maps/forest_layout.gd")
const C = preload("res://src/shared/maps/construction_layout.gd")
const T = preload("res://src/shared/maps/trench_layout.gd")
const D = preload("res://src/shared/maps/district_layout.gd")
const PATHS = ["construction", "forest", "trenches", "district"]
static var scenes: Dictionary[int, PackedScene] = {}
static var grids: Array = [{}, {}, {}, {}]
static var heights: Array = [[], [], [], []]
static var homes := [[], [], [], []]
static var reinforcements := [[], [], [], []]
static var bases: Array = [[], [], [], []]

static func ensure(id: int) -> void:
	if scenes.has(id):
		return
	var scene := load("res://src/shared/scenes/maps/%s.tscn" % PATHS[id]) as PackedScene
	var root := scene.instantiate() as Node3D
	var layout: Script = [C,F,T,D][id]
	if id == 3:
		for pane: MeshInstance3D in root.get_node("Glass").get_children():
			var box := world_pose(pane) * pane.mesh.get_aabb()
			D.by_box[box] = D.panes.size()
			D.panes.append(box)
			F.index_box(D.windows,box.grow(0.3))
			D.by_box[box.grow(0.3)] = D.by_box[box]
	if id == 1:
		for path: Path3D in root.get_node("Roads").get_children():
			var road := []
			for i in path.curve.point_count:
				var pos := world_pose(path)*path.curve.get_point_position(i)
				road.append(Vector2(pos.x,pos.z))
			F.roads.append(road)
		F.index_roads()
		for pos in points(root.get_node("Flanking")):
			F.flank_waypoints.append(Vector2(pos.x,pos.z))
		for marker: Marker3D in root.get_node("Vehicles").get_children():
			var pose := world_pose(marker)
			F.atv_spawns.append(Vector2(pose.origin.x, pose.origin.z))
			F.atv_headings.append(pose.basis.get_euler().y)
	layout.FLAGS.assign(points(root.get_node("Flags")))
	bases[id] = points(root.get_node("Spawns"))
	for spawn in root.get_node("Spawns").get_children():
		homes[id].append(points(spawn))
	for flag in root.get_node("Flags").get_children():
		reinforcements[id].append(points(flag))
	if id != 0:
		layout.mounts.assign(points(root.get_node("Mounts")))
	if id != 2:
		for start: Marker3D in root.get_node("Stairs").get_children():
			layout.stairs.append([world_pose(start).origin, world_pose(start.get_child(0)).origin, start.get_meta("width")])
		for start: Marker3D in root.get_node("Ladders").get_children():
			F.ladders.append([world_pose(start).origin, world_pose(start.get_child(0)).origin])
	for shape: CollisionShape3D in root.find_children("*","CollisionShape3D",true,false):
		if not shape.disabled and shape.shape:
			index_shape(id, shape, layout)
	if id == 1:
		for crown: MeshInstance3D in root.find_children("Crown*", "MeshInstance3D", true, false):
			var pose := world_pose(crown)
			var box := pose * crown.mesh.get_aabb()
			F.canopy_inverse[box] = pose.affine_inverse()
			F.index_box(F.canopy_grid, box)
			if F.canopy_vertices.is_empty():
				F.canopy_vertices = crown.mesh.get_faces()
	root.free()
	scenes[id] = scene

static func points(group: Node3D) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for marker: Marker3D in group.get_children():
		result.append(world_pose(marker).origin)
	return result

static func world_pose(node: Node3D) -> Transform3D:
	var result := node.transform
	var parent := node.get_parent_node_3d()
	while parent:
		result = parent.transform * result
		parent = parent.get_parent_node_3d()
	return result

static func index_shape(id: int, node: CollisionShape3D, layout: Script) -> void:
	var shape := node.shape
	var pose := world_pose(node)
	var kind: String = node.get_parent().get_meta("kind","Wall")
	var box: AABB
	if shape is ConcavePolygonShape3D:
		var step := 2 if id == 1 else 1
		var border := int(layout.LIMIT) + 4
		var width := int(2 * border / step) + 1
		var data := PackedFloat32Array()
		data.resize(width * width)
		for vertex in shape.get_faces():
			var at: Vector3 = pose * vertex
			data[roundi((at.z + border)/step)*width + roundi((at.x + border)/step)] = at.y
		heights[id] = [data, border, width, step]
		return
	if shape is BoxShape3D and pose.basis.is_equal_approx(Basis.IDENTITY):
		box = AABB(pose.origin - shape.size * 0.5, shape.size)
	else:
		var hull := Hull.new(shape, pose, node.get_parent().get_node_or_null("Model"))
		box = hull.bounds
		layout.hulls[box] = hull
		hull.rock = kind == "Rock"
		if kind == "Trunk":
			hull.trunk = true
			F.trees.append([hull])
	if id == 3:
		D.index_box(box)
		return
	F.index_box(grids[id], box)
	if id == 0:
		C.solids.append(box)
		if kind == "Wall":
			C.walls.append(box)
	elif id == 1 and shape is BoxShape3D:
		F.objects.append([box,kind])
	elif id == 2:
		T.structures.append([box,kind])
	if kind == "Deck":
		layout.decks.append(box)

static func ground(id: int, x: float, z: float) -> float:
	if id == 3:
		return 0.0
	var grid: Array = heights[id]
	var samples: PackedFloat32Array = grid[0]
	var width: int = grid[2]
	var u := clampf((x + grid[1])/grid[3], 0, width - 1)
	var v := clampf((z + grid[1])/grid[3], 0, width - 1)
	var ix := mini(floori(u), width - 2)
	var iz := mini(floori(v), width - 2)
	u -= ix
	v -= iz
	var start := iz * width + ix
	var east := samples[start + 1]
	var south := samples[start + width]
	if u + v <= 1.0:
		return samples[start] * (1.0-u-v) + east*u + south*v
	return samples[start + width + 1]*(u+v-1.0) + east*(1.0-v) + south*(1.0-u)
