extends RefCounted

const Grid = preload("res://src/shared/maps/forest_layout.gd")
const LIMIT := 64.0
const BORDER := 68
const STRIDE := BORDER * 2 + 1
const DEPTH := 2.15
const LANES := [-32.0, 0.0, 32.0]
const FLAGS := [Vector3(-32, -DEPTH, 0), Vector3(0, -DEPTH, 0), Vector3(32, -DEPTH, 0)]
const BASE_NAMES := ["Западный каземат", "Командный узел", "Восточный каземат"]
const HILLS := [Vector2(-51, -42), Vector2(51, -42), Vector2(-51, 42), Vector2(51, 42)]
const CRATERS := [
	Vector3(-48, -12, 4.2), Vector3(-21, -9, 3.8), Vector3(-13, -23, 3.1),
	Vector3(13, -10, 4.1), Vector3(21, -33, 3.9), Vector3(49, -19, 3.4),
	Vector3(-57, -26, 3.1), Vector3(9, -38, 3.3),
]

static var heights := PackedFloat32Array()
static var structures: Array = []
static var cells: Dictionary = {}
static var mounts: Array[Vector3] = []
static var duckboards := PackedVector3Array()

static func build() -> void:
	if not heights.is_empty():
		return
	heights.resize(STRIDE * STRIDE)
	for z in range(-BORDER, BORDER + 1):
		for x in range(-BORDER, BORDER + 1):
			var at := Vector2(x, z)
			var y := 0.09 * sin(absf(x) * 0.29) * cos(z * 0.19)
			for hill: Vector2 in HILLS:
				var r := ((at - hill) / Vector2(12, 11)).length()
				y += 3.15 * (1.0 - smoothstep(0.13, 1.0, r))
			for crater: Vector3 in CRATERS:
				var center := Vector2(crater.x, crater.y)
				y -= 0.52 * (1.0 - smoothstep(0.0, crater.z, minf(at.distance_to(center), at.distance_to(-center))))
			heights[height_index(x, z)] = y
	trench_line([Vector2(-39, 0), Vector2(39, 0)], 2.10)
	for side in [-1, 1]:
		for lane: float in LANES:
			# Traverse offsets break line of sight down each approach.
			trench_line([
				Vector2(lane - 2 * side, 6 * side), Vector2(lane - 2 * side, 14 * side),
				Vector2(lane + 4 * side, 14 * side), Vector2(lane + 4 * side, 22 * side),
				Vector2(lane, 22 * side), Vector2(lane, 34 * side),
				Vector2(lane - 4 * side, 34 * side), Vector2(lane - 4 * side, 47 * side),
			], 1.90)
			trench_line([Vector2(lane + 3 * side, 5 * side), Vector2(lane + 3 * side, 10 * side)], 1.75)
			ramp(Vector2(lane + 4 * side, 18 * side), Vector2(lane + 13 * side, 18 * side))
			ramp(Vector2(lane, 29 * side), Vector2(lane - 9 * side, 29 * side))
		trench_line([Vector2(-39, 34 * side), Vector2(39, 34 * side)], 2.10)
		trench_line([Vector2(-42, 47 * side), Vector2(42, 47 * side)], 2.25)
		ramp(Vector2(-40, 47 * side), Vector2(-50, 47 * side))
		ramp(Vector2(40, 47 * side), Vector2(50, 47 * side))
		for door in [-4, 4]:
			trench_line([Vector2(door, 47 * side), Vector2(door, 54 * side)], 2.0)
		cut_room(Vector2(0, 55 * side), Vector2(7.7, 5.2))
		build_dugout(side)
	for lane: float in LANES:
		cut_room(Vector2(lane, 0), Vector2(6.4, 6.7))
		build_casemate(lane)
		add_revetments(lane)
	build_field_cover()

static func height_index(x: int, z: int) -> int:
	return (z + BORDER) * STRIDE + x + BORDER

static func ground(x: float, z: float) -> float:
	var at := Vector2(x, z).clamp(Vector2.ONE * -BORDER, Vector2.ONE * (BORDER - 0.001))
	var cx := floori(at.x)
	var cz := floori(at.y)
	var start := heights[height_index(cx, cz)]
	var east := heights[height_index(cx + 1, cz)]
	var south := heights[height_index(cx, cz + 1)]
	var u := at.x - cx
	var v := at.y - cz
	if u + v <= 1.0:
		return start * (1.0 - u - v) + east * u + south * v
	return heights[height_index(cx + 1, cz + 1)] * (u + v - 1.0) + south * (1.0 - u) + east * (1.0 - v)

static func trench_line(points: Array, width: float) -> void:
	for index in range(points.size() - 1):
		var a: Vector2 = points[index]
		var b: Vector2 = points[index + 1]
		carve_line(a, b, width, DEPTH)
		var count := floori(a.distance_to(b) / 2.0)
		for board in range(1, count + 1):
			var p := a.move_toward(b, board * 2.0)
			duckboards.append(Vector3(p.x, p.y, (b - a).angle()))

static func ramp(from: Vector2, to: Vector2) -> void:
	carve_line(from, to, 1.60, 0.0)

static func carve_line(a: Vector2, b: Vector2, width: float, end_depth: float) -> void:
	var reach := width + 1.45
	var lower := a.min(b) - Vector2.ONE * reach
	var upper := a.max(b) + Vector2.ONE * reach
	for z in range(floori(lower.y), ceili(upper.y) + 1):
		for x in range(floori(lower.x), ceili(upper.x) + 1):
			var p := Vector2(x, z)
			var t := clampf((p - a).dot(b - a) / a.distance_squared_to(b), 0.0, 1.0)
			var radius := p.distance_to(a.lerp(b, t))
			var profile := 1.0 - smoothstep(width, reach, radius)
			var index := height_index(x, z)
			heights[index] = minf(heights[index], lerpf(heights[index], -lerpf(DEPTH, end_depth, t), profile))

static func cut_room(center: Vector2, extents: Vector2) -> void:
	for z in range(floori(center.y - extents.y - 1.3), ceili(center.y + extents.y + 1.3) + 1):
		for x in range(floori(center.x - extents.x - 1.3), ceili(center.x + extents.x + 1.3) + 1):
			var beyond := ((Vector2(x, z) - center).abs() - extents).max(Vector2.ZERO).length()
			var index := height_index(x, z)
			heights[index] = lerpf(heights[index], -DEPTH, 1.0 - smoothstep(0.0, 1.3, beyond))

static func shared_box(center: Vector3, size: Vector3, style: String) -> void:
	var shape := AABB(center - size * 0.5, size)
	structures.append([shape, style])
	Grid.index_box(cells, shape)

static func build_casemate(lane: float) -> void:
	shared_box(Vector3(lane, 0.99, 0), Vector3(13.7, 0.46, 14.3), "roof")
	for side: int in [-1, 1]:
		var face := 6.55 * side
		var door := -2.0 * side
		var gun := 2.6 * side
		mounts.append(Vector3(lane + gun, -DEPTH, 4.6 * side))
		var left := minf(door, gun)
		var right := maxf(door, gun)
		for span: Vector2 in [Vector2(-6.5, left - 1.55), Vector2(left + 1.55, right - 1.55), Vector2(right + 1.55, 6.5)]:
			shared_box(Vector3(lane + (span.x + span.y) * 0.5, -0.71, face),
				Vector3(span.y - span.x, 3.0, 0.46), "concrete")
		shared_box(Vector3(lane + door, 0.36, face), Vector3(3.13, 0.83, 0.46), "roof")
		shared_box(Vector3(lane + gun, -1.84, face), Vector3(3.13, 0.78, 0.46), "concrete")
		shared_box(Vector3(lane + gun, 0.28, face), Vector3(3.13, 1.04, 0.46), "concrete")
		for z in [-4.3, 4.3]:
			shared_box(Vector3(lane + 6.45 * side, -0.72, z), Vector3(0.48, 3.0, 4.85), "concrete")
		shared_box(Vector3(lane + 2.7 * side, -1.67, -1.9 * side), Vector3(2.0, 0.94, 0.66), "sand")

static func build_dugout(side: int) -> void:
	shared_box(Vector3(0, 0.56, 55 * side), Vector3(16.7, 0.38, 11.6), "roof")
	shared_box(Vector3(0, -0.82, 60.2 * side), Vector3(16.3, 2.82, 0.5), "concrete")
	for edge in [-1, 1]:
		shared_box(Vector3(7.6 * edge, -0.82, 55 * side), Vector3(0.49, 2.82, 10.1), "boards")
		shared_box(Vector3(edge * 6.65, -0.82, 50.1 * side), Vector3(1.95, 2.82, 0.52), "concrete")
		shared_box(Vector3(edge * 7.0, -1.78, 56.9 * side), Vector3(0.7, 0.74, 2.15), "crates")
	shared_box(Vector3(0, -0.82, 50.1 * side), Vector3(4.7, 2.82, 0.52), "concrete")
	shared_box(Vector3(0, -1.76, 57.95 * side), Vector3(4.1, 0.76, 1.0), "crates")

static func add_revetments(lane: float) -> void:
	for side: int in [-1, 1]:
		for offset: Vector2 in [Vector2(4, 20.4), Vector2(0, 25.8), Vector2(-4, 41.0)]:
			for bank: int in [-1, 1]:
				var x := lane + offset.x * side + bank * 2.03
				var z := offset.y * side
				var floor_y := ground(x, z)
				shared_box(Vector3(x, floor_y + 0.55, z), Vector3(0.19, 1.26, 2.35), "boards")

static func build_field_cover() -> void:
	for side in [-1, 1]:
		for x in [-47, -23, -10, 13, 24, 47]:
			var at := Vector3(x * side, 0, (8 + posmod(x, 6) * 3) * side)
			var y := ground(at.x, at.z)
			if y > -0.55:
				shared_box(Vector3(at.x, y + 0.42, at.z), Vector3(3.5, 0.95, 0.75), "sand")
	for hill: Vector2 in HILLS:
		var rim := hill - Vector2(0.0, signf(hill.y) * 1.6)
		shared_box(Vector3(rim.x, ground(rim.x, rim.y) + 0.37, rim.y), Vector3(3.8, 0.82, 0.72), "sand")
	for side in [-1, 1]:
		shared_box(Vector3((LIMIT + 0.05) * side, 1.05, 0), Vector3(0.45, 4.0, LIMIT * 2.0 + 1.0), "boundary")
		shared_box(Vector3(0, 1.05, (LIMIT + 0.05) * side), Vector3(LIMIT * 2.0 + 1.0, 4.0, 0.45), "boundary")

static func home(team: int) -> Vector3:
	return Vector3(0, -DEPTH, 55 if team == 0 else -55)

static func home_spawns(team: int) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for x in [-5.8, -3.1, 0.0, 3.1, 5.8]:
		for z in [-1.0, 0.65, 2.15]:
			result.append(home(team) + Vector3(x, 0.0, z if team == 0 else -z))
	return result

static func flag_spawns(index: int) -> Array[Vector3]:
	var flag: Vector3 = FLAGS[index]
	return [flag + Vector3(-4.65, 0, 2.8), flag + Vector3(4.65, 0, -2.8),
		flag + Vector3(-3.3, 0, -2.0), flag + Vector3(3.3, 0, 2.0)]

static func terrain_color(x: float, z: float, y: float) -> Color:
	var dull := Color("#4b4740").lerp(Color("#666057"), 0.5 + 0.5 * sin(x * 0.27 + z * 0.13) * cos(z * 0.37))
	var cut := Color("#43352d").lerp(Color("#534d46"), 0.5 + sin(x * 0.83 + z * 1.31) * 0.35)
	return dull.lerp(cut, smoothstep(0.10, 1.1, -y))
