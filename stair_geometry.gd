extends RefCounted

const RISER := 0.188

static func sections(start: Vector3, end: Vector3) -> Array:
	var rise := end.y - start.y
	var run := absf(end.z - start.z)
	var count := ceili(rise / RISER)
	var tread := minf(0.39, run / count)
	var apron := maxf(0.0, run - tread * count)
	if apron < 0.45:
		return [[start, end, count]]
	var heading := signf(end.z - start.z)
	var split := count / 2
	var first := start + Vector3(0, rise * float(split) / count, heading * tread * split)
	var landing := first + Vector3(0, 0, heading * apron)
	return [[start, first, split], [first, landing, 1], [landing, end, count - split]]

static func boxes(start: Vector3, end: Vector3, width: float, thickness: float) -> Array[AABB]:
	var result: Array[AABB] = []
	for section: Array in sections(start, end):
		var a: Vector3 = section[0]
		var b: Vector3 = section[1]
		var count: int = section[2]
		for index in range(count):
			var front := a.lerp(b, float(index) / count)
			var back := a.lerp(b, float(index + 1) / count)
			result.append(AABB(Vector3(a.x - width * 0.5, back.y - thickness, minf(front.z, back.z)),
				Vector3(width, thickness, absf(front.z - back.z) + 0.004)))
	return result
