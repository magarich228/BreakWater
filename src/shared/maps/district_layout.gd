extends RefCounted

const Hull = preload("res://src/shared/maps/map_hull.gd")
const LIMIT := 44.0
const BASE_NAMES := ["Запад · 2", "Запад · 4", "Восток · 2", "Восток · 4", "Крыша З", "Крыша В", "Гаражи З", "Гаражи В"]
static var FLAGS: Array[Vector3] = []
static var mounts: Array[Vector3] = []
static var stairs := []
static var decks: Array[AABB] = []
static var hulls: Dictionary[AABB,Hull] = {}
static var window_posts: Array[Vector3] = []
static var panes: Array[AABB] = []
static var by_box := {}
static var windows := {}
static var cells := {}
static var ray_cells := {}
static var padded := {}

# Visit only cells crossed by the shot, in order. The extra margin on
# indexed shapes covers swept projectiles and contacts on cell boundaries.
static func trace(start: Vector3, finish: Vector3, radius: float) -> Vector3:
	var d := finish-start
	var cell := Vector3i((start/3).floor())
	var step := Vector3i(d.sign())
	var edge := Vector3(cell+step.max(Vector3i.ZERO))*3.0
	var next := Vector3.INF
	var stride := Vector3.INF
	for axis in 3:
		if d[axis] != 0:
			next[axis] = (edge[axis]-start[axis])/d[axis]
			stride[axis] = absf(3.0/d[axis])
	var closest := finish
	var end_fraction := 1.0
	var length_sq := d.length_squared()
	if length_sq < 1e-12:
		return finish
	while true:
		for box: AABB in ray_cells.get(cell,[]):
			var shape := box if radius == 0 else box.grow(radius)
			var hit: Variant = shape.intersects_segment(start,closest)
			if hit != null:
				closest = hit
				end_fraction = (closest-start).dot(d)/length_sq
		var axis := next.min_axis_index()
		if next[axis] >= end_fraction:
			break
		cell[axis] += step[axis]
		next[axis] += stride[axis]
	return closest

static func blocked(at: Vector3,height: float,broken: PackedByteArray) -> bool:
	var key := Vector2i(floori(at.x/6),floori(at.z/6))
	for pane: AABB in windows.get(key,[]):
		var idx: int = by_box[pane]
		if broken.size()>(idx>>3) and broken[idx>>3] & (1<<(idx&7)):
			continue
		if panes[idx].grow(0.28).intersects_segment(at,at+Vector3.UP*height)!=null:
			return true
	return false

static func index_box(box: AABB) -> void:
	if box.size.x >= 3 and box.size.z >= 4 and is_equal_approx(box.size.y,0.2):
		decks.append(box)
	var expanded := box.grow(0.16)
	var first := Vector3i((expanded.position/3).floor())
	var last := Vector3i((expanded.end/3).floor())
	for x in range(first.x,last.x+1):
		for z in range(first.z,last.z+1):
			for y in range(first.y,last.y+1):
				ray_cells.get_or_add(Vector3i(x,y,z),[]).append(box)
	var pad := box.grow(0.55)
	for x in range(floori(pad.position.x/3),floori(pad.end.x/3)+1):
		for z in range(floori(pad.position.z/3),floori(pad.end.z/3)+1):
			padded.get_or_add(Vector2i(x,z),[]).append(box)
	var a := Vector2i((Vector2(box.position.x,box.position.z)/3).floor())
	var b := Vector2i((Vector2(box.end.x,box.end.z)/3).floor())
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			cells.get_or_add(Vector2i(x,z),[]).append(box)

static func nearby(from: Vector3,to: Vector3,margin: float) -> Array:
	if from==to and margin <= 0.55:
		return padded.get(Vector2i(floori(from.x/3),floori(from.z/3)),[])
	var a := Vector3i(((from.min(to)-Vector3.ONE*margin)/3).floor())
	var b := Vector3i(((from.max(to)+Vector3.ONE*margin)/3).floor())
	if a.x == b.x and a.z == b.z:
		return cells.get(Vector2i(a.x,a.z),[])
	var found := {}
	for x in range(a.x,b.x+1):
		for z in range(a.z,b.z+1):
			for box: AABB in cells.get(Vector2i(x,z),[]):
				found[box] = true
	return found.keys()
