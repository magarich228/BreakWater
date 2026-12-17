extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const View = preload("res://src/client/presentation.gd")
const A = Room.Arena
const E = Room.Equipment
const Fields = Room.Fields

func _initialize():
	run.call_deferred()

func burn(speed: float) -> int:
	var room := Room.new(1)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,11,3,2])
	var player: Dictionary = room.actors[1]
	player.p = Vector3(19,0,5)
	room.detonate({weapon=E.MOLOTOV,id=1,owner=1,team=0,p=player.p+Vector3.UP*0.1})
	for i in 100:
		room.tick = i
		room.update_zones()
		room.update_burning()
	assert(player.hp==72)
	var before: int = player.hp
	player.p += Vector3.RIGHT*6
	player.planar = Vector2.RIGHT*speed
	for i in range(100,480):
		room.tick = i
		room.update_zones()
		room.update_burning()
	assert(player.burn_left==0)
	return before-player.hp

func shooting():
	var room := Room.new(1)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,11,3,2])
	var actor: Dictionary = room.actors[1]
	actor.weapon = E.REVOLVER
	actor.equip_until = 0
	actor.cooldown = 0
	for i in 12:
		room.tick += 1
		room.step_actor(1,actor,[A.SIDEARM|A.FIRE,0.0,0.0,false])
		assert(actor.shots_fired==int(i==11))
	for i in 30:
		room.tick += 1
		room.step_actor(1,actor,[A.SIDEARM,0.0,0.0,true])
	room.step_actor(1,actor,[A.SIDEARM|A.FIRE,0.0,0.0,true])
	assert(actor.shots_fired==2 and actor.cooldown-room.tick==24)
	for weapon in [E.DEAGLE,E.REVOLVER]:
		var kick := E.add_kick(Vector2.ZERO,weapon,1,true,0,0)
		var pressure := E.shot_pressure(0)
		var initial := E.spread(weapon,true,0,0,false,Vector2.ZERO)
		for i in E.fire_interval(weapon,false,0):
			kick = E.recover_kick(kick,weapon)
			pressure = E.recover_pressure(pressure,weapon)
		var follow := E.spread(weapon,true,0,0,false,kick,pressure)
		assert(follow>initial*2)
		print("spread ",E.NAMES[weapon]," ",initial," -> ",follow)

func slopes():
	A.select_map(1)
	var rejected := 0
	var max_angle := 0.0
	for x in range(-99,99,2):
		for z in range(-99,99,2):
			var start := Vector3(x+0.2,A.ground(x+0.2,z+0.2),z+0.2)
			var dx := (A.ground(start.x+0.1,start.z)-start.y)*10
			var dz := (A.ground(start.x,start.z+0.1)-start.y)*10
			var gradient := Vector3(dx,0,dz)
			var angle := rad_to_deg(atan(gradient.length()))
			max_angle = maxf(angle,max_angle)
			if angle>45.1:
				var next := start+gradient.normalized()*0.06
				assert(A.horizontal_step(start,next,true,1.76)==start)
				assert(A.horizontal_step(start,next,false,1.76)==start)
				rejected += 1
	for tree in A.Forest.trees:
		var at: Vector3 = tree[0].pose.origin
		assert(A.body_blocked(at,0.5))
	assert(rejected>0)
	print("PASS slopes rejected ",rejected," steepest sampled ",max_angle," trunks ",A.Forest.trees.size())

func run():
	var view := preload("res://src/client/world.tscn").instantiate() as View
	root.add_child(view)
	for slot in E.NAMES.size():
		var gun: Node3D = view.weapons[slot]
		var copy := view.build_carried_weapon(view,slot)
		for weapon in [gun,copy]:
			for phase in [0.0,0.5,1.0]:
				View.Armory.pose_reload(weapon,slot,phase)
				View.Armory.pose_action(weapon,slot,phase)
				View.Armory.pose_reload(weapon,slot,phase,true)
		copy.free()
	var model := view.new_soldier(1)
	for side in [-1,1]:
		for face in [true,false]:
			model.set_meta("recovery_face_up",face)
			model.set_meta("recovery_side",float(side))
			for i in 97:
				view.pose_get_up(model,96-i,0,A.TICK)
	for stance in 3:
		for speed in [0.0,4.0,6.0]:
			for i in 40:
				model.get_meta("motion").update(model.get_node("Rig"),{p=Vector3(19,1,5),v=-7 if i>30 else 0,planar=Vector2(speed,0),mount=0,sprint=speed>5,stance=stance,lean=0,air_tuck=false},A.TICK,false)
	print("PASS weapon and infantry animations")
	var idle := burn(0)
	var running := burn(A.SPRINT_SPEED)
	print("burn damage after exit ",idle," / ",running)
	assert(idle==60 and running==40)
	shooting()
	var impact := Vector3(0,2.52,0)
	var points := Fields.samples(impact,false)
	assert(points[0].y<0.25 and points.has(impact))
	var start: Vector3 = A.Layout.stairs[1][0].lerp(A.Layout.stairs[1][1],0.5)
	var stair := Fields.samples(start+Vector3.UP*0.24,false)
	var low := INF
	var high := -INF
	for pt in stair:
		low = minf(low,pt.y)
		high = maxf(high,pt.y)
	print("stair flames ",low," to ",high)
	assert(high-low>1)
	view.sync_zones({1:[impact,E.MOLOTOV,400],2:[start,E.SMOKE,400]})
	view.show_blast(impact,E.LAUNCHER,Vector3.DOWN)
	view.show_blast(start,E.FRAG)
	await process_frame
	view.sync_zones({})
	slopes()
	print("PASS fields and scene checks")
	quit()
