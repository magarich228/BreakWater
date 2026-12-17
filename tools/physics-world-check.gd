extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Client = preload("res://src/client/game_client.gd")

func _initialize():
	run.call_deferred()

func run():
	seed(72)
	var client := Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	client._on_room_reply("TEST1",1,"",15,0)
	var room := Room.new(2)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,10,3,2])
	room.enable_physics(root)
	var actor: Dictionary = room.actors[1]
	var failed := false
	for start: Vector3 in [Vector3(19,0,5),Arena.Layout.stairs[1][0].lerp(Arena.Layout.stairs[1][1],0.5),Vector3(19,9,5)]:
		actor.p = start
		actor.v = 0.0
		actor.stance = 0
		actor.hp = 100
		actor.recover = 0
		actor.down = 0
		actor.drift = Vector2.ZERO
		actor.planar = Vector2.ZERO
		if start.y < 6:
			room.damage(1,1,7,Vector3(0.7,1.1,0.2),48)
		else:
			while actor.down==0 and room.tick<1600:
				room.advance()
				await physics_frame
		var last := Vector3.ZERO
		for i in 550:
			room.tick += 1
			room.body_world.step(room.actors,room.tick)
			if not actor.down:
				break
			var assembly: Node3D = room.body_world.ragdolls[1][0]
			last = assembly.get_child(0).global_position
			if i%3==0:
				client.receive_snapshot(room.snapshot(),0,0)
				var pose: Dictionary = client.frames.back().actors[1]
				client.view.render_soldier(1,pose,pose.p,0.0,0.05,false)
				var rendered: Node3D = client.view.ragdolls[1][0].get_child(0)
				if last.distance_to(rendered.global_position)>0.26:
					failed = true
				for bone in 10:
					var at: Vector3 = assembly.get_child(bone).global_position
					if not room.actor_hit(100,at-Vector3.RIGHT*0.25,at+Vector3.RIGHT*0.25)[0]:
						failed = true
			await physics_frame
		print("start ",start," hp ",actor.hp," rest ",actor.quiet_ticks," torso ",last," feet ",actor.p," recovering ",actor.recover)
		if actor.down or actor.recover==0 or last.slide(Vector3.UP).distance_to(actor.p.slide(Vector3.UP))>0.5 or (start.y>6 and actor.hp==100):
			failed = true
		client.view.remove_ragdoll(1)
		room.body_world.remove_ragdoll(1)
		await physics_frame
	var bot_id := room.find_bot(1-actor.team)
	var bot: Dictionary = room.actors[bot_id]
	# The top landing opens over the bottom of the inner flight.
	bot.p = Vector3(2.2,6.0,-7.42)
	bot.stance = 0
	bot.hp = 100
	bot.down = 0
	bot.recover = 0
	room.damage(bot_id,1,7,Vector3(0,0.2,0.36),55)
	var interrupted := false
	for i in 520:
		await physics_frame
		room.tick += 1
		room.body_world.step(room.actors,room.tick)
		if bot.recover:
			break
		if not interrupted and bot.quiet_ticks>30:
			var part: Node3D = room.body_world.ragdolls[bot_id][0].get_child(5)
			var at := part.global_position
			var contact := room.actor_hit(1,at-Vector3.RIGHT*0.20,at+Vector3.RIGHT*0.20)
			if contact[0]!=bot_id:
				failed = true
				break
			room.projectile_damage(bot_id,1,0,10,false,Vector3.RIGHT,contact[1],contact[3],contact[4])
			interrupted = bot.quiet_ticks==0 and bot.hp==83
	print("bot 6m -> ",bot.p," recovery ",bot.recover," reset by hit ",interrupted)
	if not interrupted or bot.recover==0 or bot.p.y>4.5:
		failed = true
	print("FAIL" if failed else "PASS server body, client bones, hits, stair recovery and fall damage")
	quit(1 if failed else 0)
