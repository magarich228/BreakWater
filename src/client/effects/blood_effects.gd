extends Node3D

var map_id := 0

const Arena = preload("res://src/shared/arena.gd")
const MAX_DROPS := 96
const MAX_MARKS := 118
const MAX_POOLS := 42
var drops: Array = []
var particles := MultiMesh.new()
var elapsed := 0.0
var marks: Array[MeshInstance3D] = []
var pools: Array = []
var drops_mesh := SphereMesh.new()
var splat_mesh: ArrayMesh
var blood_material := StandardMaterial3D.new()
var pool_material := StandardMaterial3D.new()

func _ready() -> void:
	blood_material.albedo_color = Color("#822f33")
	blood_material.roughness = 0.79
	blood_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	pool_material.albedo_color = Color("#681518")
	pool_material.roughness = 0.53
	pool_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	drops_mesh.radius = 1.0
	drops_mesh.height = 2.0
	drops_mesh.radial_segments = 8
	drops_mesh.rings = 4
	drops_mesh.material = blood_material
	particles.transform_format = MultiMesh.TRANSFORM_3D
	particles.mesh = drops_mesh
	particles.instance_count = MAX_DROPS
	particles.visible_instance_count = 0
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = particles
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cloud)
	var pattern := SurfaceTool.new()
	pattern.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radii: Array[float] = [0.79, 0.61, 0.91, 0.76, 1.27, 0.87, 0.60, 0.72, 1.04, 0.83, 0.62, 0.82]
	for index in range(radii.size()):
		var next := (index + 1) % radii.size()
		var a := Vector2.from_angle(TAU * index / radii.size()) * radii[index]
		var b := Vector2.from_angle(TAU * next / radii.size()) * radii[next]
		for vertex in [Vector3.ZERO, Vector3(a.x, a.y, 0), Vector3(b.x, b.y, 0)]:
			pattern.set_normal(Vector3.BACK)
			pattern.add_vertex(vertex)
	splat_mesh = pattern.commit()

func spray(from: Vector3, direction: Vector3, lethal: bool = false) -> void:
	var axis := direction.normalized() if not direction.is_zero_approx() else Vector3.UP
	for index in range(18 if lethal else 10):
		var radius := randf_range(0.025, 0.063) * (1.24 if lethal else 1.0)
		var scatter := Vector3(randf_range(-1, 1), randf_range(-0.45, 0.85), randf_range(-1, 1))
		var velocity := (axis * randf_range(1.0, 3.9) + scatter * 4.0)
		drops.append([from, velocity, randf_range(0.40, 0.95), radius])
	while drops.size() > MAX_DROPS:
		drops.pop_front()
	pool_below(from, randf_range(0.16, 0.24), 1.95)

func knife_spray(at: Vector3, direction: Vector3, heavy: bool) -> void:
	var axis := direction.normalized() if not direction.is_zero_approx() else Vector3.FORWARD
	var side := axis.cross(Vector3.UP).normalized()
	var at_surface := at - axis * 0.045
	for index in (29 if heavy else 22):
		var droplets := index < 8
		var lateral := randf_range(-1.0, 1.0) * (2.1 if heavy else 4.0)
		var velocity := -axis * randf_range(0.5, 2.4) + side * lateral
		velocity.y += randf_range(-0.3, 2.7)
		var radius := randf_range(0.033, 0.066) if droplets else randf_range(0.012, 0.036)
		drops.append([at_surface, velocity, randf_range(0.36, 0.83), radius])
	while drops.size() > MAX_DROPS:
		drops.pop_front()
	pool_below(at_surface, 0.24 if heavy else 0.17, 1.9)

func pool_below(from: Vector3, radius: float, reach: float) -> void:
	var down := from + Vector3.DOWN * reach
	var where := Arena.world_hit(from, down)
	if not where.is_equal_approx(down):
		start_pool(where, Arena.surface_normal(where, Vector3.DOWN), radius)

func make_stain(at: Vector3, normal: Vector3, pigment: Material) -> MeshInstance3D:
	var stain := MeshInstance3D.new()
	stain.mesh = splat_mesh
	stain.material_override = pigment
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(stain)
	stain.position = at + normal * 0.012
	var up := Vector3.FORWARD if absf(normal.y) > 0.96 else Vector3.UP
	stain.basis = Basis.looking_at(-normal, up).rotated(normal, randf_range(0.0, TAU))
	return stain

func mark(at: Vector3, normal: Vector3, radius: float) -> void:
	var stain := make_stain(at, normal, blood_material)
	stain.scale = Vector3(radius * randf_range(0.75, 1.55), radius, 1.0)
	marks.append(stain)
	if marks.size() > MAX_MARKS:
		marks.pop_front().queue_free()

func start_pool(at: Vector3, normal: Vector3, radius: float) -> void:
	if normal.y < 0.62:
		return
	var stain := make_stain(at, normal, pool_material)
	stain.position += normal * 0.003
	var size := Vector3(radius * 1.45, radius, 1.0)
	stain.scale = Vector3(size.x * 0.24, size.y * 0.24, 1.0)
	pools.append([stain, size, 0.0])
	if pools.size() > MAX_POOLS:
		pools.pop_front()[0].queue_free()

func _process(delta: float) -> void:
	Arena.select_map(map_id)
	for pool: Array in pools:
		if pool[2] < 2.2:
			pool[2] += delta
			var growth := lerpf(0.24, 1.0, smoothstep(0.0, 2.2, pool[2]))
			pool[0].scale = Vector3(pool[1].x * growth, pool[1].y * growth, 1.0)
	elapsed += delta
	if elapsed < 1.0/30.0:
		return
	delta = minf(elapsed,0.06)
	elapsed = 0.0
	for index in range(drops.size() - 1, -1, -1):
		var drop: Array = drops[index]
		var start: Vector3 = drop[0]
		var velocity: Vector3 = drop[1] + Vector3.DOWN * 15.0 * delta

		var destination := start + velocity * delta
		var collision := Arena.world_hit(start, destination)
		drop[2] -= delta
		if not collision.is_equal_approx(destination):
			mark(collision, Arena.surface_normal(collision, velocity), drop[3] * randf_range(1.25, 2.9))
			drop[2] = 0.0
		if drop[2] <= 0.0:
			drops.remove_at(index)
		else:
			drop[0] = destination
			drop[1] = velocity
	particles.visible_instance_count = drops.size()
	for i in drops.size():
		var radius: float = drops[i][3]
		particles.set_instance_transform(i,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*radius),drops[i][0]))

func clear_match() -> void:
	particles.visible_instance_count = 0
	for stain: MeshInstance3D in marks:
		stain.queue_free()
	for pool: Array in pools:
		pool[0].queue_free()
	drops.clear()
	marks.clear()
	pools.clear()
