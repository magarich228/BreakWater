extends SceneTree
const Room = preload("res://src/server/match_room.gd")
func _initialize():
	seed(27)
	var room := Room.new(32,3,15,3)
	room.join(1)
	for i in room.owners.size():
		var flag: Vector3 = Room.Arena.flags()[i]
		assert(not Room.Arena.body_blocked(flag,1.76))
		for p in room.flag_spawn_points(i):
			if Room.Arena.body_blocked(p,1.76):
				assert(false,"blocked spawn")
	var vaults := {}
	var floors := {}
	var prone := {}
	var window_floors := {}
	var window_shots := 0
	var rear_visits := {}
	var squad_lanes := {}
	for t in 3000:
		room.advance()
		for event: Array in room.shots:
			if event[1]!=room.tick or event[5]<Room.Equipment.SHOT_EVENT:
				continue
			var from: Vector3 = event[3]
			var velocity: Vector3 = event[4]
			if absf(from.x)>10 and absf(from.x)<13 and from.y>3 and absf(from.z)<23 and from.x*velocity.x<0:
				window_shots += 1
		for id in room.actors:
			var a: Dictionary = room.actors[id]
			if a.hp<=0:
				continue
			if absf(a.p.x)>25.5 and absf(a.p.z)>15:
				rear_visits[id] = true
			if a.get("squad_lane",-1)>=0:
				squad_lanes[a.squad_lane]=true
			var post: Vector3 = a.get("district_post",Vector3.INF)
			if post.distance_squared_to(a.p)<0.85:
				window_floors[roundi(post.y/3)] = true
			if a.stance==2 and not a.down and not a.recover:
				prone[id] = true
			if a.get("vault_end",0)>room.tick:
				vaults[id] = true
			if absf(a.p.x)>10 and absf(a.p.x)<26 and absf(a.p.z)<24:
				var level := floori((a.p.y+0.03)/3)
				floors.get_or_add(level,{})[id] = true
		if t%600==599:
			print(t," owners ",room.owners," prone ",prone.size()," vault ",vaults.size())
			for f in floors:
				print("floor ",f," bots ",floors[f].size())
	assert(floors.has(5) and not vaults.is_empty() and not prone.is_empty())
	print("Window posts reached on floors ",window_floors.keys(),", shots toward the courtyard ",window_shots)
	assert(not window_floors.is_empty() and squad_lanes.size()==3 and rear_visits.size()>=7)
	print("PASS rooftops, vaults, prone, window positions and rear routes. Rear visits ",rear_visits.size())
	quit()
