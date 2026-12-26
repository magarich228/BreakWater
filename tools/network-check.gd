extends SceneTree

const Host = preload("res://src/server/game_server.gd")
const Client = preload("res://src/client/game_client.gd")
const Arena = Host.Arena

func _initialize():
	run.call_deferred()

func session(label_name: String, participant: Node):
	var branch := Node.new()
	branch.name = label_name
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(),branch.get_path())
	participant.name = "Session"
	branch.add_child(participant)
	return participant

func until(test: Callable, stage: String):
	var start := Time.get_ticks_msec()
	while not test.call():
		if Time.get_ticks_msec()-start>12000:
			push_error(stage+" timed out")
			quit(1)
			await process_frame
		await process_frame

func send_shot(client: Node, room: RefCounted, id: int, stamp: int) -> void:
	var shooter: Dictionary = room.actors[id]
	shooter.cooldown = 0
	shooter.equip_until = 0
	shooter.raise_ticks = 0
	shooter.fire_held = false
	shooter.reload = 0
	shooter.kick = Vector2.ZERO
	shooter.pressure = 0.0
	shooter.weapon = Host.Equipment.GLOCK
	var packet := StreamPeerBuffer.new()
	packet.put_u32(shooter.ack + 1)
	packet.put_u16(Arena.SIDEARM | Arena.FIRE | Arena.AIM)
	packet.put_16(0)
	packet.put_16(Host.Equipment.encode_pitch(-0.15,false))
	packet.put_u32(stamp)
	client.receive_input.rpc_id(1, client.generation, packet.data_array)

func moving_target(first: Node, second: Node, room: RefCounted, shooter_id: int) -> void:
	first.set_physics_process(false)
	second.set_physics_process(false)
	var target_id: int = second.multiplayer.get_unique_id()
	var target: Dictionary = room.actors[target_id]
	var shooter: Dictionary = room.actors[shooter_id]
	shooter.inbox.clear()
	target.inbox.clear()
	shooter.p = Vector3(19,0,9)
	target.p = Vector3(19,0,4)
	var mark: int = room.tick
	await until(func():return first.frames.back().tick >= mark + 4,"stationary snapshots")
	var observed: Dictionary = first.frames.back()
	var seen_tick: int = observed.tick
	assert(Vector3(observed.actors[target_id].p).distance_to(target.p) < 0.1)
	for index in 3:
		await physics_frame
	for index in 5:
		target.p.x = 19.0 + (index + 1) * 0.34
		await physics_frame
	var hp: int = target.hp
	send_shot(first,room,shooter_id,seen_tick * room.HitHistory.UNITS_PER_TICK)
	await until(func(): return target.hp < hp,"rewound shot on moving target")
	assert(target.hp < hp)
	await until(func():return first.view.hit_left > 0.0,"confirmed hit marker")
	print("PASS delayed ENet shot on moving target, ",hp-target.hp," HP, command age ",room.tick-seen_tick," ticks")
	first.set_physics_process(true)
	second.set_physics_process(true)

func run():
	var host: Node = session("LocalServer",Host.new())
	var first: Node = session("First",Client.new())
	var second: Node = session("Second",Client.new())
	var port: int = host.multiplayer.multiplayer_peer.host.get_local_port()
	for client in [first,second]:
		client.connect_to_server("127.0.0.1",port)
	await until(func():return first.connected and second.connected,"connection")
	for map in 3:
		first.room_request.rpc_id(1,1,"",3,1,15,Arena.LOBBY_PROTOCOL+map)
		await until(func(): return not first.local.is_empty(),"create room")
		second.room_request.rpc_id(1,2,first.room_code,0,1,15,Arena.LOBBY_PROTOCOL+map)
		await until(func(): return not second.local.is_empty(),"join")
		for client in [first,second]:
			client.deploy_request.rpc_id(1,client.generation,client.local.life,[0,1,3,2],0 if client==first else 1,-1)
		await until(func():return first.local.hp>0 and second.local.hp>0,"spawn")
		var room: RefCounted = host.rooms[first.room_code]
		var id: int = first.multiplayer.get_unique_id()
		if map == 0:
			var falling: Dictionary = room.actors[id]
			falling.p = Vector3(19,2.4,5)
			falling.v = -5.0
			await until(func():return second.frames.back().actors[id].v < -4.5,"remote fall")
			var peak_roll := 0.0
			while second.frames.back().actors[id].v < -0.1:
				var model: Node3D = second.view.models[id]
				peak_roll = maxf(peak_roll,absf(model.get_node("Rig").rotation.z))
				await process_frame
			assert(peak_roll < 0.10)
			await create_timer(0.3).timeout
			assert(absf(second.view.models[id].get_node("Rig").rotation.z) < 0.02)
			print("PASS remote landing without leaning, peak roll ",peak_roll)
			await moving_target(first,second,room,id)
		room.damage(id,id,5,Vector3(1,2,0),45)
		await until(func():return first.local.has("bones") and second.frames.back().actors[id].has("bones"),"ragdoll")
		await until(func():return first.local.recover>0,"recovery")
		print("PASS two ENet clients on ",Arena.MAP_NAMES[map]," tick ",room.tick," bytes ",room.snapshot().size())
		for client in [first,second]:
			client.room_request.rpc_id(1,0,"",0,0,0,0)
		await until(func():return first.room_code.is_empty() and second.room_code.is_empty(),"leave")
		await create_timer(0.35).timeout
	for participant in [first,second,host]:
		participant.multiplayer.multiplayer_peer.close()
	quit()
