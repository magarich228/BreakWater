extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
static var sites: Dictionary[int, Array] = {}

static func points() -> Array:
	if not sites.has(Arena.map_id):
		var pool: Array[Vector3] = []
		var stride := 4 if Arena.map_id == 0 else 6
		var limit := floori(Arena.bounds()) - 6
		for x in range(-limit, limit + 1, stride):
			for z in range(-limit, limit + 1, stride):
				var point := Vector3(x, Arena.ground(x, z), z)
				if not Arena.body_blocked(point, Arena.body_height(0), 0.53) and accessible(point):
					pool.append(point)
		sites[Arena.map_id] = pool
	return sites[Arena.map_id]

static func accessible(at: Vector3) -> bool:
	var exits := 0
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
		var next := at + direction * 0.95
		next.y = Arena.ground(next.x, next.z)
		if absf(next.y - at.y) < 0.42 and not Arena.body_blocked(next, Arena.body_height(0), 0.42):
			exits += 1
	return exits >= 2

static func sample(count: int) -> Array[Vector3]:
	var pool := points()
	var selected: Array[Vector3] = []
	if pool.is_empty():
		return selected
	var drawn := {}
	while selected.size() < mini(count, pool.size()):
		var index := randi_range(0, pool.size() - 1)
		if not drawn.has(index):
			drawn[index] = true
			selected.append(pool[index])
	return selected
