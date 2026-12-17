extends RefCounted

static func optimize(view: Node3D) -> void:
	# Keep individual trees editable, batch only the live scene.
	var groups := {}
	for item: MeshInstance3D in view.map_root.get_node("Scenery").find_children("*","MeshInstance3D",true,false):
		if not groups.has(item.mesh):
			groups[item.mesh] = []
		groups[item.mesh].append([item.global_transform, item.material_override.albedo_color])
		item.free()
	for mesh: Mesh in groups:
		batch(view, mesh, groups[mesh])

static func batch(view: Node3D, mesh: Mesh, items: Array, shadows: bool = true, view_range := 0.0, span := 26.0) -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.92
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var chunks := {}
	for item: Array in items:
		var pose: Transform3D = item[0]
		var key := Vector2i(floori(pose.origin.x / span), floori(pose.origin.z / span))
		if not chunks.has(key):
			chunks[key] = []
		chunks[key].append(item)
	for key: Vector2i in chunks:
		var center := Vector3((key.x + 0.5) * span, 0, (key.y + 0.5) * span)
		var inst := MultiMeshInstance3D.new()
		inst.position = center
		inst.material_override = material
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = mesh
		var entries: Array = chunks[key]
		multi.instance_count = entries.size()
		for index in range(entries.size()):
			var pose: Transform3D = entries[index][0]
			pose.origin -= center
			multi.set_instance_transform(index, pose)
			multi.set_instance_color(index, entries[index][1])
		inst.multimesh = multi
		inst.visibility_range_end = view_range
		if not shadows:
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.map_root.add_child(inst)
