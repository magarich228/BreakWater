extends SceneTree

const Client = preload("res://src/client/game_client.gd")
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena

func _initialize():
	run.call_deferred()

func run():
	var client := Client.new()
	root.add_child(client)
	client.set_process(false)
	client.set_physics_process(false)
	var view = client.view
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		root.size = Vector2i(960,540)
		await capture("lobby")
		view.settings_panel.show()
		await capture("settings")
		view.settings_panel.hide()
		root.size = Vector2i(800,600)
		await capture("lobby-4x3")
	assert(view.menu.get_rect().end.x <= view.menu.get_viewport_rect().size.x + 1)
	assert(view.menu.get_rect().end.y <= view.menu.get_viewport_rect().size.y + 1)
	assert(view.selected_loadout()[3] == Room.Equipment.AMMO_PACK)
	assert(Room.Equipment.SLOTS[3].back() == Room.Equipment.LAUNCHER)
	var preferences = Client.Preferences
	var previous_key: int = preferences.bindings.jump
	preferences.bind("jump", KEY_K)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	key.pressed = true
	assert(preferences.event_for(key,"jump"))
	key.physical_keycode = KEY_SPACE
	assert(not preferences.event_for(key,"jump"))
	preferences.bind("jump",previous_key)
	view.pause_panel.show()
	view.settings_panel.show()
	assert(view.settings_panel.visible)
	view.settings_panel.hide()
	view.pause_panel.hide()
	for rate in [30,60,144]:
		var soldier: Node3D = view.new_soldier(0)
		var motion = soldier.get_meta("motion")
		var rig := soldier.get_node("Rig") as Node3D
		var falling := {p=Vector3(19,5,5),v=-7.0,mount=0,stance=0,planar=Vector2.ZERO,lean=0.0,air_tuck=false,sprint=false}
		for i in rate:
			motion.update(rig,falling,1.0/rate)
			assert(absf(rig.rotation.z) <= 0.076)
		falling.p.y = 0.0
		falling.v = 0.0
		for i in ceili(rate*0.25):
			motion.update(rig,falling,1.0/rate)
		assert(absf(rig.rotation.z) < 0.005)
		falling.lean = 1.0
		for i in rate:
			motion.update(rig,falling,1.0/rate)
		assert(rig.rotation.z < -0.19)
		soldier.free()
	print("PASS lobby bounds, equipment and landing at 30, 60 and 144 FPS")
	if not "--render-load" in OS.get_cmdline_user_args():
		quit()
		return
	root.size = Vector2i(1280,720)
	var selected := Arena.DISTRICT if "--district" in OS.get_cmdline_user_args() else 1
	client._on_room_reply("TEST1",1,"",15,selected)
	var room := Room.new(32,3,15,selected)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,1,3,19])
	view.camera.position = Vector3(3, Arena.ground(3,20)+3.0, 20)
	view.camera.look_at(Vector3(0, Arena.ground(0,-16)+0.75,-16))
	for id: int in room.actors:
		var i := posmod(id,32)
		var x := float(i%8-4)*3
		var z := float(i/8)*-6
		room.actors[id].p = Vector3(x,Arena.ground(x,z),z)
		room.actors[id].yaw = PI
		room.actors[id].hp = 100
	room.tick+=1
	client.receive_snapshot(room.snapshot(),0,0)
	var actors: Dictionary = client.frames.back().actors
	for phase in ["idle","fire","hits"]:
		var samples := PackedFloat64Array()
		for i in 200:
			await process_frame
			var dt := root.get_process_delta_time()
			for id in actors:
				var a: Dictionary = actors[id]
				view.render_soldier(id,a,a.p,a.yaw,dt)
				if phase=="hits" and i%5==0 and id==1:
					view.projectile_impact(i,1,view.camera.position-view.camera.basis.z*1.6,Vector3.BACK)
				if phase!="idle" and posmod(i+int(id),11)==0:
					var from: Vector3 = a.p + Vector3.UP*1.35
					view.projectile_fired(i*100+id,id,false,a.weapon,from,Vector3.BACK*130.0,0.02,0)
					view.projectile_impact(i*100+id-100,0,from+Vector3.BACK*4,Vector3.BACK)
			view.animate_projectiles(dt)
			for index in range(view.effects.size()-1,-1,-1):
				view.effects[index][1] -= dt
				if view.effects[index][1] <= 0:
					view.effects[index][0].queue_free()
					view.effects.remove_at(index)
			if i>39:
				samples.append(dt*1000)
		samples.sort()
		print(Arena.MAP_NAMES[selected]," 32 actors ",phase," p50/p95/p99 ms ",samples[80]," / ",samples[151]," / ",samples[158])
	client.queue_free()
	await process_frame
	await process_frame
	quit()

func capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("res://dist/"+label+".png")
