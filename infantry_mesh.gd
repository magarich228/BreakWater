extends RefCounted

const FACETS := 8

static func tapered(view: Node3D, parent: Node3D, origin: Vector3,
		profile: Array, tint: Color) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array[PackedVector3Array] = []
	for section: Vector3 in profile:
		var ring := PackedVector3Array()
		for side in range(FACETS):
			var angle := TAU * (side + 0.5) / FACETS
			ring.append(Vector3(cos(angle) * section.y, section.x, sin(angle) * section.z))
		rings.append(ring)
	for index in range(rings.size() - 1):
		var lower := rings[index]
		var upper := rings[index + 1]
		for side in range(FACETS):
			var next := (side + 1) % FACETS
			var radial := lower[side] + lower[next]
			radial.y = 0.0
			triangle(surface, lower[side], upper[side], upper[next], radial)
			triangle(surface, lower[side], upper[next], lower[next], radial)
	for end in [0, rings.size() - 1]:
		var ring := rings[end]
		var center := Vector3(0, ring[0].y, 0)
		var direction := Vector3.DOWN if end == 0 else Vector3.UP
		for side in range(FACETS):
			triangle(surface, center, ring[side], ring[(side + 1) % FACETS], direction)
	var result: MeshInstance3D = view.mesh_at(parent, origin, surface.commit(), tint)
	result.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	return result

static func triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, direction: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(direction) < 0:
		normal = -normal
	for vertex in [a, b, c]:
		surface.set_normal(normal)
		surface.add_vertex(vertex)

static func span(view: Node3D, parent: Node3D, start: Vector3, end: Vector3,
		root_radius: float, tip_radius: float, tint: Color) -> MeshInstance3D:
	var difference := end - start
	var length := difference.length()
	var profile := [
		Vector3(0, root_radius * 0.72, root_radius * 0.76),
		Vector3(length * 0.28, root_radius, root_radius * 0.87),
		Vector3(length * 0.81, tip_radius, tip_radius * 0.89),
		Vector3(length, tip_radius * 0.8, tip_radius * 0.73),
	]
	var model := tapered(view, parent, start, profile, tint)
	model.quaternion = Quaternion(Vector3.UP, difference / length)
	return model
