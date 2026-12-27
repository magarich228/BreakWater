extends RefCounted

const SLASH_WINDUP := 6
const STAB_WINDUP := 11
const SLASH_HIT_RECOVERY := 30
const SLASH_MISS_RECOVERY := 24
const STAB_HIT_RECOVERY := 66
const STAB_MISS_RECOVERY := 60
const SWING_EVENT := 11
const IMPACT_EVENT := 12
const WALL_EVENT := 13
const INPUT_STAMP_BIT := 0x80000000

static func duration(heavy: bool, hit: bool) -> int:
	if heavy:
		return STAB_HIT_RECOVERY if hit else STAB_MISS_RECOVERY
	return SLASH_HIT_RECOVERY if hit else SLASH_MISS_RECOVERY

static func damage(heavy: bool, behind: bool, repeated: bool) -> int:
	if behind:
		return 180 if heavy else 90
	if heavy:
		return 65
	return 25 if repeated else 40

static func hits_back(target: Vector3, target_yaw: float, attacker: Vector3) -> bool:
	# Facing is evaluated in the horizontal plane. Side hits stay frontal.
	var approach := (target - attacker).slide(Vector3.UP).normalized()
	var facing := Vector3.FORWARD.rotated(Vector3.UP, target_yaw)
	return approach.dot(facing) >= 0.60
