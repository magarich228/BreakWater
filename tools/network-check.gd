extends SceneTree

const Host = preload("res://src/server/game_server.gd")
const Client = preload("res://src/client/game_client.gd")
const Arena = Host.Arena

var relay := PacketPeerUDP.new()
var queue := []
var client_port := 0
var host_port := 0
var latency := 0

func relay_frame() -> void:
	var now := Time.get_ticks_msec()
	while relay.get_available_packet_count():
		var packet := relay.get_packet()
		var source := relay.get_packet_port()
		if source != host_port:
			client_port = source
		queue.append([now+latency+randi_range(-8,8),client_port if source==host_port else host_port,packet])
	while not queue.is_empty() and queue.front()[0] <= now:
		var record: Array = queue.pop_front()
		relay.set_dest_address("127.0.0.1",record[1])
		relay.put_packet(record[2])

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
	for index in (0 if latency else 3):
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

func compact_sync(first: Node, second: Node, room: RefCounted, id: int, weapon: int) -> void:
	first.set_physics_process(false)
	# Let input datagrams already in flight clear before injecting a command.
	await create_timer(0.13).timeout
	var actor: Dictionary = room.actors[id]
	var sidearm := weapon == Host.Equipment.TEC9
	actor.loadout = [0,weapon,3,19] if sidearm else [weapon,1,3,19]
	actor.weapon = weapon
	actor.magazines[weapon] = Host.Equipment.CAPACITY[weapon]
	actor.cooldown = 0
	actor.equip_until = 0
	actor.raise_ticks = 0
	actor.fire_held = false
	actor.inbox.clear()
	var packet := StreamPeerBuffer.new()
	packet.put_u32(actor.ack+1)
	packet.put_u16(Arena.FIRE | (Arena.SIDEARM if sidearm else 0))
	packet.put_16(0)
	packet.put_16(0)
	packet.put_u32(0)
	first.receive_input.rpc_id(1,first.generation,packet.data_array)
	await until(func():return second.frames.back().actors[id].weapon==weapon and first.local.ammo<Host.Equipment.CAPACITY[weapon],"compact weapon replication")
	assert(actor.magazines[weapon]==Host.Equipment.CAPACITY[weapon]-1)
	assert(second.view.service_shots[weapon].size()==3)
	print("PASS ENet equip, fire command and replicated weapon id ",Host.Equipment.NAMES[weapon])
	first.set_physics_process(true)

func knife_sync(first: Node, second: Node, room: RefCounted, id: int) -> void:
	first.set_physics_process(false)
	second.set_physics_process(false)
	await create_timer(0.13).timeout
	var target_id: int = second.multiplayer.get_unique_id()
	var target: Dictionary = room.actors[target_id]
	var attacker: Dictionary = room.actors[id]
	attacker.p = Vector3(19, 0, 9)
	attacker.v = 0.0
	target.p = Vector3(19, 0, 7.72)
	target.v = 0.0
	target.drift = Vector2.ZERO
	target.planar = Vector2.ZERO
	target.yaw = 0.0
	target.down = 0
	target.recover = 0
	target.stance = 0
	target.hp = 100
	send_knife(first, attacker.ack + 1, 0)
	await until(func():return first.local.weapon == Host.Equipment.KNIFE and first.local.equip_remaining <= 0,"knife equipped over ENet")
	send_knife(first, attacker.ack + 1, Arena.AIM)
	await until(func():return target.hp == 0 and second.local.hp == 0,"knife backstab replicated")
	assert(second.frames.back().actors[id].weapon == Host.Equipment.KNIFE)
	assert(first.view.blood.drops.size() > 0)
	print("PASS ENet knife slot, heavy backstab, remote weapon and blood effect")
	first.command_id = maxi(first.command_id, attacker.ack)
	first.set_physics_process(true)
	second.set_physics_process(true)

func send_knife(client: Node, sequence: int, keys: int) -> void:
	var packet := StreamPeerBuffer.new()
	packet.put_u32(sequence)
	packet.put_u16(keys)
	packet.put_16(0)
	packet.put_16(0)
	packet.put_u32(Host.MatchRoom.Knife.INPUT_STAMP_BIT)
	client.receive_input.rpc_id(1, client.generation, packet.data_array)

func vehicle_sync(first: Node, second: Node, room: RefCounted, id: int) -> void:
	var vehicle := Host.MatchRoom.Vehicle
	var quad: Dictionary = room.vehicles[1]
	var player: Dictionary = room.actors[id]
	var origin: Vector3 = quad.p
	player.p = origin + vehicle.orientation(quad).x * 1.65
	player.p.y = Arena.ground(player.p.x, player.p.z)
	player.v = 0.0
	player.last_interact = room.tick - 30
	await until(func():return first.local.p.distance_to(player.p) < 0.4,"quad side position")
	var aim := origin + Vector3.UP * 0.19 - Arena.sight_position(player, 0.0)
	var look := Vector2(atan2(-aim.x, -aim.z), asin(aim.normalized().y))
	first.interact_request.rpc_id(1, first.generation, look)
	await until(func():return first.local.mount == 1 and second.frames.back().actors[id].mount == 1,"quad side boarding")
	assert(not first.local_quad.is_empty())
	await drive_forward(first, quad.yaw)
	await until(func():return quad.p.distance_to(origin) > 2.5,"quad moving on server")
	await until(func():return second.frames.back().quads[1].p.distance_to(origin) > 2.3,"quad movement replication")
	assert(first.local_quad.p.distance_to(quad.p) < 1.2)
	player.last_interact = room.tick - 16
	first.interact_request.rpc_id(1, first.generation, look)
	await until(func():return first.local.mount == 0,"quad dismount")
	assert(not vehicle.blocks_walker(quad, player.p, Arena.STANDING_HEIGHT))
	print("PASS ENet quad side boarding, driving prediction, remote movement and dismount")

func drive_forward(client: Node, heading: float) -> void:
	client.set_physics_process(false)
	for i in 46:
		await physics_frame
		client.previous_prediction = client.local.p
		client.previous_quad = client.local_quad.duplicate()
		client.simulate_input(1, heading)
		client.command_id += 1
		client.pending.append([client.command_id,1,heading,0.0,false,0,[]])
		var packet := StreamPeerBuffer.new()
		for index in range(maxi(0, client.pending.size() - 6), client.pending.size()):
			var command: Array = client.pending[index]
			packet.put_u32(command[0])
			packet.put_u16(command[1])
			packet.put_16(roundi(wrapf(command[2], -PI, PI) * 32767 / PI))
			packet.put_16(0)
			packet.put_u32(0)
		client.receive_input.rpc_id(1,client.generation,packet.data_array)

func run():
	var host: Node = session("LocalServer",Host.new())
	var first: Node = session("First",Client.new())
	var second: Node = session("Second",Client.new())
	var port: int = host.multiplayer.multiplayer_peer.host.get_local_port()
	host_port = port
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--delay="):
			latency = int(arg.get_slice("=",1))
	if latency:
		var result := relay.bind(0,"127.0.0.1")
		assert(result == OK)
		process_frame.connect(relay_frame)
		print("Testing ENet RTT ",2*latency," ms with ±8 ms jitter each way")
	first.connect_to_server("127.0.0.1",relay.get_local_port() if latency else port)
	second.connect_to_server("127.0.0.1",port)
	await until(func():return first.connected and second.connected,"connection")
	for map in Arena.MAP_NAMES.size():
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
			if latency:
				var previous: float = first.interpolation_tick
				var starved := 0
				for i in 120:
					await physics_frame
					assert(first.interpolation_tick >= previous)
					if first.interpolation_tick == first.frames.back().tick:
						starved += 1
					previous = first.interpolation_tick
				print("Interpolation underruns ",starved," / 120, buffer ",first.buffer_ticks)
				assert(starved < 12)
			await moving_target(first,second,room,id)
			if latency:
				quit()
				return
		if map < 3:
			await compact_sync(first,second,room,id,[Host.Equipment.TEC9,Host.Equipment.P90,Host.Equipment.MAC10][map])
		if map == 0:
			await knife_sync(first,second,room,id)
		if map == 1:
			await vehicle_sync(first,second,room,id)
			first.set_physics_process(true)
		if map == Arena.DISTRICT:
			assert(first.view.flags.size()==8)
			first.view.show_elimination([id,2,"Игрок","Бот",0,true,Vector3.ZERO,0,1],id)
			var line: Node = first.view.feed_entries.back()[0]
			assert(line.get_child(1).get_theme_color("font_color")!=line.get_child(3).get_theme_color("font_color"))
			var pane: AABB = Arena.District.panes[0]
			room.break_glass(pane.get_center()-Vector3.RIGHT,pane.get_center()+Vector3.RIGHT,0.07)
			await until(func():return not second.view.map_root.get_node("Glass").get_child(0).visible,"broken glass")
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
