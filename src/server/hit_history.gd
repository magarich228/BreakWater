extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const SNAPSHOT_INTERVAL := 3
const MAX_REWIND := 21
const UNITS_PER_TICK := 4

var frames := {}
var sampled := {}

func record(tick: int, actors: Dictionary, bodies: Node) -> void:
	if tick % SNAPSHOT_INTERVAL:
		return
	var frame := {}
	for id: int in actors:
		var actor: Dictionary = actors[id]
		if actor.waiting or actor.hp <= 0:
			continue
		var pose := {life = actor.life, p = actor.p, yaw = actor.yaw, fall_yaw = actor.fall_yaw,
			mount = actor.mount, lean = actor.lean, stance = actor.stance, down = actor.down, recover = actor.recover}
		if bodies and actor.down and bodies.ragdolls.has(id):
			pose.capsules = bodies.hit_capsules(id)
		frame[id] = pose
	frames[tick] = frame
	frames.erase(tick - MAX_REWIND - 6)

func sample(stamp: int) -> Dictionary:
	if sampled.has(stamp):
		return sampled[stamp]
	var tick := float(stamp) / UNITS_PER_TICK
	var lower := floori(tick / SNAPSHOT_INTERVAL) * SNAPSHOT_INTERVAL
	var before: Dictionary = frames.get(lower, {})
	var mix := (tick - lower) / SNAPSHOT_INTERVAL
	var after: Dictionary = frames.get(lower + SNAPSHOT_INTERVAL, {}) if mix > 0 else before
	if before.is_empty() or after.is_empty():
		sampled[stamp] = {}
		return {}
	var poses := {}
	for id: int in after:
		var target: Dictionary = after[id]
		var first: Dictionary = before.get(id, target)
		if first.life != target.life or is_zero_approx(mix):
			poses[id] = target
			continue
		var pose := target.duplicate()
		pose.p = first.p.lerp(target.p, mix)
		pose.yaw = lerp_angle(first.yaw, target.yaw, mix)
		pose.lean = lerpf(first.lean, target.lean, mix)
		if first.has("capsules") and target.has("capsules"):
			pose.capsules = []
			for i in target.capsules.size():
				var a: Array = first.capsules[i]
				var b: Array = target.capsules[i]
				pose.capsules.append([a[0].interpolate_with(b[0],mix), b[1], b[2], b[3]])
		poses[id] = pose
	sampled[stamp] = poses
	return poses
