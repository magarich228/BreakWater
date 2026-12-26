extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena

func _initialize():
	call_deferred("run")

func run():
	for map_id in Arena.MAP_NAMES.size():
		seed(673)
		var room := Room.new(32, 3, 15, map_id, 2)
		room.join(1)
		room.deploy(1, room.actors[1].life, [0,1,3,2])
		var samples := PackedInt64Array()
		var flight_samples := PackedInt64Array()
		for tick in 360:
			room.tick += 1
			var start := Time.get_ticks_usec()
			for id in room.actors:
				var actor: Dictionary = room.actors[id]
				if actor.hp > 0 and posmod(tick+id,9)==0:
					room.shoot(id,actor,false)
			var flight_start := Time.get_ticks_usec()
			room.update_projectiles()
			if tick >= 20:
				flight_samples.append(Time.get_ticks_usec()-flight_start)
			if tick % 3 == 0:
				room.snapshot()
			if tick >= 20:
				samples.append(Time.get_ticks_usec()-start)
		var cells := room.projectile_index()
		for probe in 192:
			var id: int = room.actors.keys()[probe % room.actors.size()]
			var actor: Dictionary = room.actors[id]
			var from: Vector3 = actor.p + Vector3.UP * 1.2 + Vector3(randf_range(-6,6),0,randf_range(-6,6))
			var to: Vector3 = actor.p + Vector3.UP * randf_range(0.0,1.8)
			for corpse in [false,true]:
				var expected := room.actor_hit(0,from,to,0.0,corpse)
				var candidates := room.projectile_targets(cells,from,to)
				var filtered := room.actor_hit(0,from,to,0.0,corpse,candidates)
				if expected != filtered:
					push_error("Projectile index changed a hit on map %d" % map_id)
					quit(1)
					return
		samples.sort()
		flight_samples.sort()
		print("Flight p95 ",flight_samples[322])
		print(Arena.MAP_NAMES[map_id], " shooting tick p50/p95/p99 µs ",samples[170], " / ",samples[322], " / ",samples[336])
	if "--full-round" in OS.get_cmdline_user_args():
		await full_rounds()
	quit()

func full_rounds() -> void:
	for map_id in Arena.MAP_NAMES.size():
		seed(673)
		var room := Room.new(32,3,15,map_id,2)
		room.join(1)
		room.deploy(1,room.actors[1].life,[0,1,3,19])
		room.enable_physics(root)
		var samples := PackedInt64Array()
		for tick in 610:
			await physics_frame
			var start := Time.get_ticks_usec()
			room.advance()
			if tick % 3 == 0:
				room.snapshot()
			if tick >= 90:
				samples.append(Time.get_ticks_usec()-start)
		samples.sort()
		print(Arena.MAP_NAMES[map_id]," live 32 p50/p95/p99 µs ",samples[260]," / ",samples[493]," / ",samples[514]," shot/effect events ",room.shot_id)
		room.body_world.get_parent().queue_free()
