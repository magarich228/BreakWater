extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Gear = Room.Equipment
const Audio = preload("res://src/client/effects/weapon_audio.gd")
const Armory = preload("res://src/client/entities/armory.gd")
const A = Room.Arena

func _initialize():
	for test in [[Gear.TEC9,18,36],[Gear.P90,50,21],[Gear.MAC10,30,22.5]]:
		var weapon: int = test[0]
		var capacity: int = test[1]
		var sum := 0
		for i in 30:
			sum += Gear.fire_interval(weapon,false,i)
		assert(is_equal_approx(sum/6.0,float(test[2])))
		var mount := Node3D.new()
		root.add_child(mount)
		var model := Armory.build(null,mount,weapon)
		if weapon == Gear.TEC9:
			check_tec9_sight(model)
		var mag := model.get_node("ReloadPart") as Node3D
		var seated := mag.position
		Armory.pose_reload(model,weapon,0.48)
		assert(mag.position.distance_squared_to(seated)>0.015)
		assert((mag.position.y>seated.y)==(weapon==Gear.P90))
		Armory.pose_reload(model,weapon,1.0)
		assert(mag.position.distance_squared_to(seated)<0.0001)
		mount.free()
		var wave := Audio.compact_report(weapon,0)
		assert(wave.data!=Audio.compact_report(weapon,1).data and wave.data!=Audio.compact_report(weapon,0,true).data)
		var peak := 0
		for i in range(0,wave.data.size(),2):
			peak = maxi(peak,absi(wave.data.decode_s16(i)))
		assert(peak>9000 and peak<32000)
		var room := Room.new(1)
		room.join(1)
		var kit := [0,weapon,3,19] if weapon==Gear.TEC9 else [weapon,1,3,19]
		room.deploy(1,room.actors[1].life,kit)
		var actor: Dictionary = room.actors[1]
		var slot := A.SIDEARM if weapon==Gear.TEC9 else 0
		for i in 285:
			room.tick += 1
			room.step_actor(1,actor,[slot|A.FIRE,0.0,0.0])
		assert(actor.weapon==weapon)
		var remaining: int = actor.magazines[weapon]
		assert(remaining==capacity-1 if weapon==Gear.TEC9 else remaining<capacity-9)
		room.step_actor(1,actor,[slot|A.RELOAD,0.0,0.0])
		assert(actor.reload>room.tick)
		for i in Gear.RELOAD[weapon]+2:
			room.tick += 1
			room.step_actor(1,actor,[slot,0.0,0.0])
		assert(actor.magazines[weapon]==capacity)
		print("PASS ",Gear.NAMES[weapon]," loadout, tick cadence, held trigger, reload, magazine animation and SFX variants")
		if weapon == Gear.TEC9:
			check_tec9_shot_center(room, actor)
	var walking := func(w): return Gear.spread(w,false,0,4.0,false,Vector2.ZERO)
	assert(walking.call(Gear.TEC9)<walking.call(Gear.GLOCK))
	assert(Gear.damage_falloff(Gear.MAC10,45)<Gear.damage_falloff(Gear.P90,45))
	quit()

func check_tec9_sight(model: Node3D) -> void:
	var point := Armory.aim_point(model, Gear.TEC9)
	for piece in ["FrontSight", "RearSightLeft", "RearSightRight"]:
		var post: MeshInstance3D = model.get_node(piece)
		var top := (post.transform * post.mesh.get_aabb()).end.y
		assert(is_equal_approx(top * model.scale.y, point.y), piece)
	assert(is_zero_approx(point.x))
	print("PASS Tec-9 front and rear sights line up with the ADS axis")

func check_tec9_shot_center(room: Room, actor: Dictionary) -> void:
	actor.yaw = 0.6
	actor.pitch = 0.21
	actor.planar = Vector2.ZERO
	actor.v = 0.0
	var intended := A.direction(actor.yaw, actor.pitch)
	var mean := Vector3.ZERO
	for sequence in range(128):
		actor.ack = sequence + 1
		actor.shots_fired = 0
		actor.kick = Vector2.ZERO
		actor.pressure = 0.0
		room.shoot(1, actor, true)
		mean += Vector3(room.projectiles.pop_back().velocity).normalized()
	var error := mean.normalized().angle_to(intended)
	print("Tec-9 mean first-shot offset in radians: ", error)
	assert(error < 0.0013)
