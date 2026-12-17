extends RefCounted

# Also the order of the physical segments in the shared ragdoll.
enum { TORSO, HEAD, LEFT_ARM, RIGHT_ARM, LEFT_FOREARM, RIGHT_FOREARM, LEFT_THIGH, RIGHT_THIGH, LEFT_SHIN, RIGHT_SHIN }
const NONE := 255

const HITBOXES = preload("res://src/shared/scenes/characters/hitboxes.tscn")
static var poses: Dictionary = {}

static func index_poses() -> void:
	var scene := HITBOXES.instantiate()
	for stance in scene.get_children():
		var boxes := []
		for part: CollisionShape3D in stance.get_children():
			var shape := part.shape as BoxShape3D
			if not part.disabled:
				boxes.append([part.get_meta("segment"),part.transform*AABB(-shape.size*0.5,shape.size)])
		poses[stance.name] = boxes
	scene.free()

static func volumes(height: float, shift: float, prone: bool) -> Array:
	if poses.is_empty():
		index_poses()
	if prone:
		return poses[&"Prone"]
	var standing := height > 1.4
	var boxes: Array = poses[&"Standing" if standing else &"Crouching"]
	var scale_y := height / (1.77 if standing else 1.16)
	if is_zero_approx(shift) and is_equal_approx(scale_y,1.0):
		return boxes
	var result := []
	for entry: Array in boxes:
		var region: int = entry[0]
		var box: AABB = entry[1]
		if region <= RIGHT_FOREARM:
			box.position.x += shift
		box.position.y *= scale_y
		box.size.y *= scale_y
		result.append([region,box])
	return result
