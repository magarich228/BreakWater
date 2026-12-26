extends SceneTree

const Arena = preload("res://src/shared/arena.gd")
func _initialize():
	run.call_deferred()

func run():
	var view = preload("res://src/client/world.tscn").instantiate()
	root.add_child(view)
	view.menu.hide()
	view.weapon_model.hide()
	var soldier = view.new_soldier(1)
	soldier.get_meta("weapon").hide()
	for id in Arena.MAP_NAMES.size():
		view.load_map(id)
		view.overview()
		if id == Arena.DISTRICT:
			view.camera.position = Vector3(4,8,27)
			view.camera.look_at(Vector3(-3,6,-6))
		soldier.hide()
		await capture("map"+str(id))
		if id == Arena.DISTRICT:
			view.district_time(10800)
			await capture("winter-night")
	view.load_map(0)
	soldier.show()
	var actor := {p=Vector3(19,0,5),v=0.0,planar=Vector2.ZERO,stance=0,sprint=false,air_tuck=false,lean=0.0,mount=0,pitch=0.0,weapon=0,ammo=30,equip_remaining=0,reload=false,reload_remaining=0,cycle_remaining=0,shots_fired=0}
	soldier.position=Vector3(19,0,5)
	view.camera.position=Vector3(20,1.3,3.3)
	view.camera.look_at(Vector3(19,0.96,5))
	for i in 45:
		view.animate_soldier(soldier,actor,[],Arena.TICK,false)
	await capture("soldier")
	view.show_blast(Vector3(18,1,7),2)
	view.sync_zones({11:[Vector3(18,0.1,7),13,300]})
	view.blasts.back()[0].material_override.set_shader_parameter("progress",0.12)
	for i in 5:
		await process_frame
	await capture("pressure")
	view.zone_models[11].hide()
	view.blasts.back()[0].hide()
	soldier.get_meta("weapon").hide()
	for i in [96,60,30]:
		view.pose_get_up(soldier,i,0,0.016)
		await capture("rise"+str(i))
	quit()

func capture(label: String):
	await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	frame.resize(576,324)
	assert(frame.save_png("res://dist/"+label+".png")==OK)
