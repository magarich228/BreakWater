extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Layout = preload("res://src/shared/maps/construction_layout.gd")
const StairGeometry = preload("res://src/shared/maps/stair_geometry.gd")
const Vehicle = preload("res://src/shared/entities/vehicle_sim.gd")
const GRID_LIMIT := int(Layout.LIMIT)
const LEVELS := [0.0, 3.0, 6.0]
static var jump_links := {}
static var district_stair_nodes := {}
static var district_stair_points: Dictionary[Vector3,Vector3i] = {}
static var graphs: Dictionary = {}
static var driving_graphs: Dictionary = {}
static var walkable_regions: Dictionary[int, PackedVector3Array] = {}

class TrenchGraph extends AStar3D:
	var prefer_surface := false

	func _compute_cost(from_id: int, to_id: int) -> float:
		var from := get_point_position(from_id)
		var to := get_point_position(to_id)
		var sheltered := (from.y + to.y) * 0.5 < -1.05
		return from.distance_to(to) * (1.72 if sheltered == prefer_surface else 1.0)

static func path(from: Vector3, to: Vector3, flames: Array[Vector3] = [], prefer_surface: bool = false, stair_load: Dictionary = {}) -> PackedVector3Array:
	var graph := walking_graph()
	if graph is TrenchGraph:
		graph.prefer_surface = prefer_surface
	if graph.get_point_count() == 0:
		return PackedVector3Array()
	var disabled := PackedInt64Array()
	if not flames.is_empty():
		for node: int in graph.get_point_ids():
			var point := graph.get_point_position(node)
			for fire: Vector3 in flames:
				if absf(point.y - fire.y) <= 0.94 and (point - fire).slide(Vector3.UP).length_squared() < 15.21:
					if Arena.world_hit(fire + Vector3.UP * 0.04, point + Vector3.UP * 0.24).is_equal_approx(point + Vector3.UP * 0.24):
						graph.set_point_disabled(node)
						disabled.append(node)
					break
	var start := graph.get_closest_point(from)
	var end := graph.get_closest_point(to)
	# Apply the room's temporary costs only to the stair nodes in this search.
	if Arena.map_id == Arena.DISTRICT:
		for key: Vector3i in stair_load:
			var weight := 1.0 + minf(float(stair_load[key]), 4.0) * 2.0
			for node_id: int in district_stair_nodes.get(key, []):
				graph.set_point_weight_scale(node_id, weight)
	var route := graph.get_point_path(start, end, true) if start >= 0 and end >= 0 else PackedVector3Array()
	if Arena.map_id == Arena.DISTRICT:
		for key: Vector3i in stair_load:
			for node_id: int in district_stair_nodes.get(key, []):
				graph.set_point_weight_scale(node_id, 1.0)
	for node: int in disabled:
		graph.set_point_disabled(node, false)
	return route

static func first_district_stair(route: PackedVector3Array) -> Vector3i:
	for i in range(1,route.size()):
		if absf(route[i].y-route[i-1].y)<0.06:
			continue
		var stair: Vector3i = district_stair_points.get(route[i],district_stair_points.get(route[i-1],Vector3i.ZERO))
		if stair!=Vector3i.ZERO:
			return stair
	return Vector3i.ZERO

# Build once before accepting clients. First route requests must not block active rooms.
static func warm_up() -> void:
	var previous := Arena.map_id
	for index in Arena.MAP_NAMES.size():
		Arena.select_map(index)
		walking_graph()
		if index == 1 and not driving_graphs.has(index):
			driving_graphs[index] = build_driving_graph()
	Arena.select_map(previous)

static func walking_graph() -> AStar3D:
	if not graphs.has(Arena.map_id):
		graphs[Arena.map_id] = build() if Arena.map_id == 0 else build_ground()
	return graphs[Arena.map_id]

static func reachable_points() -> PackedVector3Array:
	if walkable_regions.has(Arena.map_id):
		return walkable_regions[Arena.map_id]
	var graph := walking_graph()
	var points := PackedVector3Array()
	var origin := graph.get_closest_point(Arena.base_spawn(0))
	if origin < 0:
		return points
	var pending := PackedInt64Array([origin])
	var visited := {origin: true}
	while not pending.is_empty():
		var id := pending[-1]
		pending.resize(pending.size() - 1)
		var connections := graph.get_point_connections(id)
		if connections.size() >= 2:
			points.append(graph.get_point_position(id))
		for neighbor: int in connections:
			if not visited.has(neighbor):
				visited[neighbor] = true
				pending.append(neighbor)
	walkable_regions[Arena.map_id] = points
	return points

static func driving_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if not driving_graphs.has(Arena.map_id):
		driving_graphs[Arena.map_id] = build_driving_graph()
	var graph: AStar3D = driving_graphs[Arena.map_id]
	if graph.get_point_count() == 0:
		return PackedVector3Array()
	return graph.get_point_path(graph.get_closest_point(from), graph.get_closest_point(to), true)

static func build_driving_graph() -> AStar3D:
	var graph := AStar3D.new()
	var tiles := {}
	var limit := floori((Arena.bounds() - 2.0) / 4.0)
	for z in range(-limit, limit + 1):
		for x in range(-limit, limit + 1):
			var at := Vector3(x * 4.0, 0, z * 4.0)
			at.y = Arena.ground(at.x, at.z)
			if not Vehicle.route_clear(at, at):
				continue
			var tile := Vector2i(x, z)
			var node := graph.get_available_point_id()
			var near_road := Arena.map_id == 1 and Arena.Forest.road_distance(Vector2(at.x, at.z)) < 3.2
			graph.add_point(node, at, 1.0 if near_road or Arena.map_id == 0 else 1.35)
			tiles[tile] = node
			for offset: Vector2i in [Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]:
				if not tiles.has(tile + offset):
					continue
				var near: int = tiles[tile + offset]
				if Vehicle.route_clear(at, graph.get_point_position(near)):
					graph.connect_points(node, near)
	return graph

static func build_ground() -> AStar3D:
	var nav := TrenchGraph.new() if Arena.map_id == Arena.TRENCH_MAP else AStar3D.new()
	var tiles: Dictionary = {}
	var limit := int(Arena.bounds() / 2.0) - 1
	for x in range(-limit, limit + 1):
		for z in range(-limit, limit + 1):
			var at := Vector3(x * 2, Arena.ground(x * 2, z * 2), z * 2)
			if Arena.body_blocked(at, Arena.CROUCH_HEIGHT):
				continue
			var id := nav.get_available_point_id()
			var cost := 1.0
			if Arena.map_id == Arena.DISTRICT:
				var exposed := absf(at.x)<9.9 or absf(at.x)>26.2 or absf(at.z)>24
				if exposed:
					cost = 1.15 if absf(at.z)>30 or absf(at.x)>34 else 1.72
			nav.add_point(id, at,cost)
			tiles[Vector2i(x, z)] = id
	for tile: Vector2i in tiles:
		for offset: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, 1)]:
			var next := tile + offset
			if not tiles.has(next):
				continue
			var a := nav.get_point_position(tiles[tile])
			var b := nav.get_point_position(tiles[next])
			if absf(a.y - b.y) <= 1.25 and clear_walk(a, b, Arena.CROUCH_HEIGHT):
				nav.connect_points(tiles[tile], tiles[next])
			elif offset.x==0 or offset.y==0:
				connect_jump(nav,tiles[tile],tiles[next])
	for tile: Vector2i in tiles:
		for direction: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			var end := tile+direction*2
			if tiles.has(end) and (not tiles.has(tile+direction)
					or not nav.are_points_connected(tiles[tile],tiles[tile+direction])):
				connect_jump(nav,tiles[tile],tiles[end])
	if Arena.map_id in [1,Arena.DISTRICT]:
		link_buildings(nav,Arena.Forest if Arena.map_id == 1 else Arena.District)
	if Arena.map_id == Arena.DISTRICT:
		for pane: AABB in Arena.District.panes:
			var center := pane.get_center()
			if absf(absf(center.x)-10.0)>0.1 or center.y<4 or not is_equal_approx(fposmod(center.y,3.0),1.47):
				continue
			var at := Vector3(center.x+signf(center.x)*0.95,roundf((center.y-1.47)/3.0)*3.0,center.z)
			if not Arena.body_blocked(at,Arena.STANDING_HEIGHT) and not nav.get_point_connections(nav.get_closest_point(at)).is_empty():
				var eye := at+Vector3.UP*1.1
				var target := Vector3(-eye.x,eye.y,eye.z)
				if Arena.world_hit(eye,target).is_equal_approx(target):
					Arena.District.window_posts.append(at)
	return nav

static func link_buildings(nav: AStar3D, layout: Script) -> void:
	var floors := {}
	for deck: AABB in layout.decks:
		var height := deck.end.y
		for x in range(ceili(deck.position.x + 0.24), floori(deck.end.x - 0.24) + 1):
			for z in range(ceili(deck.position.z + 0.24), floori(deck.end.z - 0.24) + 1):
				var key := Vector3i(x, roundi(height * 100.0), z)
				var at := Vector3(x, height, z)
				if not floors.has(key) and not Arena.body_blocked(at, Arena.CROUCH_HEIGHT):
					var id := nav.get_available_point_id()
					nav.add_point(id, at)
					floors[key] = id
	for key: Vector3i in floors:
		var id: int = floors[key]
		for offset: Vector3i in [Vector3i(1,0,0), Vector3i(0,0,1)]:
			if not floors.has(key + offset):
				continue
			var other: int = floors[key + offset]
			if clear_walk(nav.get_point_position(id), nav.get_point_position(other), Arena.CROUCH_HEIGHT):
				nav.connect_points(id, other)
			else:
				connect_jump(nav,id,other)
		for offset: Vector3i in [Vector3i(2,0,0),Vector3i(0,0,2)]:
			if floors.has(key+offset) and not floors.has(key+offset/2):
				connect_jump(nav,id,floors[key+offset])
	for flight: Array in layout.stairs:
		var start: Vector3 = flight[0]
		var finish: Vector3 = flight[1]
		var heading := (finish - start).slide(Vector3.UP).normalized()
		var first_links := forest_landing(nav, start - heading * 0.62)
		var last_links := forest_landing(nav, finish + heading * 0.44)
		var previous := -1
		for section: Array in StairGeometry.sections(start, finish):
			var begin: Vector3 = section[0]
			var end: Vector3 = section[1]
			var steps := maxi(1, ceili(begin.distance_to(end) / 0.55))
			for step in range(steps + 1):
				var at := begin.lerp(end, float(step) / steps)
				at.y = Arena.floor_height(at, at.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON, 0.10)
				var id := nav.get_available_point_id()
				nav.add_point(id, at)
				if layout == Arena.District:
					# Every flight in the same stairwell shares its entrance.
					var key := Vector3i(signi(roundi(start.x)), 0, signi(roundi(start.z)))
					district_stair_nodes.get_or_add(key, []).append(id)
					district_stair_points[at] = key
				if previous >= 0:
					nav.connect_points(previous, id)
				else:
					for landing in first_links:
						nav.connect_points(id, landing)
				previous = id
		for landing in last_links:
			nav.connect_points(previous, landing)

static func forest_landing(nav: AStar3D, at: Vector3) -> PackedInt64Array:
	var result := PackedInt64Array()
	for id in nav.get_point_ids():
		var point := nav.get_point_position(id)
		if absf(at.y - point.y) < 0.30 and at.distance_squared_to(point) < 6.25 and clear_walk(at, point, Arena.CROUCH_HEIGHT):
			result.append(id)
	return result

static func build() -> AStar3D:
	var nav := AStar3D.new()
	var tiles: Dictionary = {}
	for layer in range(LEVELS.size()):
		var level: float = LEVELS[layer]
		for x in range(-GRID_LIMIT, GRID_LIMIT + 1):
			for z in range(-GRID_LIMIT, GRID_LIMIT + 1):
				var tile := Vector3i(x, layer, z)
				var point := Vector3(x, level, z)
				point.y = Arena.floor_height(point, level + 0.045, 0.06)
				if layer > 0 and absf(point.y - level) > 0.045:
					continue
				if Arena.body_blocked(point, Arena.CROUCH_HEIGHT):
					continue
				var id := nav.get_available_point_id()
				nav.add_point(id, point)
				tiles[tile] = id
		for tile: Vector3i in tiles:
			if tile.y != layer:
				continue
			for offset in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 1), Vector3i(-1, 0, 1)]:
				var neighbor: Vector3i = tile + offset
				if not tiles.has(neighbor):
					continue
				var a := nav.get_point_position(tiles[tile])
				var b := nav.get_point_position(tiles[neighbor])
				if short_walk(a, b, Arena.CROUCH_HEIGHT):
					nav.connect_points(tiles[tile], tiles[neighbor])
				elif offset.x==0 or offset.z==0:
					connect_jump(nav,tiles[tile],tiles[neighbor])
			for offset: Vector3i in [Vector3i(2,0,0),Vector3i(0,0,2)]:
				if tiles.has(tile+offset) and not tiles.has(tile+offset/2):
					connect_jump(nav,tiles[tile],tiles[tile+offset])
	for flight: Array in Layout.stairs:
		link_stairs(nav, tiles, flight[0], flight[1])
	return nav

static func connect_jump(nav: AStar3D, first: int, second: int) -> void:
	for pair in [[first,second],[second,first]]:
		if nav.are_points_connected(pair[0],pair[1],false):
			continue
		var start := nav.get_point_position(pair[0])
		var finish := nav.get_point_position(pair[1])
		var launch := find_jump(start,finish)
		if launch.is_empty():
			continue
		var links: Dictionary = jump_links.get_or_add(Arena.map_id,{})
		links.get_or_add(finish,[]).append([start,launch[0],launch[1]])
		nav.connect_points(pair[0],pair[1],false)

static func find_jump(start: Vector3, finish: Vector3, weapon := 0) -> Array:
	var offset := (finish-start).slide(Vector3.UP)
	if absf(finish.y-start.y)>0.85 or offset.length_squared()>16.1 or offset.length_squared()<0.5:
		return []
	var direction := offset.normalized()
	var lip := Vector3.INF
	for index in range(1,ceili(offset.length()*5)):
		var at := start + direction*index*0.2
		if Arena.body_blocked(at,Arena.CROUCH_HEIGHT):
			lip = at
			break
	if not lip.is_finite() or Arena.body_blocked(lip+Vector3.UP*0.94,Arena.CROUCH_HEIGHT) and Arena.body_blocked(lip+Vector3.UP*0.67,Arena.CROUCH_HEIGHT):
		return []
	var yaw := atan2(-direction.x,-direction.z)
	for runup in [0.18,0.34,0.55,0.83,1.08,1.32]:
		var launch: Vector3 = lip - direction*runup
		if (launch-start).dot(direction)<-0.1:
			continue
		launch.y = Arena.floor_height(launch,start.y+Arena.STEP_HEIGHT)
		if not short_walk(start,launch,Arena.CROUCH_HEIGHT) or Arena.body_blocked(launch,Arena.CROUCH_HEIGHT):
			continue
		var frames := simulate_jump(launch,finish,yaw,true,weapon)
		if frames>0:
			return [launch,frames]
	return []

static func simulate_jump(launch: Vector3, finish: Vector3, yaw: float, crouch: bool = true, weapon := 0) -> int:
	var trial := {p=launch, v=0.0, down=0, recover=0, stance=0, planar=Vector2.ZERO, drift=Vector2.ZERO,
		weapon=weapon, reload=0, raise_ticks=0, lean=0.0}
	var direction := Arena.direction(yaw,0)
	var glass := PackedByteArray()
	if Arena.map_id==Arena.DISTRICT:
		glass.resize(ceili(Arena.District.panes.size()/8.0))
		glass.fill(255)
	for frame in 67:
		var ahead := (finish-Vector3(trial.p)).dot(direction)
		var keys := (1 if ahead>0.13 else 0)|(Arena.CROUCH if crouch else 0)
		Arena.move(trial,keys|(Arena.JUMP if frame==0 else 0),yaw,glass)
		if frame>8 and Arena.grounded_at(trial.p,trial.v) and trial.p.distance_squared_to(finish)<0.32:
			return frame+1
	return 0

static func clear_walk(a: Vector3, b: Vector3, height: float = Arena.STANDING_HEIGHT) -> bool:
	if Arena.map_id == Arena.TRENCH_MAP:
		var last_height := a.y
		var run := (b - a).slide(Vector3.UP).length()
		var samples := maxi(2, ceili(run * 3.0))
		for index in range(1, samples + 1):
			var at := a.lerp(b, float(index) / samples)
			at.y = Arena.ground(at.x, at.z)
			if (absf(at.y - last_height) > run / samples * 0.79 + 0.025
					or Arena.body_blocked(at, height)):
				return false
			last_height = at.y
		return true
	for fraction in [0.25, 0.50, 0.75]:
		var sample := a.lerp(b, fraction)
		var floor_y := Arena.floor_height(sample, maxf(a.y, b.y) + 0.045)
		if absf(sample.y - floor_y) > Arena.STEP_HEIGHT:
			return false
		sample.y = floor_y
		if Arena.body_blocked(sample, height):
			return false
	return true

static func short_walk(a: Vector3, b: Vector3, height: float = Arena.STANDING_HEIGHT) -> bool:
	if absf(a.y - b.y) > 0.30 or a.distance_squared_to(b) > 12.25:
		return false
	var last := a
	var count := maxi(1, ceili(a.distance_to(b) / 0.28))
	for index in range(1, count + 1):
		var at := a.lerp(b, float(index) / count)
		at.y = Arena.floor_height(at, last.y + 0.27, 0.06)
		if absf(at.y - last.y) > 0.23 or Arena.body_blocked(at, height):
			return false
		last = at
	return absf(last.y - b.y) < 0.17

static func link_stairs(nav: AStar3D, tiles: Dictionary, start: Vector3, end: Vector3) -> void:
	var direction := (end - start).slide(Vector3.UP).normalized()
	var previous := -1
	for section: Array in StairGeometry.sections(start, end):
		var first: Vector3 = section[0]
		var last: Vector3 = section[1]
		var count := maxi(1, ceili(first.distance_to(last) / 0.85))
		for index in range(count):
			var at := first.lerp(last, float(index) / count)
			at.y = Arena.floor_height(at, at.y + Arena.STEP_HEIGHT + Arena.FLOOR_EPSILON)
			var node := nav.get_available_point_id()
			nav.add_point(node, at)
			if previous != -1:
				nav.connect_points(previous, node)
			else:
				link_landing(nav, tiles, node, start - direction * 0.46, roundi(start.y / 3.0))
			previous = node
	var top := nav.get_available_point_id()
	nav.add_point(top, end)
	nav.connect_points(previous, top)
	link_landing(nav, tiles, top, end + direction * 0.52, roundi(end.y / 3.0))

static func link_landing(nav: AStar3D, tiles: Dictionary, node: int, center: Vector3, layer: int) -> void:
	var guess := Vector3i(roundi(center.x), layer, roundi(center.z))
	for x in range(-2, 3):
		for z in range(-2, 3):
			var tile := guess + Vector3i(x, 0, z)
			if not tiles.has(tile):
				continue
			var point := nav.get_point_position(tiles[tile])
			var landing := nav.get_point_position(node)
			if point.distance_squared_to(center) <= 2.45 and clear_walk(landing, point, Arena.CROUCH_HEIGHT):
				nav.connect_points(node, tiles[tile])
