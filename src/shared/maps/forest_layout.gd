extends RefCounted

const Hull = preload("res://src/shared/maps/map_hull.gd")
const RUNG_SPACING := 0.30
const LIMIT := 104.0
const BASE_NAMES := ["Склад", "Общежитие", "Радиовышка", "Блокпост", "Лесопилка"]
static var roads: Array = []
static var flank_waypoints: Array[Vector2] = []
static var atv_spawns: Array[Vector2] = []
static var atv_headings: Array[float] = []
static var hulls: Dictionary[AABB, Hull] = {}
static var FLAGS: Array[Vector3] = []
static var objects: Array = []
static var mounts: Array[Vector3] = []
static var stairs: Array = []
static var decks: Array[AABB] = []
static var ladders: Array = []
static var trees: Array = []
static var canopy_vertices := PackedVector3Array()
static var canopy_grid: Dictionary = {}
static var canopy_inverse: Dictionary[AABB, Transform3D] = {}
static var road_cells: Dictionary[Vector2i, Array] = {}

static func road_distance(point: Vector2) -> float:
	# All road users sample the track or its immediate shoulder.
	var result := INF
	var at := Vector2i((point / 12.0).floor())
	for road: Array in road_cells.get(at, []):
		var nearest := Geometry2D.get_closest_point_to_segment(point, road[0], road[1])
		result = minf(result, point.distance_squared_to(nearest))
	return sqrt(result)

static func index_roads() -> void:
	for road: Array in roads:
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

static func index_box(cells: Dictionary, box: AABB) -> void:
	var first := cell(box.position)
	var last := cell(box.end)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var id := Vector2i(x, z)
			if not cells.has(id):
				cells[id] = []
			cells[id].append(box)

static func cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / 6.0), floori(point.z / 6.0))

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
