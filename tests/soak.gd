extends Node
## Dev soak: boots the real game headless and plays a few thousand frames of
## random movement, waiting and interacting — the render and update loops run
## the whole time, so any per-frame regression (a null texture, a dead
## reference in the view state) surfaces as a SCRIPT ERROR. Not in the trio;
## run with: godot --headless res://tests/soak.tscn

const FRAMES := 4000

func _ready():
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_run("mage")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var dirs := [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
	for i in range(FRAMES):
		await get_tree().process_frame
		if i % 3 == 0:
			var d:Vector2i = dirs[rng.randi_range(0, 3)]
			main._touch_dir(d.x, d.y)
		elif i % 7 == 0:
			main._on_ability_pressed()
		elif i % 17 == 0:
			main._try_interact()
		elif i % 23 == 0:
			main._touch_dir(0, 0)   # wait a turn
		if main.ended and i % 100 == 0:
			main._start_run("cleric")   # die, then descend again
		if i % 500 == 250:
			# force a descent: stand on the stairs and step off
			main.game.player["pos"] = main.game.dungeon["stairs"]
			var d0 := int(main.game.depth)
			for d2 in dirs:
				main._touch_dir(d2.x, d2.y)
				if int(main.game.depth) != d0: break
		if i % 800 == 799:
			print("SOAK frame ", i, "  depth ", int(main.game.depth), "  hp ", int(main.game.player["hp"]))
	print("=== SOAK DONE frames=", FRAMES, " ===")
	get_tree().quit()