extends SceneTree
const Room = preload("res://src/server/match_room.gd")
func _initialize():
	var room := Room.new(2,3,15,3)
	room.join(1)
	var bot: Dictionary = room.actors[-1]
	for i in 8:
		bot.p = Vector3(38*signf(Room.Arena.flags()[i].x),0,3)
		bot.v = 0.0
		bot.nav_goal = -1
		var goal: Vector3 = Room.Arena.flags()[i]
		print("goal ",i," blocked ",Room.Arena.body_blocked(goal,1.76))
		for t in 2350:
			room.tick+=1
			var cmd := room.input_for(-1,bot) if room.tick<bot.get("vault_end",0) else room.bot_hold_stance(bot,room.bot_walk(bot,goal,i,true))
			room.step_actor(-1,bot,cmd)
			room.update_projectiles()
			if bot.p.distance_to(goal)<1.3: break
			if t%350==349:
				print("t ",t," ",bot.p," path ",bot.path.slice(0,3)," cmd ",cmd)
		print("end ",bot.p)
		assert(bot.p.distance_to(goal)<1.3)
	quit()
