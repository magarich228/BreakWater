extends SceneTree
const Room=preload("res://src/server/match_room.gd")
const Client=preload("res://src/client/game_client.gd")
const Arena=Room.Arena

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	seed(17)
	var client:=Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	client.set_process_input(false)
	client.set_process_unhandled_input(false)
	client._on_room_reply("TEST1",1,"",15,0)
	var view=client.view
	view.menu.hide()
	var r=Room.new(2)
	r.enable_physics(root)
	r.join(1)
	r.deploy(1,r.actors[1].life,[0,10,3,2])
	var a=r.actors[1]
	a.hp=180 # Extra health to measure recovery from a now lethal direct blast.
	a.p=Vector3(19,Arena.ground(19,5),5)
	var center: Vector3=a.p
	for i in 12:
		Arena.move(a,Arena.JUMP if i==0 else 0,0.)
		view.render_soldier(1,net(r,client),a.p,0.,Arena.TICK,false)
	r.explode({p=center,owner=1,weapon=3})
	var killed:bool=a.hp==0
	r.body_world.step(r.actors,r.tick)
	var snapshot:=net(r,client)
	if not snapshot.has("blast_origin"):
		quit(1)
		return
	view.render_soldier(1,snapshot,snapshot.p,0.,Arena.TICK,false)
	var assembly:Node3D=r.body_world.ragdolls[1][0]
	var core=assembly.get_child(0)
	var head=assembly.get_child(1)
	var foot=assembly.get_child(8)
	print("wave ticks foot ",foot.wave_delay," head ",head.wave_delay," torso ",core.wave_delay," survived ",not killed)
	if foot.wave_delay < 0 or foot.wave_delay >= head.wave_delay:
		quit(1)
		return
	var highest=0.
	var tilt=0.
	var step=0.
	var max_fold=0.
	var last=core.global_position
	var landing=-1
	var rest=-1
	var started_recover=false
	var accepted := Vector3.INF
	var first_contact := Vector3.INF
	var contact_rotation := Quaternion.IDENTITY
	var ground_rotation := 0.0
	var roll_distance := 0.0
	for i in 550:
		await physics_frame
		r.body_world.step(r.actors,r.tick)
		if a.recover:
			accepted=a.p
			started_recover=true
			break
		var pose:=net(r,client)
		view.render_soldier(1,pose,pose.p,0.,Arena.TICK,false)
		if not view.ragdolls.has(1): break
		var skin:Node3D=core.get_node("Skin")
		var rendered=skin.to_global(core.get_meta("center"))
		var floor_y=Arena.floor_height(rendered,rendered.y+0.03,.05)
		highest=maxf(highest,rendered.y-floor_y)
		if i > 24 and not first_contact.is_finite():
			for node in assembly.get_children():
				if node is RigidBody3D and node.get("touching_world"):
					first_contact = rendered
					contact_rotation = skin.global_basis.get_rotation_quaternion()
					break
		if first_contact.is_finite() and not accepted.is_finite():
			roll_distance = maxf(roll_distance, (rendered - first_contact).slide(Vector3.UP).length())
			ground_rotation = maxf(ground_rotation, contact_rotation.angle_to(skin.global_basis.get_rotation_quaternion()))
		if rendered.y-floor_y>0.66:
			tilt=maxf(tilt,rad_to_deg(skin.global_basis.y.normalized().angle_to(Vector3.UP)))
		max_fold=maxf(max_fold,rad_to_deg(foot.get_node("Skin").global_basis.y.normalized().angle_to(skin.global_basis.y.normalized())))
		step=maxf(step,last.distance_to(rendered))
		last=rendered
		if landing<0 and i>14 and r.body_world.ragdoll_at_rest(core): landing=i
		if rest<0 and a.quiet_ticks>0:
			rest=i
			if not r.body_world.ragdoll_at_rest(core) and not started_recover:
				quit(1)
				return
		if a.recover>0: started_recover=true

	print("Rest accepted ", accepted, ", get-up position ", a.p, ", movement on ground ", roll_distance, ", rotation ", rad_to_deg(ground_rotation))
	print("RESULT torso height ",highest," air tilt ",tilt," leg fold ",max_fold," max movement ",step," landing frame ",landing," rest ",rest," recovered ",started_recover)
	var passed := highest > 2.0 and tilt > 90.0 and max_fold > 35.0 and step < 0.30 and landing >= 0 and started_recover and accepted.is_finite() and accepted.distance_to(a.p) < 0.01 and roll_distance > 0.12 and ground_rotation > 0.30
	view.remove_ragdoll(1)
	await physics_frame
	for sound in view.find_children("*","AudioStreamPlayer3D",true,false):
		sound.stop()
	await create_timer(0.10).timeout
	client.queue_free()
	await process_frame
	await physics_frame
	quit(0 if passed else 1)

func net(room, client) -> Dictionary:
	room.tick+=1
	client.receive_snapshot(room.snapshot(),0,0)
	return client.frames.back().actors[1]
