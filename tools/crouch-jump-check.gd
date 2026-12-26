extends SceneTree
const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena
const Nav = Room.Navigation

func _initialize():
	for map in Arena.MAP_NAMES.size():
		var room := Room.new(2,3,15,map)
		room.join(1)
		var actor: Dictionary = room.actors[-1]
		for sill in [0.56,0.70]:
			test_opening(room,actor,sill,map%2==0)
		Nav.walking_graph()
		var routes: Dictionary = Nav.jump_links.get(map,{})
		print(Arena.MAP_NAMES[map]," jump destinations after graph build ",routes.size())
	print("PASS crouch jumping across two opening sizes and both axes on all four maps")
	quit()

func test_opening(room: RefCounted, actor: Dictionary, sill: float, across_x: bool) -> void:
	var start := Vector3(-2,24,0) if across_x else Vector3(0,24,-2)
	var finish := Vector3(2,24,0) if across_x else Vector3(0,24,2)
	var floor_box := AABB(Vector3(-3,23.8,-3),Vector3(6,0.2,6))
	var width := 0.26 if sill<0.6 else 0.48
	var bottom := AABB(Vector3(-width/2,24,-1),Vector3(width,sill,2))
	var top := AABB(Vector3(-width/2,24+sill+1.42,-1),Vector3(width,2,2))
	if not across_x:
		bottom = AABB(Vector3(-1,24,-width/2),Vector3(2,sill,width))
		top = AABB(Vector3(-1,24+sill+1.42,-width/2),Vector3(2,2,width))
	var map: int = room.map_id
	var old_grid: Dictionary = Arena.Maps.grids[map]
	var district_cells := Arena.District.cells
	var padded := Arena.District.padded
	var rays := Arena.District.ray_cells
	var links: Dictionary = Nav.jump_links.get(map,{})
	if map==Arena.DISTRICT:
		Arena.District.cells = district_cells.duplicate(true)
		Arena.District.padded = padded.duplicate(true)
		Arena.District.ray_cells = rays.duplicate(true)
		for box in [floor_box,bottom,top]:
			Arena.District.index_box(box)
	else:
		Arena.Maps.grids[map] = old_grid.duplicate(true)
		for box in [floor_box,bottom,top]:
			Arena.Forest.index_box(Arena.Maps.grids[map],box)
	Nav.jump_links[map] = {}
	var graph := AStar3D.new()
	graph.add_point(0,start)
	graph.add_point(1,finish)
	Nav.connect_jump(graph,0,1)
	assert(graph.get_point_path(0,1).size()==2)
	var launch: Vector3 = Nav.jump_links[map][finish][0][1]
	var yaw := -PI/2 if across_x else PI
	assert(Nav.simulate_jump(launch,finish,yaw,false)==0)
	assert(Nav.simulate_jump(launch,finish,yaw)>0)
	actor.bot_ready_at = 0
	actor.loadout = [0,1,3,19]
	actor.weapon = 0
	actor.vault_end = 0
	actor.p = start
	actor.v = 0.0
	actor.planar = Vector2.ZERO
	actor.drift = Vector2.ZERO
	actor.nav_goal = 44
	actor.nav_point = finish
	actor.nav_check = room.tick+200
	actor.path = graph.get_point_path(0,1)
	for i in 150:
		room.tick+=1
		var cmd: Array
		if room.tick<actor.get("vault_end",0):
			cmd = room.input_for(-1,actor)
		else:
			cmd = room.bot_walk(actor,finish,44,false)
		room.step_actor(-1,actor,cmd)
		if actor.p.distance_to(finish)<0.6:
			break
	print(Arena.MAP_NAMES[map]," sill ",sill," bot ",actor.p," launch ",launch)
	assert(actor.p.distance_to(finish)<0.6)
	Arena.Maps.grids[map] = old_grid
	Arena.District.cells = district_cells
	Arena.District.padded = padded
	Arena.District.ray_cells = rays
	Nav.jump_links[map] = links
