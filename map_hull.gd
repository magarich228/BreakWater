extends RefCounted

var pose: Transform3D
var bounds: AABB
var points := PackedVector3Array()
var planes: Array[Plane] = []

func _init(mesh: Mesh, transform: Transform3D) -> void:
	pose = transform
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for vertex in vertices:
		points.append(pose.basis * vertex)
	bounds = AABB(pose.origin + points[0], Vector3.ZERO)
	for vertex in points:
		bounds = bounds.expand(pose.origin + vertex)
	for triangle in range(0, indices.size(), 3):
		var a := points[indices[triangle]]
		var b := points[indices[triangle + 1]]
		var c := points[indices[triangle + 2]]
		var cross := (b - a).cross(c - a)
		if cross.length_squared() < 0.000000000001:
			continue
		var normal := cross.normalized()
		if normal.dot(a) < 0.0:
			normal = -normal
		var plane := Plane(normal, normal.dot(a))
		if not overlaps_plane(plane):
			planes.append(plane)

func overlaps_plane(plane: Plane) -> bool:
	for existing in planes:
		if plane.is_equal_approx(existing):
			return true
	return false

func intersect(from: Vector3, to: Vector3, radius: float = 0.0, horizontal_margin: float = 0.0) -> Variant:
	var start := from - pose.origin
	var direction := to - from
	var enter := 0.0
	var leave := 1.0
	for plane in planes:
		var distance := plane.distance_to(start) - radius
		distance -= horizontal_margin * Vector2(plane.normal.x, plane.normal.z).length()
		var advance := plane.normal.dot(direction)
		if absf(advance) < 0.000001:
			if distance > 0.0:
				return null
			continue
		var fraction := -distance / advance
		if advance < 0.0:
			enter = maxf(enter, fraction)
		else:
			leave = minf(leave, fraction)
		if enter > leave:
			return null
	return from + direction * enter

func contact_plane(at: Vector3, radius: float) -> Plane:
	var local := at - pose.origin
	var closest := Plane(Vector3.UP, -INF)
	for plane in planes:
		var separation := plane.distance_to(local) - radius
		if separation > closest.d:
			closest = Plane(plane.normal, separation)
	return closest

func add_static_body(parent: Node3D) -> void:
	var body := StaticBody3D.new()
	body.position = pose.origin
	body.collision_layer = 2
	body.collision_mask = 0
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
