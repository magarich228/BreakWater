extends RefCounted

var trunk := false
var rock := false
var pose: Transform3D
var bounds: AABB
var points := PackedVector3Array()
var planes: Array[Plane] = []

func _init(shape: Shape3D, transform: Transform3D, model: MeshInstance3D) -> void:
	pose = transform
	var vertices := PackedVector3Array()
	if shape is BoxShape3D:
		var box := AABB(-shape.size*0.5,shape.size)
		for index in 8:
			vertices.append(box.get_endpoint(index))
	else:
		vertices = shape.points
	for vertex in vertices:
		var point := pose.basis * vertex
		if not points.has(point):
			points.append(point)
	bounds = AABB(pose.origin + points[0], Vector3.ZERO)
	for vertex in points:
		bounds = bounds.expand(pose.origin + vertex)
	# Reuse the triangle indices when the authored hull still matches the mesh.
	if model and shape is ConvexPolygonShape3D:
		var arrays := model.mesh.surface_get_arrays(0)
		var original: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var matched := original.size()==vertices.size() and not indices.is_empty()
		if matched:
			for i in original.size():
				if not (model.transform * original[i]).is_equal_approx(vertices[i]):
					matched = false
					break
		if matched:
			for i in range(0,indices.size(),3):
				var a := pose.basis * vertices[indices[i]]
				var b := pose.basis * vertices[indices[i+1]]
				var c := pose.basis * vertices[indices[i+2]]
				var cross := (b-a).cross(c-a)
				if cross.length_squared()<1e-12:
					continue
				var normal := cross.normalized()
				if normal.dot(a)<0:
					normal = -normal
				var face := Plane(normal,normal.dot(a))
				if not overlaps_plane(face):
					planes.append(face)
			return
	# Supporting planes of an edited convex shape. Computed once when indexing.
	for i in points.size():
		for j in range(i+1,points.size()):
			var edge := points[j]-points[i]
			for k in range(j+1,points.size()):
				var normal := edge.cross(points[k]-points[i])
				if normal.length_squared()<0.000000001:
					continue
				normal = normal.normalized()
				var plane := Plane(normal,normal.dot(points[i]))
				var positive := false
				var negative := false
				for point in points:
					var d := plane.distance_to(point)
					positive = positive or d > 0.00005
					negative = negative or d < -0.00005
					if positive and negative:
						break
				if positive and negative:
					continue
				if positive:
					plane = -plane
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
