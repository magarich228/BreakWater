extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena

func _initialize():
	for map in Arena.MAP_NAMES.size():
		var room := Room.new(1,3,15,map,0,30)
		room.score[0] = 10000
		room.tick = 20*60*60
		room.advance()
		assert(room.winner<0)
		room.tick = 30*60*60-1
		room.advance()
		assert(room.winner==0)
	Arena.select_map(2)
	var reachable := Room.Navigation.reachable_points()
	for index in 2:
		var a: Vector3 = Arena.flags()[index]
		var b: Vector3 = Arena.flags()[index+1]
		for eye in [0.46,1.04,1.65]:
			assert(not Arena.world_hit(a+Vector3.UP*eye,b+Vector3.UP*eye).is_equal_approx(b+Vector3.UP*eye))
		var route := Room.Navigation.path(a,b)
		assert(route.size()>5 and route[-1].distance_to(b)<2.1)
		assert(reachable.has(route[-1]))
	print("PASS 30-minute Conquest and bunker sightlines with connected detours")
	quit()
