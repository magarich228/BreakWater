extends RefCounted
const Hull = preload("res://src/shared/maps/map_hull.gd")
const LIMIT := 64.0
static var hulls: Dictionary[AABB, Hull] = {}
static var FLAGS: Array[Vector3] = []
const BASE_NAMES := ["Западный каземат", "Командный узел", "Восточный каземат"]
static var structures: Array = []
static var mounts: Array[Vector3] = []
