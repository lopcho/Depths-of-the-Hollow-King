extends Node
## Dev check: every .glb in assets/models3d loads and contains meshes.
## Run: godot --headless res://tests/modeltest.tscn
func _ready():
	var dir := DirAccess.open("res://assets/models3d")
	if dir == null:
		push_error("MODELTEST: cannot open assets/models3d"); get_tree().quit(1); return
	var files := dir.get_files()
	files.sort()
	var fails := 0
	var n_files := 0
	var total_meshes := 0
	var total_mats := 0
	for f in files:
		if not f.ends_with(".glb"): continue
		n_files += 1
		var path := "res://assets/models3d/" + f
		var res = ResourceLoader.load(path)
		if res == null:
			fails += 1; push_error("MODELTEST: failed to load " + f); continue
		var stats := {"meshes": 0, "mats": {}}
		if res is PackedScene:
			var inst := (res as PackedScene).instantiate()
			_count(inst, stats)
			inst.free()   # keep the headless shutdown clean
		else:
			if res is Node: _count(res, stats)
		if int(stats["meshes"]) == 0:
			fails += 1; push_error("MODELTEST: " + f + " has no meshes")
		total_meshes += int(stats["meshes"])
		total_mats += (stats["mats"] as Dictionary).size()
		print("  ok  %-28s meshes=%d mats=%d" % [f, int(stats["meshes"]), (stats["mats"] as Dictionary).size()])
	print("=== MODELTEST DONE files=%d meshes=%d mats=%d fails=%d ===" % [n_files, total_meshes, total_mats, fails])
	get_tree().quit(0 if fails == 0 else 1)

func _count(node: Node, stats: Dictionary) -> void:
	if node is MeshInstance3D:
		stats["meshes"] = int(stats["meshes"]) + 1
		var mi := node as MeshInstance3D
		var cnt := mi.mesh.get_surface_count() if mi.mesh != null else 0
		for i in range(cnt):
			var mat = mi.mesh.surface_get_material(i)
			if mat == null:
				mat = mi.get_surface_override_material(i)
			if mat != null:
				(stats["mats"] as Dictionary)[mat.get_instance_id()] = true
	for c in node.get_children():
		_count(c, stats)