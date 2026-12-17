extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const Arena = Room.Arena

func _initialize():
	run.call_deferred()

func run():
	seed(277)
	var room := Room.new(32,3,15,1)
	room.join(1)
	room.deploy(1,room.actors[1].life,[0,11,3,2])
	room.enable_physics(root)
	var ids := room.actors.keys()
	var starts := {}
	var resting := {}
	for x in range(-95,95,5):
		for z in range(-95,95,5):
			var p := Vector3(x,Arena.ground(x,z),z)
			var dx := Arena.ground(x+0.1,z)-p.y
			var dz := Arena.ground(x,z+0.1)-p.y
			var slope := rad_to_deg(atan(Vector2(dx,dz).length()*10))
			if slope<5 or slope>17 or Arena.body_blocked(p,1.9,1.5):
				continue
			var id: int = ids.pop_back()
			starts[id] = p
			var actor: Dictionary = room.actors[id]
			actor.p = p
			actor.stance = posmod(id,3)
			room.damage(id,1,7,Vector3.ZERO,50)
			if not ids.size():
				break
		if not ids.size():
			break
	assert(starts.size()==32)
	var largest := 0.0
	var max_packet := 0
	for i in 560:
		await physics_frame
		room.tick+=1
		room.body_world.step(room.actors,room.tick)
		if i%6==0:
			max_packet = maxi(max_packet,room.snapshot().size())
		for id in starts:
			var a: Dictionary = room.actors[id]
			if a.recover:
				resting[id]=true
			var distance := (Vector3(a.p)-Vector3(starts[id])).slide(Vector3.UP).length()
			largest = maxf(distance,largest)
		if resting.size()==32:
			break
	print("Forest mild slopes 5-17 deg, recovered ",resting.size(),"/32, elapsed ticks ",room.tick," max horizontal travel ",largest," snapshot bytes ",max_packet)
	for id in starts:
		if not resting.has(id):
			print("Not recovered ",id," ",starts[id]," -> ",room.actors[id].p," quiet ",room.actors[id].quiet_ticks)
	quit(0 if resting.size()==32 and largest<3 and max_packet<16384 else 1)
