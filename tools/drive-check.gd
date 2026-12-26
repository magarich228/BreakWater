extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Client = preload("res://src/client/game_client.gd")
const V = Room.Vehicle
func _initialize():
	run.call_deferred()

func run():
	var room := Room.new(2)
	for id in [1,2]:
		room.join(id)
		room.deploy(id,room.actors[id].life,[0,1,3,19])
	var q := V.make(1,Vector3(19,0.53,9),0)
	for i in 60:
		V.step(q,1)
	print("speed ",q.speed," p ",q.p)
	assert(q.speed>7 and absf(q.roll)<0.02)
	q.driver = 1
	room.actors[1].mount = 1
	room.actors[1].seat = 0
	room.actors[2].p = q.p + Vector3(0,-0.53,-1.2)
	room.vehicles[1] = q
	room.update_vehicles()
	var target: Dictionary = room.actors[2]
	print("ram ",target.hp," down ",target.down)
	assert(target.hp<100 and target.down>0 and room.actors[1].hp==100)
	var hp: int = target.hp
	room.update_vehicles()
	assert(target.hp==hp)
	var client := Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	var view = client.view
	for weapon in [Room.Equipment.USP,Room.Equipment.M4,Room.Equipment.UMP,Room.Equipment.DEAGLE]:
		var stream: AudioStreamWAV = view.gun_sounds[weapon]
		assert(stream.get_length() > 0.1)
		var data := stream.data
		var peak := 0
		for i in range(0,data.size(),2):
			peak = maxi(peak,absi(data.decode_s16(i)))
		print(Room.Equipment.NAMES[weapon]," duration ",stream.get_length()," peak ",peak)
		assert(peak>1000 and peak<32767)
	client._on_room_reply("DRIVE",1,"",15,0)
	for steer in [-1,0,1]:
		q.steer = steer
		view.render_vehicles({},room.vehicles,{},1,0.016)
		var model: Node3D = view.render_soldier(1,room.actors[1],q.p,q.yaw,0.016)
		var quad: Node3D = view.quad_models[1]
		var hip := quad.to_local(model.get_node("Rig/LegLeft").global_position)
		print("hip ",hip)
		assert(absf(hip.z+0.08)<0.07 and absf(hip.y-0.48)<0.05)
		for s in [-1,1]:
			var arm: Node3D = model.get_node("Rig/ArmLeft/Forearm" if s<0 else "Rig/ArmRight/Forearm")
			var err := arm.to_global(arm.get_meta("wrist")).distance_to(quad.get_node("Handlebar").to_global(Vector3.RIGHT*s*0.35))
			print("wrist error ",err)
			assert(err<0.05)
	for i in 90:
		V.step(q,Room.Arena.JUMP)
	assert(absf(q.speed)<0.1)
	Room.Arena.select_map(1)
	for at in Room.Forest.atv_spawns:
		q = V.make(1,Vector3(at.x,V.ground_wheels(Vector3(at.x,0,at.y),0),at.y),0)
		for i in 300:
			V.step(q,1 if i<100 else 5)
			assert(q.p.is_finite() and q.p.y >= Room.Arena.ground(q.p.x,q.p.z)-0.25)
	print("PASS throttle, brake, riders, collision, forest tracks")
	quit()
