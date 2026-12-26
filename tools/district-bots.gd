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
	for t in 3000:
		room.advance()
		for id in room.actors:
			var a: Dictionary = room.actors[id]
			if a.hp<=0:
				continue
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
	print("PASS rooftops, vaults, prone")
	quit()
