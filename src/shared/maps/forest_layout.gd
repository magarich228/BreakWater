extends RefCounted

const Hull = preload("res://src/shared/maps/map_hull.gd")
const StairGeometry = preload("res://src/shared/maps/stair_geometry.gd")
const RUNG_SPACING := 0.30
const LIMIT := 104.0
const TERRAIN_STRIDE := 2
const BASES := [Vector3(-39, 3.2, 9), Vector3(3, 5.6, -23), Vector3(36, 4.0, 18),
	Vector3(-87, 4.3, -79), Vector3(87, 4.7, 79)]
const FLAGS := [BASES[0], BASES[1] + Vector3(0, 6, 0), BASES[2], BASES[3], BASES[4]]
const BASE_NAMES := ["Склад", "Общежитие", "Радиовышка", "Блокпост", "Лесопилка"]
const RESPAWN_OFFSETS := [
	[Vector3(-9.0,0,4.0), Vector3(9.0,0,3.8), Vector3(-3.2,0,-6.8)],
	[Vector3(-4.5,0,2.4), Vector3(4.5,0,-2.4), Vector3(2.6,0,4.3)],
	[Vector3(-6.0,0,-3.0), Vector3(5.3,0,-4.0), Vector3(-5.0,0,3.3)],
	[Vector3(5.8,0,3.7), Vector3(-4.8,0,4.8), Vector3(0,0,5.5)],
	[Vector3(-5.0,0,-4.0), Vector3(5.1,0,3.5), Vector3(2.3,0,-5.7)],
]
const SPAWNS := [Vector3(-93, 0, 68), Vector3(93, 0, -68)]
const ROADS := [
	[Vector2(-93, 68), Vector2(-96, 46), Vector2(-87, 29), Vector2(-94, 6), Vector2(-93, -30),
		Vector2(-96, -50), Vector2(-85, -66), Vector2(-87, -79)],
	[Vector2(93, -68), Vector2(96, -47), Vector2(86, -26), Vector2(95, -2), Vector2(91, 24),
		Vector2(96, 49), Vector2(86, 62), Vector2(87, 79)],
	[Vector2(-87, -79), Vector2(-72, -88), Vector2(-49, -91), Vector2(-22, -85), Vector2(1, -92),
		Vector2(27, -85), Vector2(55, -91), Vector2(73, -80), Vector2(93, -68)],
	[Vector2(-93, 68), Vector2(-74, 83), Vector2(-50, 93), Vector2(-26, 85), Vector2(-1, 92),
		Vector2(23, 86), Vector2(47, 92), Vector2(69, 89), Vector2(87, 79)],
	[Vector2(-93, 68), Vector2(-75, 58), Vector2(-64, 40), Vector2(-54, 25), Vector2(-39, 9),
		Vector2(-25, -9), Vector2(-12, -6), Vector2(3, -23), Vector2(22, -25), Vector2(21, 0),
		Vector2(36, 18), Vector2(57, 8), Vector2(61, -16), Vector2(73, -34), Vector2(76, -53), Vector2(93, -68)],
	[Vector2(-87, 29), Vector2(-70, 23), Vector2(-54, 25)],
	[Vector2(-85, -66), Vector2(-64, -56), Vector2(-52, -40), Vector2(-48, -19), Vector2(-39, 9),
		Vector2(-18, 30), Vector2(14, 33), Vector2(36, 18), Vector2(54, 37), Vector2(66, 49), Vector2(86, 62)],
	[Vector2(-49, -91), Vector2(-42, -70), Vector2(-29, -59), Vector2(-13, -51), Vector2(3, -23)],
	[Vector2(55, -91), Vector2(47, -69), Vector2(33, -55), Vector2(17, -48), Vector2(3, -23)],
	[Vector2(-50, 93), Vector2(-47, 70), Vector2(-30, 55), Vector2(-18, 30)],
	[Vector2(47, 92), Vector2(35, 75), Vector2(28, 54), Vector2(14, 33)],
	[Vector2(91, 24), Vector2(72, 22), Vector2(57, 8)],
]
const FLANK_WAYPOINTS := [Vector2(-96, 46), Vector2(-94, 6), Vector2(-93, -30), Vector2(-85, -66),
	Vector2(-72, -88), Vector2(-49, -91), Vector2(-22, -85), Vector2(27, -85), Vector2(55, -91),
	Vector2(96, -47), Vector2(95, -2), Vector2(91, 24), Vector2(86, 62), Vector2(69, 89), Vector2(47, 92),
	Vector2(23, 86), Vector2(-26, 85), Vector2(-50, 93), Vector2(-74, 83), Vector2(-64, 40),
	Vector2(-52, -40), Vector2(-29, -59), Vector2(33, -55), Vector2(54, 37), Vector2(-30, 55), Vector2(28, 54)]
const RIDGES := [Vector4(-81, 56, 19, 7.4), Vector4(-54, 28, 17, 7.2), Vector4(-16, -6, 14, 6.4),
	Vector4(1, 13, 19, 6.7), Vector4(18, -1, 13, 6.1), Vector4(54, -13, 21, 7.5),
	Vector4(82, -56, 18, 7.6), Vector4(38, -37, 17, 7.4), Vector4(-77, -51, 22, 7.8),
	Vector4(-58, -80, 19, 7.2), Vector4(-80, -11, 23, 7.4), Vector4(76, 49, 21, 7.8),
	Vector4(56, 82, 16, 7.2), Vector4(80, 13, 21, 7.4), Vector4(16, 72, 22, 7.4), Vector4(-18, -73, 22, 7.4)]
const REMOTE_TOWERS := [Vector2(-38, -34), Vector2(8, 41), Vector2(46, -14), Vector2(-64, -68), Vector2(63, 70)]
const ATV_SPAWNS := [Vector2(-94, 56.0), Vector2(-88.5, 59), Vector2(94, -56.0), Vector2(88.5, -59),
	Vector2(-28, -2), Vector2(34, 24), Vector2(-77, -86), Vector2(78, 86)]

static var solids: Array[AABB] = []
static var objects: Array = []
static var mounts: Array[Vector3] = []
static var stairs: Array = []
static var decks: Array[AABB] = []
static var ladders: Array = []
static var stair_rails: Array[Hull] = []
static var stair_rail_mesh: BoxMesh
static var trees: Array = []
static var rocks: Array = []
static var grid: Dictionary = {}
static var hulls: Dictionary[AABB, Hull] = {}
static var rock_mesh: SphereMesh
static var trunk_mesh: CylinderMesh
static var canopy_mesh: ArrayMesh
static var canopies: Array = []
static var canopy_vertices := PackedVector3Array()
static var canopy_grid: Dictionary = {}
static var canopy_inverse: Dictionary[AABB, Transform3D] = {}
static var terrain_samples: Dictionary[Vector2i, float] = {}
static var road_cells: Dictionary[Vector2i, Array] = {}

static func ground(x: float, z: float) -> float:
	var step := float(TERRAIN_STRIDE)
	var cell_corner := Vector2i(floori(x / step), floori(z / step)) * TERRAIN_STRIDE
	var u := (x - cell_corner.x) / step
	var v := (z - cell_corner.y) / step
	var east := terrain_sample(cell_corner + Vector2i(TERRAIN_STRIDE, 0))
	var south := terrain_sample(cell_corner + Vector2i(0, TERRAIN_STRIDE))
	if u + v <= 1.0:
		return terrain_sample(cell_corner) * (1.0 - u - v) + east * u + south * v
	return terrain_sample(cell_corner + Vector2i.ONE * TERRAIN_STRIDE) * (u + v - 1.0) + east * (1.0 - v) + south * (1.0 - u)

static func terrain_sample(at: Vector2i) -> float:
	if not terrain_samples.has(at):
		terrain_samples[at] = terrain_height(at.x, at.y)
	return terrain_samples[at]

static func terrain_height(x: float, z: float) -> float:
	var h := 4.1 + sin(x * 0.079 + z * 0.041) * 2.9 + cos(z * 0.112) * 2.0
	h += sin((x - z) * 0.148) * 0.95 + cos(x * 0.24 + z * 0.13) * 0.41
	var point := Vector2(x, z)
	for ridge: Vector4 in RIDGES:
		var distance := point.distance_to(Vector2(ridge.x, ridge.y))
		h += ridge.w * (1.0 - smoothstep(0.0, ridge.z, distance))
	for flag: Vector3 in BASES:
		var weight := 1.0 - smoothstep(13.0, 20.0, point.distance_to(Vector2(flag.x, flag.z)))
		h = lerpf(h, flag.y, weight)
	for base: Vector3 in SPAWNS:
		h = lerpf(h, 3.4, 1.0 - smoothstep(7.5, 14.0, point.distance_to(Vector2(base.x, base.z))))
	var border := maxf(absf(x), absf(z))
	return h + smoothstep(LIMIT - 7.0, LIMIT + 2.0, border) * 3.6

static func road_distance(point: Vector2) -> float:
	# All road users sample the track or its immediate shoulder.
	var result := INF
	var at := Vector2i((point / 12.0).floor())
	for road: Array in road_cells.get(at, []):
		var nearest := Geometry2D.get_closest_point_to_segment(point, road[0], road[1])
		result = minf(result, point.distance_squared_to(nearest))
	return sqrt(result)

static func index_roads() -> void:
	for road: Array in ROADS:
		for index in range(1, road.size()):
			var start: Vector2 = road[index - 1]
			var finish: Vector2 = road[index]
			var first := Vector2i(((start.min(finish) - Vector2.ONE * 5.0) / 12.0).floor())
			var last := Vector2i(((start.max(finish) + Vector2.ONE * 5.0) / 12.0).floor())
			for x in range(first.x, last.x + 1):
				for z in range(first.y, last.y + 1):
					var cell_id := Vector2i(x, z)
					if not road_cells.has(cell_id):
						road_cells[cell_id] = []
					road_cells[cell_id].append([start, finish])

static func build() -> void:
	if not solids.is_empty():
		return
	index_roads()
	rock_mesh = SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 1.0
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4
	trunk_mesh = CylinderMesh.new()
	trunk_mesh.radial_segments = 7
	trunk_mesh.top_radius = 0.64
	trunk_mesh.bottom_radius = 1.0
	trunk_mesh.height = 1.0
	stair_rail_mesh = BoxMesh.new()
	stair_rail_mesh.size = Vector3.ONE
	canopy_mesh = make_canopy_mesh()
	canopy_vertices = canopy_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	depot(BASES[0])
	residence(BASES[1])
	relay_station(BASES[2])
	checkpoint(BASES[3])
	sawmill(BASES[4])
	for at: Vector2 in REMOTE_TOWERS:
		tower(Vector3(at.x, ground(at.x, at.y), at.y))
	for edge: int in [-1, 1]:
		add_box(Vector3(edge * (LIMIT + 0.7), 5.0, 0), Vector3(0.7, 28.0, LIMIT * 2.0 + 3.0), "border")
		add_box(Vector3(0, 5.0, edge * (LIMIT + 0.7)), Vector3(LIMIT * 2.0 + 1.0, 28.0, 0.7), "border")
	for team: int in range(SPAWNS.size()):
		var camp: Vector3 = SPAWNS[team]
		camp.y = ground(camp.x, camp.z)
		add_box(camp + Vector3(2.4 if team == 0 else -2.4, 1.32, 1.0), Vector3(0.55, 2.64, 5.4), "sand")
		add_box(camp + Vector3(1.0 if team == 0 else -1.0, 1.28, 4.15), Vector3(4.0, 2.56, 0.6), "sand")
		var facing := 1.0 if team == 0 else -1.0
		add_box(camp + Vector3(facing * 6.5, 1.48, 0), Vector3(0.48, 3.2, 13.0), "timber")
		add_box(camp + Vector3(facing * 3.2, 1.37, -facing * 8.0), Vector3(7.5, 2.9, 0.51), "timber")
	var rng := RandomNumberGenerator.new()
	rng.seed = 270516
	for index in range(1850):
		var at := Vector2(rng.randf_range(-101.0, 101.0), rng.randf_range(-101.0, 101.0))
		if !wilderness(at) or road_distance(at) < 3.0:
			continue
		var p := Vector3(at.x, ground(at.x, at.y), at.y)
		if index % 8 == 0:
			var size := Vector3(rng.randf_range(2.7, 7.1), rng.randf_range(2.0, 5.1), rng.randf_range(2.4, 6.1))
			var center := p + Vector3.UP * size.y * 0.36
			var tone := rng.randf()
			var pose := Transform3D(Basis(Vector3.UP, tone * TAU).scaled(size), center)
			rocks.append([add_hull(rock_mesh, pose), tone])
		else:
			var height := rng.randf_range(5.5, 11.5)
			var radius := rng.randf_range(0.19, 0.37)
			var basis := Basis.from_scale(Vector3(radius, height * 0.81, radius))
			var trunk := add_hull(trunk_mesh, Transform3D(basis, p + Vector3.UP * height * 0.40))
			var tone := rng.randf()
			trees.append([trunk, tone])
			for layer in range(3):
				var span := height * (0.25 - layer * 0.055)
				var foliage := Basis(Vector3.UP, tone * TAU + layer).scaled(Vector3(span, height * 0.45, span))
				var pose := Transform3D(foliage, p + Vector3.UP * height * (0.53 + layer * 0.15))
				var bounds: AABB = pose * canopy_mesh.get_aabb()
				canopies.append([pose, tone, layer])
				canopy_inverse[bounds] = pose.affine_inverse()
				index_box(canopy_grid, bounds)
	for box: AABB in solids:
		index_box(grid, box)

static func index_box(cells: Dictionary, box: AABB) -> void:
	var first := cell(box.position)
	var last := cell(box.end)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var id := Vector2i(x, z)
			if not cells.has(id):
				cells[id] = []
			cells[id].append(box)

static func wilderness(at: Vector2) -> bool:
	for flag: Vector3 in BASES + SPAWNS:
		if at.distance_squared_to(Vector2(flag.x, flag.z)) < 225.0:
			return false
	for tower_at: Vector2 in REMOTE_TOWERS:
		if tower_at.distance_squared_to(at) < 46.0:
			return false
	return sin(at.x * 0.16 + at.y * 0.05) + cos(at.y * 0.18) > -1.05

static func cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / 6.0), floori(point.z / 6.0))

static func nearby(from: Vector3, to: Vector3, margin: float) -> Array:
	return boxes_between(grid, from, to, margin)

static func boxes_between(cells: Dictionary, from: Vector3, to: Vector3, margin: float) -> Array:
	var first := cell(from.min(to) - Vector3.ONE * margin)
	var last := cell(from.max(to) + Vector3.ONE * margin)
	if first == last:
		return cells.get(first, [])
	var result: Array = []
	var found: Dictionary = {}
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			for box: AABB in cells.get(Vector2i(x, z), []):
				if not found.has(box):
					found[box] = true
					result.append(box)
	return result

static func foliage_blocks(from: Vector3, to: Vector3) -> bool:
	for box: AABB in boxes_between(canopy_grid, from, to, 0.0):
		if not box.has_point(from) and box.intersects_segment(from, to) == null:
			continue
		var inverse := canopy_inverse[box]
		var start := inverse * from
		var finish := inverse * to
		for face in range(0, canopy_vertices.size(), 3):
			if Geometry3D.segment_intersects_triangle(start, finish,
					canopy_vertices[face], canopy_vertices[face + 1], canopy_vertices[face + 2]) != null:
				return true
	return false

static func make_canopy_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var widths := [0.73, 1.0, 0.56, 0.65, 0.29, 0.04]
	var height := [-0.46, -0.31, -0.16, -0.03, 0.21, 0.52]
	var rings: Array = []
	for row in range(widths.size()):
		var ring: Array[Vector3] = []
		for index in range(11):
			var phase := TAU * index / 11.0
			var width: float = widths[row] * (0.82 + sin(index * 2.43 + row * 0.8) * 0.18)
			ring.append(Vector3(cos(phase) * width, height[row] + cos(index * 2.27) * 0.075, sin(phase) * width))
		rings.append(ring)
	for row in range(rings.size() - 1):
		for index in range(11):
			var after := (index + 1) % 11
			for point: Vector3 in [rings[row][index], rings[row + 1][index], rings[row][after],
					rings[row][after], rings[row + 1][index], rings[row + 1][after]]:
				surface.add_vertex(point)
	surface.generate_normals()
	return surface.commit()

static func add_box(center: Vector3, dimensions: Vector3, style: String) -> void:
	var box := AABB(center - dimensions * 0.5, dimensions)
	if style != "border":
		solids.append(box)
	if not style.is_empty():
		objects.append([box, style])

static func add_hull(mesh: Mesh, pose: Transform3D) -> Hull:
	var shape := Hull.new(mesh, pose)
	solids.append(shape.bounds)
	hulls[shape.bounds] = shape
	return shape

static func depot(at: Vector3) -> void:
	# Cargo doors on both ends and a third entrance behind the loading bays.
	add_box(at + Vector3(0, 4.22, 0), Vector3(17, 0.36, 10.2), "roof")
	for side: int in [-1, 1]:
		for end: int in [-1, 1]:
			add_box(at + Vector3(side * 8, 2, end * 3.58), Vector3(0.42, 4, 2.55), "steel")
			add_box(at + Vector3(end * 5.7, 2, side * 4.85), Vector3(4.9, 4, 0.4), "steel")
		add_box(at + Vector3(side * 4.65, 0.86, side * 2.1), Vector3(2.5, 1.72, 2.2), "crate")
		add_box(at + Vector3(side * 10.3, 0.60, -side * 3.8), Vector3(0.72, 1.2, 4.2), "sand")
	add_box(at + Vector3(1.8, 1.12, -3.67), Vector3(1.5, 2.24, 1.30), "crate")

static func residence(at: Vector3) -> void:
	for level in range(3):
		var floor_at := at + Vector3.UP * (3.0 * level)
		add_deck(floor_at + Vector3(0, 2.89, 0), Vector3(14.5, 0.22, 13.35), "roof" if level == 2 else "floor")
		for side: int in [-1, 1]:
			var front := floor_at + Vector3(0, 0, side * 6.5)
			for wing: int in [-1, 1]:
				window_band(front + Vector3(wing * 4.26, 0, 0), 5.55, false, "brick")
			add_box(front + Vector3(0, 2.62 if level == 0 else 1.38, 0), Vector3(2.94, 0.54 if level == 0 else 2.76, 0.37), "brick")
			var side_wall := floor_at + Vector3(side * 7.1, 0, 0)
			var entry := side * (3.0 if level == 1 else (-5.0 if level == 2 else 1.0))
			side_opening(side_wall, entry)
		add_box(floor_at + Vector3(-3.55, 1.28, 1.65), Vector3(0.28, 2.56, 4.0), "brick")
		add_box(floor_at + Vector3(3.4, 1.28, -2.05), Vector3(0.28, 2.56, 3.6), "brick")
		add_box(floor_at + Vector3(4.5, 0.48, 2.0), Vector3(1.9, 0.96, 0.74), "crate")
	for side: int in [-1, 1]:
		var lower := at + Vector3(side * 8.95, 0, side * 10.1)
		lower.y = ground(lower.x, lower.z)
		var middle := at + Vector3(side * 8.95, 3, 3.0 * side)
		var upper := at + Vector3(side * 8.95, 6, -5.0 * side)
		for landing: Vector3 in [middle, upper]:
			add_deck(landing - Vector3(side * 0.85, 0.11, 0), Vector3(3.9, 0.22, 2.28), "floor")
		flight(lower, middle + Vector3.BACK * (1.13 * side), 1.85)
		flight(middle - Vector3.BACK * (1.10 * side), upper + Vector3.BACK * (1.12 * side), 1.85)

static func window_band(at: Vector3, width: float, across_z: bool, style: String) -> void:
	var axis := Vector3.BACK if across_z else Vector3.RIGHT
	var sides := Vector3(0.36, 0, width) if across_z else Vector3(width, 0, 0.36)
	add_box(at + Vector3.UP * 0.50, sides + Vector3.UP, style)
	add_box(at + Vector3.UP * 2.48, sides + Vector3.UP * 0.84, style)
	for direction: int in [-1, 1]:
		var jamb := Vector3(0.36, 1.08, 0.55) if across_z else Vector3(0.55, 1.08, 0.36)
		add_box(at + axis * (width * 0.5 - 0.27) * direction + Vector3.UP * 1.53, jamb, style)

static func side_opening(at: Vector3, entry: float) -> void:
	for segment: Vector2 in [Vector2(-6.5, entry - 1.05), Vector2(entry + 1.05, 6.5)]:
		var length := segment.y - segment.x
		add_box(at + Vector3(0, 1.44, (segment.x + segment.y) * 0.5), Vector3(0.37, 2.88, length), "brick")
	add_box(at + Vector3(0, 2.60, entry), Vector3(0.37, 0.56, 2.10), "brick")

static func relay_station(at: Vector3) -> void:
	tower(at + Vector3(1.5, 0, 6.6))
	for side: int in [-1, 1]:
		add_box(at + Vector3(side * 4.3, 0.56, 1.6), Vector3(0.76, 1.12, 4.3), "sand")
		add_box(at + Vector3(side * 4.9, 1.15, -5.0), Vector3(2.1, 2.3, 2.6), "steel")
		add_box(at + Vector3(side * 2.8, 0.52, 4.1), Vector3(2.1, 1.04, 0.65), "sand")
	add_box(at + Vector3(-0.2, 1.0, -5), Vector3(3.2, 2, 0.37), "wall")

static func checkpoint(at: Vector3) -> void:
	# Bunker with two exits. The fixed gun can look through its long aperture.
	add_box(at + Vector3(0, 3.02, -0.75), Vector3(12.8, 0.78, 6.35), "wall")
	window_band(at + Vector3(0, 0, -3.65), 12.2, false, "wall")
	for side: int in [-1, 1]:
		add_box(at + Vector3(side * 6.15, 1.36, -1.8), Vector3(0.5, 2.72, 3.7), "wall")
		add_box(at + Vector3(side * 3.25, 1.34, 2.2), Vector3(4.8, 2.68, 0.48), "wall")
		add_box(at + Vector3(side * 4.1, 0.72, 6.4), Vector3(3.3, 1.44, 0.7), "sand")
		add_box(at + Vector3(side * 7.7, 0.73, 1.8), Vector3(0.70, 1.46, 3.3), "sand")
	mounts.append(at + Vector3(2.75, 0, -2.25))

static func sawmill(at: Vector3) -> void:
	add_box(at + Vector3(3.40, 3.42, -0.35), Vector3(6.6, 0.30, 10.8), "roof")
	add_box(at + Vector3(6.35, 1.60, -0.35), Vector3(0.38, 3.2, 10.4), "timber")
	for end: int in [-1, 1]:
		add_box(at + Vector3(0.35, 1.59, end * 5.35), Vector3(0.31, 3.18, 0.32), "timber")
		add_box(at + Vector3(-5.3, 0.78, end * 3.5), Vector3(4.3, 1.56, 1.14), "timber")
		add_box(at + Vector3(3.9, 0.46, end * 4.25), Vector3(2.45, 0.92, 1.30), "crate")
	add_box(at + Vector3(-6.7, 1.29, -7.0), Vector3(5.5, 2.58, 0.33), "steel")
	add_box(at + Vector3(-8.9, 1.29, -4.95), Vector3(0.33, 2.58, 4.43), "steel")
	add_box(at + Vector3(-6.6, 2.71, -5.1), Vector3(5.9, 0.28, 4.6), "roof")

static func add_deck(center: Vector3, size: Vector3, style: String) -> void:
	add_box(center, size, style)
	if style != "roof":
		decks.append(AABB(center - size * 0.5, size))

static func tower(at: Vector3) -> void:
	for side in [-1, 1]:
		for fore in [-1, 1]:
			add_box(at + Vector3(side * 1.43, 2.25, fore * 1.35), Vector3(0.34, 5.1, 0.34), "timber")
	add_box(at + Vector3(0, 4.87, 0), Vector3(3.32, 0.26, 3.32), "timber")
	for side in [-1, 1]:
		add_box(at + Vector3(side * 1.51, 5.38, 0), Vector3(0.20, 0.76, 3.2), "timber")
	add_box(at + Vector3(0, 5.37, -1.48), Vector3(3.05, 0.75, 0.2), "sand")
	add_box(at + Vector3(0, 7.15, 0), Vector3(3.6, 0.19, 3.58), "roof")
	var top := at + Vector3(0, 5.0, 1.72)
	var foot := Vector3(top.x, ground(top.x, top.z + 0.44), top.z)
	ladders.append([foot, top])
	for side in [-1, 1]:
		var rail := foot.lerp(top + Vector3.UP * 0.64, 0.5) + Vector3(float(side) * 0.34, 0, 0)
		add_box(rail, Vector3(0.074, top.y - foot.y + 0.64, 0.093), "ladder")
	var rungs := floori((top.y - foot.y) / RUNG_SPACING)
	for index in range(1, rungs + 1):
		var y := foot.y + index * RUNG_SPACING
		add_box(Vector3(top.x, y, top.z), Vector3(0.64, 0.048, 0.071), "rung")

static func flight(start: Vector3, end: Vector3, width: float) -> void:
	stairs.append([start, end, width])
	for box: AABB in StairGeometry.boxes(start, end, width, 0.22):
		add_box(box.get_center(), box.size, "timber")
	for side in [-1, 1]:
		var offset := Vector3(float(side) * width * 0.49, 0, 0)
		for section: Array in StairGeometry.sections(start, end):
			var first: Vector3 = section[0] + offset
			var last: Vector3 = section[1] + offset
			stair_rail(first + Vector3.UP * 0.90, last + Vector3.UP * 0.90, 0.085)
			var posts := maxi(1, ceili(first.distance_to(last) / 1.45))
			for index in range(posts):
				var base := first.lerp(last, float(index) / posts)
				stair_rail(base, base + Vector3.UP * 0.90, 0.065)

static func stair_rail(start: Vector3, end: Vector3, width: float) -> void:
	var axis := end - start
	var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(width, axis.length(), width))
	stair_rails.append(add_hull(stair_rail_mesh, Transform3D(basis, start.lerp(end, 0.5))))
