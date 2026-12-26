extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
func _initialize():
	var room := Room.new(32,3,15,3,2)
	room.join(1)
	print("panes ",Arena.District.panes.size()," stairs ",Arena.District.stairs.size())
	for actor in room.actors.values():
		assert(actor.p.x * (-1 if actor.team == 0 else 1) > 35)
	for weapon in Room.Equipment.HAND_GRENADES:
		room.broken.fill(0)
		var center: Vector3 = Arena.District.panes[0].get_center()
		room.grenades.assign([{id=1,owner=1,team=0,expires=120,weapon=weapon,p=center-Vector3.RIGHT*0.2,velocity=Vector3.RIGHT*24}])
		room.update_grenades()
		assert(room.broken[0]&1 and room.grenades[0].p.x>center.x)
	print("PASS all grenade types through glass")
	# Flat throws should clear a 2.8 m ceiling and enter a window from across a lane.
	for weapon in Room.Equipment.HAND_GRENADES:
		room.broken.fill(0)
		var eye := Vector3(0,1.65,10)
		var v := Room.Grenade.velocity(-PI/2,0.04,Vector2.ZERO,weapon)
		var g := {id=1,owner=1,team=0,expires=120,weapon=weapon,p=Room.Grenade.launch(eye,-PI/2,0.04),velocity=v}
		room.grenades.assign([g])
		for i in 35:
			room.update_grenades()
			assert(g.p.y<2.8)
			if g.p.x>10.1: break
		print("throw ",weapon," ",g.p)
		assert(g.p.x>10.1)
		for mode in [[true,false],[false,true],[false,false]]:
			var speed := Room.Grenade.velocity(0,0,Vector2.ZERO,weapon,mode[0],mode[1]).length()
			assert(is_equal_approx(speed/v.length(),0.3 if mode[0] else (0.65 if mode[1] else 1.0)))
	var walker: Dictionary = room.actors[1]
	walker.hp = 100
	for flight in Arena.District.stairs:
		var heading := signf(flight[1].x-flight[0].x)
		walker.p = flight[0]-Vector3.RIGHT*heading*0.55
		walker.v = 0.0
		for i in 74:
			Arena.move(walker,1,-heading*PI/2)
		if absf(walker.p.y-flight[1].y)>0.1:
			print("blocked ",flight," at ",walker.p)
			assert(false)
	print("PASS 40 stair flights")
	walker.p = Vector3(9.42,0,10)
	for i in 55:
		Arena.move(walker,1|Arena.CROUCH|(Arena.JUMP if i==0 else 0),-PI/2)
	assert(walker.p.x<10)
	room.broken.fill(255)
	walker.p = Vector3(9.42,0,10)
	walker.v = 0
	for i in 55:
		Arena.move(walker,1|Arena.CROUCH|(Arena.JUMP if i==0 else 0),-PI/2,room.broken)
	print("window ",walker.p)
	assert(walker.p.x>10.4)
	seed(582)
	for i in 500:
		var start := Vector3(randf_range(-32,32),randf_range(0,16),randf_range(-38,38))
		var end := Vector3(randf_range(-32,32),randf_range(0,16),randf_range(-38,38))
		var radius := 0.08 if i%2 else 0.0
		var closest := end
		for box: AABB in Arena.obstacles(start,end,radius):
			var hit: Variant = box.grow(radius).intersects_segment(start,closest)
			if hit!=null:
				closest = hit
		assert(closest.distance_to(Arena.solid_hit(start,end,radius))<0.005)
	print("PASS 500 district collision rays")
	var bot: Dictionary = room.actors[-1]
	bot.p = Vector3(8,0,10)
	bot.yaw = -PI/2
	bot.loadout = [0,1,3,19]
	bot.weapon = 0
	bot.magazines[0] = 30
	bot.hp = 100
	room.broken.fill(0)
	var goal := Vector3(12,0,10)
	var path := Room.Navigation.path(bot.p,goal)
	print("window path ",path)
	for side in [-1,1]:
		var entry := Vector3(0,1.05,29*side)
		var exit := Vector3(0,1.05,37.5*side)
		assert(Arena.world_hit(entry,exit).is_equal_approx(exit))
		var far := Vector3(35,1.55,40.5*side)
		assert(not Arena.world_hit(Vector3(-35,1.55,40.5*side),far).is_equal_approx(far))
	assert(path.size()==2)
	for i in 100:
		room.tick += 1
		var cmd := room.input_for(-1,bot) if room.tick<bot.get("vault_end",0) else room.bot_hold_stance(bot,room.bot_walk(bot,goal,1,true))
		room.step_actor(-1,bot,cmd)
		room.update_projectiles()
		if bot.p.x>10.55:
			break
	print("bot entry ",bot.p," magazine ",bot.magazines[0])
	assert(bot.p.x>10.55 and bot.magazines[0]<30)
	var points := Room.Navigation.reachable_points()
	print("Facing window posts ",Arena.District.window_posts.size())
	assert(Arena.District.window_posts.size()>=4)
	for flag in Arena.flags():
		var near := INF
		for point in points:
			near = minf(near,point.distance_to(flag))
		print("flag ",flag," nav ",near)
		assert(near < 1.6)
	for s in [-1,1]:
		var roof := false
		for p in points:
			if p.y >= 14.95 and s*p.x>10:
				roof = true
		print("roof ",s," ",roof)
		assert(roof)
	print("PASS TDM spawns, flags and both roofs")
	quit()
