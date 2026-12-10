extends SceneTree
func _init():
	var dir := DirAccess.open("res://assets/nature")
	for f in dir.get_files():
		if not (f.ends_with(".gltf") or f.ends_with(".fbx")):
			continue
		var ps = load("res://assets/nature/" + f)
		if ps == null:
			print("FAIL ", f); continue
		var n: Node = ps.instantiate()
		var out := []
		_walk(n, out)
		print(f, " ", out)
	quit()
func _walk(n: Node, out: Array):
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		var aabb := mi.get_aabb()
		var mats := []
		for s in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(s)
			mats.append([m.resource_name if m else "null", (m.albedo_texture.resource_path.get_file() if m is StandardMaterial3D and m.albedo_texture else "-")])
		out.append([str(aabb.size.snapped(Vector3(0.01,0.01,0.01))), str(mi.transform.basis.get_scale().snapped(Vector3(0.01,0.01,0.01))), mats])
	for c in n.get_children():
		_walk(c, out)
