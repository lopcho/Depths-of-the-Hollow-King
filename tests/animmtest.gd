extends Node
## Dev check: the 3D view's actor animation — units glide between tiles
## instead of snapping, idle motion moves, and a slain foe flattens, sinks
## and is released. Headless: godot --headless res://tests/animmtest.tscn
var fails := 0

func _ready():
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_run("warrior")
	await get_tree().process_frame
	main._toggle_view3d()
	var v = main.view3d
	var g = main.game

	# --- glide: move the hero three tiles; the node must travel, not jump ---
	var p0:Vector3 = v._actors["hero"]["target"]
	var dest := p0 + Vector3(3, 0, 0)
	g.player["pos"] = Vector2i(int(dest.x), int(dest.z))
	g._refresh_visible()
	main._on_game_changed()
	await get_tree().process_frame
	await get_tree().process_frame
	var mid:Vector3 = v._actors["hero"]["node"].position
	if mid.distance_to(dest) < 0.05:
		fails += 1; print("  FAIL: hero snapped instead of gliding")
	var glide_end := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < glide_end:
		await get_tree().process_frame
	var endp:Vector3 = v._actors["hero"]["node"].position
	if endp.distance_to(dest) > 0.25:
		fails += 1; print("  FAIL: hero never arrived: %s vs %s" % [endp, dest])

	# --- facing: a step in the same direction must not swing the model back
	# toward its old facing first (rfrom used to read the spawn's ry) ---
	await get_tree().process_frame
	var settled:float = (v._actors["hero"]["node"] as Node3D).rotation.y
	g.player["pos"] = Vector2i(int(dest.x) + 1, int(dest.z))
	g._refresh_visible()
	main._on_game_changed()
	var face_end := Time.get_ticks_msec() + 350
	var lo := 99.0
	while Time.get_ticks_msec() < face_end:
		lo = minf(lo, (v._actors["hero"]["node"] as Node3D).rotation.y)
		await get_tree().process_frame
	if lo < settled - 0.05:
		fails += 1; print("  FAIL: turn swings back first (min %.3f, settled %.3f)" % [lo, settled])

	# --- carried torch: follow the animated hero and face ---
	# The light stays behind the model, so the shadow points along its travel
	# direction and turns with the hero instead of remaining fixed.
	var next_tile := Vector2i(int(v._actors["hero"]["target"].x), int(v._actors["hero"]["target"].z) - 1)
	g.player["pos"] = next_tile
	g._refresh_visible()
	main._on_game_changed()
	var torch_end := Time.get_ticks_msec() + 180
	var torch_error := 0.0
	while Time.get_ticks_msec() < torch_end:
		await get_tree().process_frame
		var ha:Dictionary = v._actors["hero"]
		var hp:Vector3 = ha["pos"]
		var yaw:float = float(ha["yaw"])
		var forward := Vector3(sin(yaw), 0.0, cos(yaw))
		var want := hp + Vector3(0.0, 1.65, 0.0) - forward * 0.35
		torch_error = maxf(torch_error, v.torch_light.position.distance_to(want))
	if torch_error > 0.05:
		fails += 1; print("  FAIL: torch did not follow the animated hero and facing (error %.3f)" % torch_error)

	# --- idle bob: force the hero's phase to the peak, then watch y move ---
	v._actors["hero"]["phase"] = PI * 0.5 - float(Time.get_ticks_msec()) / 1000.0 * 1.7
	var ymin := 99.0
	var ymax := -99.0
	var bob_end := Time.get_ticks_msec() + 900
	while Time.get_ticks_msec() < bob_end:
		await get_tree().process_frame
		var yy:float = v._actors["hero"]["node"].position.y
		ymin = minf(ymin, yy); ymax = maxf(ymax, yy)
	if ymax - ymin < 0.01:
		fails += 1; print("  FAIL: no idle bob (range %.4f)" % (ymax - ymin))

	# --- death: a slain foe keeps its node, flattens, then is released ---
	var ep:Vector2i = Vector2i.ZERO
	var death_base:Vector2i = g.player["pos"]
	var death_cell_found := false
	for c in g._floor_cells():
		if g.enemy_at(c) != null: continue
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
				Vector2i(1,1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1)]:
			var candidate:Vector2i = c + d
			if g.walkable(candidate) and g.enemy_at(candidate) == null:
				death_base = c
				ep = candidate
				death_cell_found = true
				break
		if death_cell_found: break
	if death_cell_found:
		# The earlier animation probes use synthetic coordinates; restore a
		# real adjacent pair before testing the death animation.
		g.player["pos"] = death_base
		g._refresh_visible()
		main._on_game_changed()
		await get_tree().process_frame
	if death_cell_found:
		var e:Dictionary = g._make_enemy("rat", ep)
		g.enemies.append(e)
		g._refresh_visible()
		main._on_game_changed()
		await get_tree().process_frame
		var ekey := "e%d" % int(e["vid"])
		if not v._actors.has(ekey):
			fails += 1; print("  FAIL: foe actor missing after spawn")
		else:
			var scl0:float = v._actors[ekey]["scl"]
			g._kill_enemy(e)
			main._on_game_changed()
			# let the sink run: an elite foe starts at scale 1.25, so an
			# absolute 1.01 threshold used to fail at random
			var death_end := Time.get_ticks_msec() + 200
			while Time.get_ticks_msec() < death_end:
				await get_tree().process_frame
			if not v._actors.has(ekey):
				fails += 1; print("  FAIL: dying foe released instantly")
			elif float(v._actors[ekey]["node"].scale.y) >= scl0:
				fails += 1; print("  FAIL: dying foe not sinking")
			else:
				var sink_end := Time.get_ticks_msec() + 600
				while Time.get_ticks_msec() < sink_end:
					await get_tree().process_frame
				if v._actors.has(ekey):
					fails += 1; print("  FAIL: dying foe never released")
	else:
		fails += 1
		print("  FAIL: no walkable cell beside the hero for the death check")

	if fails == 0: print("=== ANIMTEST DONE fails=0 ===")
	else: print("=== ANIMTEST DONE fails=%d ===" % fails)
	get_tree().quit(0 if fails == 0 else 1)