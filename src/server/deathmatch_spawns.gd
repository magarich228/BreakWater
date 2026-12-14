extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const Navigation = preload("res://src/server/navigation.gd")
static var sites: Dictionary[int, Array] = {}

static func areas() -> Array:
	if not sites.has(Arena.map_id):
		var pools := [[], [], []]
		for point: Vector3 in Navigation.reachable_points():
			var area := area_for(point)
			if maxf(absf(point.x), absf(point.z)) > Arena.bounds() - 3.0:
				continue
			if area == 0 and posmod(roundi(point.x + point.z), 3) != 0:
				continue
			if Arena.map_id == 0 and absf(point.y - roundf(point.y / 3.0) * 3.0) > 0.04:
				continue
			if not Arena.body_blocked(point, Arena.body_height(0), 0.53) and accessible(point):
				pools[area].append(point)
		sites[Arena.map_id] = pools
	return sites[Arena.map_id]

static func area_for(point: Vector3) -> int:
	match Arena.map_id:
		0: return clampi(roundi(point.y / 3.0), 0, 2)
		1: return 1 if point.y > Arena.ground(point.x, point.z) + 2.4 else 0
		_: return 1 if point.y < -1.20 else 0

static func accessible(at: Vector3) -> bool:
	var exits := 0
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
		var next := at + direction * 0.95
		next.y = Arena.floor_height(next, at.y + 0.12, 0.11)
		if (absf(next.y - at.y) < 0.24 and not Arena.body_blocked(next, Arena.body_height(0), 0.42)
				and Navigation.clear_walk(at, next)):
			exits += 1
	return exits >= 2

static func sample(count: int, preferred_area: int = -1) -> Array[Vector3]:
	var pools := areas()
	var active: Array[int] = []
	for area in range(pools.size()):
		if not pools[area].is_empty() and (preferred_area == -1 or area == preferred_area):
			active.append(area)
	var selected: Array[Vector3] = []
	var drawn := {}
	var cursor := randi_range(0, active.size() - 1) if not active.is_empty() else 0
	var available := [pools[0].size(), pools[1].size(), pools[2].size()]
	while selected.size() < count and not active.is_empty():
		var area := active[cursor]
		var point: Vector3 = pools[area].pick_random()
		if drawn.has(point):
			continue
		drawn[point] = true
		selected.append(point)
		available[area] -= 1
		if available[area] == 0:
			active.remove_at(cursor)
		else:
			cursor += 1
		if not active.is_empty():
			cursor %= active.size()
	return selected
