extends RefCounted

static func bake_parts(parent: Node3D, material: StandardMaterial3D) -> void:
	# Keep bones and moving weapon parts as separate nodes.
	var parts: Array[MeshInstance3D] = []
	for child in parent.get_children():
		if child is MeshInstance3D and child.material_override is StandardMaterial3D:
			parts.append(child)
		elif child is Node3D:
			bake_parts(child, material)
	if parts.size() < 2:
		return
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part in parts:
		var pose := part.transform
		var normal_xform := pose.basis.inverse().transposed()
		var tint: Color = part.material_override.albedo_color
		for surface in range(part.mesh.get_surface_count()):
			var source: Array = part.mesh.surface_get_arrays(surface)
			var positions: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
			var directions: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
			var offset := vertices.size()
			for index in range(positions.size()):
				vertices.append(pose * positions[index])
				normals.append((normal_xform * directions[index]).normalized())
				colors.append(tint)
			if source[Mesh.ARRAY_INDEX] == null or source[Mesh.ARRAY_INDEX].is_empty():
				for index in range(positions.size()):
					indices.append(offset + index)
			else:
				for index: int in source[Mesh.ARRAY_INDEX]:
					indices.append(offset + index)
		part.free()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var batch := MeshInstance3D.new()
	batch.mesh = mesh
	batch.material_override = material
	parent.add_child(batch)
