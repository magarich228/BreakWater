extends RefCounted

const Hull = preload("res://src/shared/maps/map_hull.gd")
const LIMIT := 32.0
static var hulls: Dictionary[AABB, Hull] = {}
static var FLAGS: Array[Vector3] = []
static var stairs: Array = []
static var decks: Array[AABB] = []
static var walls: Array[AABB] = []
static var solids: Array[AABB] = []
