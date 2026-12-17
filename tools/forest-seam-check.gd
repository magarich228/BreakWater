extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var room := Room.new(1, 3, 15, 1)
	room.join(1)
	room.deploy(1, room.actors[1].life, [0, 1, 3, 2])
	var player: Dictionary = room.actors[1]
	var hulls := Arena.obstacle_hulls()
	var trees := 0
	var rocks := 0
	var jumps := 0
	for bounds: AABB in hulls:
		var hull = hulls[bounds]
		if hull.trunk:
			var center: Vector3 = hull.pose.origin
			var low := Vector3(center.x, Arena.ground(center.x, center.z), center.z)
			var high := low + Vector3.UP * 8.0
			var clearance := maxf(bounds.size.x, bounds.size.z) * 0.5 + 2.0 * Arena.ACTOR_RADIUS + 0.12
			for nearby: AABB in Arena.obstacles(low, high, clearance):
				var obstacle = hulls.get(nearby)
				if obstacle and obstacle.rock and obstacle.intersect(low, high, 0.0, clearance) != null:
					push_error("A tree still narrows the gap at %s" % center)
					quit(1)
					return
			trees += 1
		elif hull.rock:
			rocks += 1
			for offset in 16:
				var radial := Vector3.RIGHT.rotated(Vector3.UP, offset * TAU / 16.0)
				var high := bounds.get_center() + radial * bounds.size * 0.36
				high.y = bounds.end.y + 0.2
				var low := Vector3(high.x, Arena.ground(high.x, high.z), high.z)
				var contact := Arena.clip_rock_descent(high, low, Arena.ACTOR_RADIUS)
				if contact.y < low.y + 0.12 or Arena.body_blocked(contact, Arena.STANDING_HEIGHT):
					continue
				if Arena.floor_height(contact, contact.y + Arena.FLOOR_EPSILON) >= contact.y - Arena.FLOOR_EPSILON:
					continue
				if Arena.ceiling_height(contact, contact.y + Arena.STANDING_HEIGHT, contact.y + Arena.STANDING_HEIGHT + 0.2) < contact.y + Arena.STANDING_HEIGHT + 0.15:
					continue
				player.p = contact
				player.v = 0.0
				player.planar = Vector2.ZERO
				player.drift = Vector2.ZERO
				player.air_tuck = false
				Arena.move(player, Arena.JUMP, 0.0)
				if player.v <= 0.0:
					push_error("Jump blocked on rock contact at %s" % contact)
					quit(1)
					return
				jumps += 1
	print("Forest seam checks: ", trees, " trunks, ", rocks, " rocks, ", jumps, " jumps from steep rock contacts")
	quit(0 if trees > 900 and rocks > 100 and jumps > 50 else 1)
