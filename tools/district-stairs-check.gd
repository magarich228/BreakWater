extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Nav = Room.Navigation

func _initialize():
	seed(75)
	var room := Room.new(24,3,15,Arena.DISTRICT)
	room.join(1)
	var start := Vector3(-17,3,0)
	var goal := Vector3(-30,0,0)
	var baseline := Nav.first_district_stair(Nav.path(start,goal))
	assert(baseline != Vector3i.ZERO)
	var alternate := Nav.first_district_stair(Nav.path(start,goal,[],false,{baseline:4.0}))
	print("Stair comparison ",baseline," vs ",alternate," nodes ",Nav.district_stair_nodes[baseline].size())
	assert(alternate.x==baseline.x and alternate.y==baseline.y and alternate.z==-baseline.z)
	assert(Nav.first_district_stair(Nav.path(start,goal))==baseline)
	var participants := []
	var assigned := {}
	for id in room.actors:
		var actor: Dictionary = room.actors[id]
		if id>=0 or actor.team!=0 or participants.size()==8:
			continue
		actor.p = start
		actor.v = 0.0
		actor.bot_ready_at = 0
		room.bot_walk(actor,goal,27,true)
		var stair: Vector3i = actor.nav_stair
		assigned[stair] = assigned.get(stair,0)+1
		participants.append(id)
	for id in room.actors.keys():
		if id not in participants:
			room.actors.erase(id)
	# The glass and projectile path have their own integration check.
	room.broken.fill(255)
	print("Planned stairs for eight bots ",assigned)
	assert(assigned.size()==2 and assigned[baseline]<=5)
	var exits := {}
	var arrived := {}
	for i in 1450:
		room.tick += 1
		for id in participants:
			if arrived.has(id):
				continue
			var actor: Dictionary = room.actors[id]
			var command := room.input_for(id,actor) if room.tick<actor.get("vault_end",0) else room.bot_walk(actor,goal,27,true)
			assert(not command.is_empty(), "A participant stopped accepting movement commands")
			room.step_actor(id,actor,room.bot_hold_stance(actor,command))
			if not exits.has(id) and actor.p.y<1.10:
				exits[id] = signf(actor.p.z)
			if actor.p.distance_to(goal)<1.50:
				arrived[id] = true
		room.update_projectiles()
		if arrived.size()==participants.size():
			break
	print("Observed stair exits ",exits," reached destination ",arrived.size())
	assert(exits.values().has(-1.0) and exits.values().has(1.0))
	assert(arrived.size()==participants.size())
	print("PASS bots use both stairwells and reach the assigned exit")
	quit()
