extends Node
## Dev check: F3-style 3D toggle works headless — the mirror builds, syncs and
## places meshes without errors. Run: godot --headless res://tests/view3dtest.tscn
func _ready():
	var fails := 0
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main._start_run("warrior")
	# Exercise the new companion and floor-event mirror as well as the normal
	# enemy telegraph labels.
	main.game.hireling2 = main.game._make_hireling({"id":"war_hound"})
	main.game.events = [
		{"kind":"cache", "pos":main.game.player["pos"], "t":30},
		{"kind":"rune", "pos":main.game.player["pos"], "t":20}]
	for i in range(main.game.w * main.game.h): main.game.visible[i] = true
	await get_tree().process_frame
	main._toggle_view3d()
	var v = main.view3d
	if v == null or not main.view3d_on:
		push_error("VIEW3DTEST: toggle failed"); get_tree().quit(1); return
	if not v._actors.has("hire2"):
		fails += 1; push_error("VIEW3DTEST: second companion was not mirrored")
	var readout_count := 0
	for actor in v._actors.values():
		if actor.get("readout", null) is Label3D: readout_count += 1
	if readout_count == 0:
		fails += 1; push_error("VIEW3DTEST: enemy intent labels were not created")
	if not v.used.has("prop_chest") or not v.used.has("prop_shrine"):
		fails += 1; push_error("VIEW3DTEST: cache or rune was not mirrored")
	var meshes := _count(v, 0)
	print("  view3d children meshes:", meshes)
	# a few turns, then off again
	for i in range(5):
		main.game._end_turn()
	main._toggle_view3d()
	if main.view3d_on:
		push_error("VIEW3DTEST: toggle-off failed"); get_tree().quit(1); return
	print("=== VIEW3DTEST DONE meshes=%d fails=%d ===" % [meshes, fails])
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if fails > 0 else 0)

func _count(n: Node, c: int) -> int:
	var t := c
	if n is MeshInstance3D or n is MultiMeshInstance3D: t += 1
	for ch in n.get_children(): t = _count(ch, t)
	return t
