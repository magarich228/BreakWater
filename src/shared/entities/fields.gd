extends RefCounted

const Arena = preload("res://src/shared/arena.gd")
const FIRE_RADIUS := 3.75
const SMOKE_RADIUS := 4.65
const FRAG_RADIUS := 8.6
const RPG_RADIUS := 12.4

# Trace short paths from the impact down to the floor, then walk the terrain.
# Both peers reconstruct these points from the same centimetre-quantized origin.
static func samples(impact: Vector3, smoke: bool) -> PackedVector3Array:
	var seed_point := impact.snapped(Vector3.ONE*0.01)
	var center := seed_point
	center.y = Arena.floor_height(center,center.y+0.03,0.0)+0.08
	var points := PackedVector3Array([center])
	var radius := SMOKE_RADIUS-0.8 if smoke else FIRE_RADIUS-0.46
	for ray in 16:
		var step := Vector3.RIGHT.rotated(Vector3.UP,TAU*ray/16.0)*radius/4.0
		var previous := center
		for ring in 4:
			var dest := previous+step
			dest.y = Arena.floor_height(dest,previous.y+0.65,0.0)+0.08
			if previous.y-dest.y>1.55 or dest.y-center.y>1.65:
				break
			var high := maxf(previous.y,dest.y)+0.12
			var a := Vector3(previous.x,high,previous.z)
			var b := Vector3(dest.x,high,dest.z)
			if not Arena.world_hit(previous,a).is_equal_approx(a) or not Arena.world_hit(a,b).is_equal_approx(b) or not Arena.world_hit(b,dest).is_equal_approx(dest):
				var wall := Arena.world_hit(previous,previous+step)
				if not wall.is_equal_approx(previous+step):
					var edge := wall.move_toward(previous,0.07)
					for lift in [0.27,0.58]:
						points.append(Arena.world_hit(edge,edge+Vector3.UP*lift).move_toward(edge,0.04))
				break
			points.append(dest)
			previous=dest
	if not smoke and seed_point.y-center.y>0.38:
		# Burning droplets run down a wall or fall from a ceiling.
		for i in 9:
			points.append(seed_point.lerp(center,i/9.0))
		for i in 8:
			var edge := seed_point+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/8.0)*0.62
			points.append(Arena.world_hit(seed_point,edge).move_toward(seed_point,0.04))
	return points

static func touches(points: PackedVector3Array, feet: Vector3, height: float) -> bool:
	for at in points:
		if absf(at.x-feet.x)>0.84 or absf(at.z-feet.z)>0.84:
			continue
		var target := feet+Vector3.UP*clampf(at.y-feet.y,0.16,height)
		if at.distance_squared_to(target)<0.71 and Arena.world_hit(at,target).is_equal_approx(target):
			return true
	return false
