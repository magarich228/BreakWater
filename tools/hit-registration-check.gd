extends SceneTree

const Room = preload("res://src/server/match_room.gd")
const A = Room.Arena
const E = Room.Equipment

func _initialize():
	run.call_deferred()

func exercise(case: String) -> void:
	var room := Room.new(2)
	for id in [1,2]:
		room.join(id)
		room.deploy(id,room.actors[id].life,[0,E.GLOCK,E.FRAG,E.AMMO_PACK])
	A.select_map(0)
	var shooter: Dictionary = room.actors[1]
	var target: Dictionary = room.actors[2]
	var from := Vector3(19,1.15,9)
	var original := Vector3(19,0,4)
	var later := original + Vector3.RIGHT * 1.5
	target.p = original
	for tick in [90,93,96]:
		room.hit_history.record(tick,room.actors,null)
	target.p = later
	room.hit_history.record(99,room.actors,null)
	room.tick = 100
	shooter.view_stamp = 360 if case != "live" else 0
	if case == "new_life":
		target.life += 1
	var old_grid: Dictionary = A.Maps.grids[0]
	if case == "wall":
		A.Maps.grids[0] = old_grid.duplicate(true)
		A.Forest.index_box(A.Maps.grids[0],AABB(Vector3(18,0,6),Vector3(2,2,0.2)))
	var hp: int = target.hp
	room.projectiles.append({id=1,owner=1,weapon=E.GLOCK,age=0.0,p=from,velocity=Vector3.FORWARD*110,
		visible=true,distance=0.0,expires=130,rewind=40 if case!="live" else 0})
	for tick in range(100,105):
		room.tick = tick
		room.update_projectiles()
	A.Maps.grids[0] = old_grid
	assert((target.hp < hp) == (case=="rewound"))

func command_stamp_tests() -> void:
	var room := Room.new(1)
	room.join(1)
	room.tick = 100
	var packet := StreamPeerBuffer.new()
	for i in 3:
		packet.put_u32(i+1)
		packet.put_u16(A.FIRE)
		packet.put_16(0)
		packet.put_16(0)
		packet.put_u32([332, 399, 401][i])
	room.enqueue(1,packet.data_array,160)
	var queue: Dictionary = room.actors[1].inbox
	assert(queue[1][4] == 332)
	assert(queue[2][4] == 399)
	assert(queue[3][4] == 0)
	room.enqueue(1,packet.data_array,160)
	assert(queue.size()==3)

func stance_tests() -> void:
	var room := Room.new(2)
	for id in [1,2]:
		room.join(id)
		room.deploy(id,room.actors[id].life,[0,E.GLOCK,E.FRAG,E.AMMO_PACK])
	var target: Dictionary = room.actors[2]
	target.p = Vector3(19,0,4)
	target.stance = 1
	target.yaw = 0.0
	target.lean = 1.0
	assert(room.actor_hit(1,Vector3(19.36,1.04,7),Vector3(19.36,1.04,2))[3] == Room.HitRegions.HEAD)
	assert(room.actor_hit(1,Vector3(19.36,1.65,7),Vector3(19.36,1.65,2))[0] == 0)
	target.stance = 2
	target.lean = 0.0
	assert(room.actor_hit(1,Vector3(19,0.2,7),Vector3(19,0.2,2))[0] == 2)

func run() -> void:
	command_stamp_tests()
	stance_tests()
	for case in ["live","rewound","new_life","wall"]:
		exercise(case)
	var body = Room.BodyWorld
	assert(body.capsule_contact(Vector3(-2,0.3,0),Vector3(1,-0.5,0),0.45,0.2).x < -0.19)
	assert(body.capsule_contact(Vector3(0,1.5,0),Vector3(0,0.5,0),0.45,0.2).y > 0.64)
	assert(body.capsule_contact(Vector3(-1,0,0.21),Vector3(1,0,0.21),0.45,0.2)==null)
	print("PASS moving target, live miss, wall, respawn identity, rewind bounds, leaned crouch, prone and capsule hits")
	quit()
