extends RefCounted

const Hull = preload("res://src/shared/maps/map_hull.gd")
const StairGeometry = preload("res://src/shared/maps/stair_geometry.gd")
const LIMIT := 32.0
const TERRAIN_STRIDE := 1
const SPAWN_LANES := [0.0, -0.75, 0.75, -4.4, 4.4, -5.1, 5.1, -5.8, 5.8]
const FOOTPRINT := Vector3(1.63, 1.0, 1.74)
const FLAGS := [Vector3(2.6, 0, -1.6), Vector3(2.9, 3, -1.2), Vector3(-5.3, 6, 2.6)]
const FLAG_SPAWNS := [
	[Vector3(5.0, 0, 3.9), Vector3(5.2, 0, -4.7), Vector3(-1.6, 0, -4.8)],
	[Vector3(-1.0, 3, 4.7), Vector3(4.8, 3, -6.4), Vector3(7.5, 3, -5.2)],
	[Vector3(-5.0, 6, 6.7), Vector3(-7.3, 6, -6.1), Vector3(0.7, 6, 2.3)],
]
const STAIR_PLAN := [
	# Foot of the stairs, top landing, width.
	[Vector3(-9.45, 0, 5.2), Vector3(-9.45, 3, -2.6), 2.8],
	[Vector3(9.4, 0, -6.1), Vector3(9.4, 3, 1.7), 2.8],
	[Vector3(-12.4, 3, -3.2), Vector3(-12.4, 6, 4.6), 2.6],
	[Vector3(1.35, 3, -4.5), Vector3(1.35, 6, 0.5), 1.46],
]
const DECK_PLAN := [
	AABB(Vector3(-7.8, 2.74, -6.4), Vector3(15.6, 0.26, 12.8)),
	AABB(Vector3(-11.0, 2.74, -4.25), Vector3(3.3, 0.26, 1.92)),
	AABB(Vector3(-13.7, 2.74, -4.25), Vector3(2.85, 0.26, 1.32)),
	AABB(Vector3(7.7, 2.74, 1.45), Vector3(3.18, 0.26, 2.05)),
	AABB(Vector3(-7.8, 5.74, -6.4), Vector3(8.15, 0.26, 12.8)),
	AABB(Vector3(2.34, 5.74, -6.4), Vector3(1.76, 0.26, 12.8)),
	AABB(Vector3(0.35, 5.74, -6.4), Vector3(1.99, 0.26, 1.68)),
	AABB(Vector3(0.35, 5.74, 0.35), Vector3(1.99, 0.26, 6.05)),
	AABB(Vector3(4.10, 5.74, -6.4), Vector3(3.7, 0.26, 4.0)),
	AABB(Vector3(-13.7, 5.74, 4.35), Vector3(6.0, 0.26, 2.05)),
]
const WALL_PLAN := [
	AABB(Vector3(-7.8, 0, -6.4), Vector3(0.52, 6.55, 0.58)),
	AABB(Vector3(7.28, 0, -6.4), Vector3(0.52, 6.0, 0.58)),
	AABB(Vector3(-7.8, 0, 5.82), Vector3(0.52, 6.55, 0.58)),
	AABB(Vector3(7.28, 0, 5.82), Vector3(0.52, 6.0, 0.58)),
	AABB(Vector3(-0.3, 0, -6.4), Vector3(0.6, 6.35, 0.52)),
	AABB(Vector3(-0.3, 0, 5.88), Vector3(0.6, 6.35, 0.52)),
	AABB(Vector3(-0.3, 0, -0.26), Vector3(0.6, 6.35, 0.52)),
	AABB(Vector3(-7.8, -0.12, -6.4), Vector3(0.45, 2.85, 6.6)),
	AABB(Vector3(7.35, -0.12, -0.3), Vector3(0.45, 2.85, 6.7)),
	AABB(Vector3(-7.65, 0, -6.38), Vector3(3.75, 2.75, 0.40)),
	AABB(Vector3(3.70, 0, 5.99), Vector3(3.85, 2.75, 0.40)),
	AABB(Vector3(-4.05, 0, -4.1), Vector3(0.46, 2.73, 4.8)),
	AABB(Vector3(3.72, 0, -0.8), Vector3(0.46, 2.73, 4.7)),
	AABB(Vector3(-7.8, 3, 4.83), Vector3(4.2, 1.0, 0.42)),
	AABB(Vector3(1.46, 3, -5.96), Vector3(3.85, 1.1, 0.42)),
	AABB(Vector3(-3.17, 3, -3.68), Vector3(0.44, 2.73, 4.26)),
	AABB(Vector3(4.8, 3, 1.18), Vector3(0.45, 2.73, 2.9)),
	AABB(Vector3(-7.8, 6, -6.4), Vector3(8.7, 0.75, 0.46)),
	AABB(Vector3(3.6, 6, -6.4), Vector3(4.2, 0.75, 0.46)),
	AABB(Vector3(-4.68, 6, 5.96), Vector3(4.22, 0.8, 0.44)),
	AABB(Vector3(-18.1, -0.12, -8.8), Vector3(4.45, 2.8, 1.35)),
	AABB(Vector3(13.45, -0.12, 8.1), Vector3(4.2, 2.8, 1.36)),
	AABB(Vector3(-4.2, -0.12, 10.37), Vector3(4.7, 2.28, 1.25)),
	AABB(Vector3(-0.65, -0.12, -11.42), Vector3(4.85, 2.28, 1.2)),
	AABB(Vector3(-17.7, -0.10, 4.5), Vector3(2.8, 1.35, 1.65)),
	AABB(Vector3(14.55, -0.10, -5.8), Vector3(2.85, 1.35, 1.65)),
	AABB(Vector3(-11.85, 0, 10.1), Vector3(0.35, 1.95, 4.0)),
	AABB(Vector3(8.65, 0, 10.15), Vector3(3.65, 1.72, 0.42)),
	AABB(Vector3(-11.06, 0, -13.2), Vector3(3.7, 1.95, 0.38)),
	AABB(Vector3(10.85, 0, -13.2), Vector3(0.38, 1.80, 3.65)),
	AABB(Vector3(-4.82, 6, -6.05), Vector3(0.24, 1.48, 0.25)),
	AABB(Vector3(-4.82, 6, 5.78), Vector3(0.24, 1.48, 0.25)),
	AABB(Vector3(4.58, 6, -6.05), Vector3(0.24, 1.48, 0.25)),
]
const CLIMBABLE_PLAN := [
	AABB(Vector3(-5.78, -0.06, 3.55), Vector3(1.8, 0.74, 1.3)),
	AABB(Vector3(4.65, -0.06, -4.85), Vector3(2.0, 1.07, 1.2)),
	AABB(Vector3(0.60, -0.03, 1.86), Vector3(2.15, 0.75, 1.27)),
	AABB(Vector3(-11.24, -0.06, 8.13), Vector3(1.7, 1.07, 1.42)),
	AABB(Vector3(11.51, -0.06, -7.76), Vector3(1.75, 0.83, 1.35)),
	AABB(Vector3(5.77, -0.04, 8.31), Vector3(1.64, 0.92, 1.7)),
	AABB(Vector3(0.60, 3.0, 2.55), Vector3(1.5, 0.72, 1.22)),
	AABB(Vector3(-1.22, 6.0, -2.82), Vector3(1.26, 0.8, 1.39)),
	AABB(Vector3(-6.60, -0.06, 13.00), Vector3(2.06, 0.76, 1.22)),
	AABB(Vector3(10.80, -0.06, 6.6), Vector3(1.82, 1.10, 1.35)),
	AABB(Vector3(6.40, -0.06, -11.8), Vector3(1.58, 0.84, 1.44)),
	AABB(Vector3(-9.35, -0.06, -8.55), Vector3(1.62, 0.90, 1.24)),
	AABB(Vector3(0.9, -0.04, 8.25), Vector3(1.52, 1.43, 1.36)),
]

const PARTITIONS := [
	AABB(Vector3(-10.8, 0, 9.40), Vector3(8.8, 2.74, 0.44)),
	AABB(Vector3(2.35, 0, -9.90), Vector3(8.6, 2.74, 0.44)),
	AABB(Vector3(-10.93, 0, 2.2), Vector3(0.44, 2.74, 4.9)),
	AABB(Vector3(10.49, 0, -7.4), Vector3(0.44, 2.74, 4.2)),
	AABB(Vector3(-3.9, 0, -3.2), Vector3(3.2, 2.74, 0.34)),
	AABB(Vector3(0.7, 0, 1.35), Vector3(3.55, 2.74, 0.32)),
	AABB(Vector3(3.9, 0, -3.35), Vector3(3.5, 2.74, 0.32)),
	AABB(Vector3(-10.8, 3, -9.9), Vector3(9.7, 2.74, 0.42)),
	AABB(Vector3(2.3, 3, 9.4), Vector3(8.6, 2.74, 0.46)),
	AABB(Vector3(-10.8, 3, -1.7), Vector3(0.45, 2.74, 7.8)),
	AABB(Vector3(10.48, 3, -8.0), Vector3(0.45, 2.74, 7.0)),
	AABB(Vector3(-1.8, 3, 2.75), Vector3(6.7, 2.74, 0.36)),
	AABB(Vector3(-0.2, 3, -4.4), Vector3(0.78, 2.74, 0.38)),
	AABB(Vector3(3.84, 3, -4.4), Vector3(1.16, 2.74, 0.38)),
	AABB(Vector3(6.1, 3, -7.1), Vector3(0.34, 2.74, 4.2)),
	AABB(Vector3(-23.6, 0, 10.1), Vector3(5.5, 2.65, 0.45)),
	AABB(Vector3(-23.6, 0, 10.1), Vector3(0.45, 2.65, 4.8)),
	AABB(Vector3(-23.6, 0, 15.1), Vector3(8.0, 2.65, 0.46)),
	AABB(Vector3(-15.9, 0, 15.1), Vector3(0.46, 2.65, 4.2)),
	AABB(Vector3(-23.6, 2.65, 10.1), Vector3(5.5, 0.24, 4.8)),
	AABB(Vector3(-23.6, 2.65, 15.1), Vector3(8.15, 0.24, 4.2)),
	AABB(Vector3(16, 0, 15), Vector3(8.3, 2.65, 0.48)),
	AABB(Vector3(-27, 0, -18), Vector3(9.2, 2.65, 0.50)),
	AABB(Vector3(19, 0, -14), Vector3(0.48, 2.65, 7.6)),
	AABB(Vector3(-9.8, 6, 4.7), Vector3(7.7, 2.12, 0.45)),
	AABB(Vector3(-11.5, 6, -6.9), Vector3(8.25, 2.12, 0.44)),
	AABB(Vector3(-7.6, 6, -4.2), Vector3(0.47, 2.12, 3.65)),
	AABB(Vector3(-1.7, 6, 0.1), Vector3(0.44, 2.12, 4.7)),
	AABB(Vector3(4.0, 6, -5.7), Vector3(0.44, 2.12, 5.2)),
	AABB(Vector3(-10.2, 8.12, 4.55), Vector3(7.9, 0.22, 3.18)),
]
const PERIMETER := [
	AABB(Vector3(-33.15, -1, -33.15), Vector3(0.80, 8.5, 66.3)),
	AABB(Vector3(32.35, -1, -33.15), Vector3(0.80, 8.5, 66.3)),
	AABB(Vector3(-32.35, -1, -33.15), Vector3(64.7, 8.5, 0.80)),
	AABB(Vector3(-32.35, -1, 32.35), Vector3(64.7, 8.5, 0.80)),
]

static var stairs: Array = make_stairs()
static var decks: Array[AABB] = scaled_boxes(DECK_PLAN)
static var walls: Array[AABB] = make_walls()
static var climbable: Array[AABB] = scaled_boxes(CLIMBABLE_PLAN)
static var steps: Array[AABB] = make_steps()
static var steel_mesh: BoxMesh = unit_box()
static var hulls: Dictionary[AABB, Hull] = {}
static var steel: Array = make_steel()
static var solids: Array[AABB] = make_solids()

static func make_stairs() -> Array:
	var result := []
	for flight: Array in STAIR_PLAN:
		result.append([flight[0] * FOOTPRINT, flight[1] * FOOTPRINT, float(flight[2]) * FOOTPRINT.x])
	return result

static func scaled_boxes(source: Array) -> Array[AABB]:
	var result: Array[AABB] = []
	for box: AABB in source:
		result.append(AABB(box.position * FOOTPRINT, box.size * FOOTPRINT))
	return result

static func make_walls() -> Array[AABB]:
	var result := scaled_boxes(WALL_PLAN)
	result.append_array(PARTITIONS)
	for side in [-1, 1]:
		var z := 25.0 if side > 0 else -25.5
		for span: Vector2 in [Vector2(-8.2, -6.8), Vector2(-3.35, -1.95), Vector2(1.95, 3.35), Vector2(6.8, 8.2)]:
			result.append(AABB(Vector3(span.x, -0.1, z), Vector3(span.y - span.x, 2.9, 0.50)))
		for x in [-5.0, 0.0, 5.0]:
			# The offset barriers screen the exits, with space to go around either side.
			result.append(AABB(Vector3(x - 1.65, -0.1, z - side * 4.8), Vector3(3.3, 2.25, 0.44)))
		result.append(AABB(Vector3(-8.2, 2.8, z), Vector3(16.4, 0.26, 6.0 if side > 0 else 0.5)))
		if side < 0:
			result.append(AABB(Vector3(-8.2, 2.8, -31), Vector3(16.4, 0.26, 5.55)))
		var offset := 0.72 if side > 0 else -4.6
		for x in [-8.2, 7.75]:
			result.append(AABB(Vector3(x, -0.1, z + offset), Vector3(0.45, 2.9, 4.1)))
	return result

static func make_steps() -> Array[AABB]:
	var result: Array[AABB] = []
	for flight: Array in stairs:
		result.append_array(StairGeometry.boxes(flight[0], flight[1], flight[2], 0.22))
	return result

static func make_solids() -> Array[AABB]:
	var result: Array[AABB] = []
	result.append_array(decks)
	result.append_array(walls)
	result.append_array(climbable)
	result.append_array(steps)
	result.append_array(PERIMETER)
	result.append_array(hulls.keys())
	return result

static func unit_box() -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	return mesh

static func steel_part(start: Vector3, end: Vector3, thickness: float, style: String) -> Array:
	var axis := end - start
	var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(thickness, axis.length(), thickness))
	var part := Hull.new(steel_mesh, Transform3D(basis, start.lerp(end, 0.5)))
	hulls[part.bounds] = part
	return [part, style]

static func make_steel() -> Array:
	var result: Array = []
	for flight: Array in stairs:
		var start: Vector3 = flight[0]
		var end: Vector3 = flight[1]
		var outward := -1.0 if start.x < 0 else 1.0
		var offset := Vector3(outward * float(flight[2]) * 0.5, 0, 0)
		for section: Array in StairGeometry.sections(start, end):
			var first: Vector3 = section[0] + offset
			var last: Vector3 = section[1] + offset
			result.append(steel_part(first + Vector3.UP * 0.90, last + Vector3.UP * 0.90, 0.068, "paint"))
			result.append(steel_part(first + Vector3.UP * 0.51, last + Vector3.UP * 0.51, 0.04, "steel"))
			var posts := maxi(1, ceili(first.distance_to(last) / 2.2))
			for index in range(posts):
				var base := first.lerp(last, float(index) / posts)
				result.append(steel_part(base, base + Vector3.UP * 0.90, 0.06, "post"))
	for x in [-4.7, 4.7]:
		var end := Vector3(x, 7.48, -5.95)
		var start := Vector3(x, 7.48, 5.9 if x < 0.0 else -2.42)
		result.append(steel_part(start * FOOTPRINT, end * FOOTPRINT, 0.16, "roof"))
	result.append(steel_part(Vector3(-4.7, 7.48, -5.95) * FOOTPRINT,
		Vector3(4.7, 7.48, -5.95) * FOOTPRINT, 0.16, "roof"))
	return result

static func ground(x: float, z: float) -> float:
	var x0 := floorf(x)
	var z0 := floorf(z)
	var u := x - x0
	var v := z - z0
	var east := terrain_height(x0 + 1.0, z0)
	var south := terrain_height(x0, z0 + 1.0)
	if u + v <= 1.0:
		return terrain_height(x0, z0) * (1.0 - u - v) + east * u + south * v
	return terrain_height(x0 + 1.0, z0 + 1.0) * (u + v - 1.0) + east * (1.0 - v) + south * (1.0 - u)

static func terrain_height(x: float, z: float) -> float:
	var embankment := 1.06 * (1.0 - smoothstep(-26.0, -18.0, x))
	var width := 1.0 - smoothstep(4.0, 11.0, absf(z + 13.0))
	return embankment * width
