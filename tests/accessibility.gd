extends Node

func _ready():
	var fails := 0
	var a = load("res://scripts/accessibility.gd").new()
	if a.key_action(KEY_UP) != "move_up": fails += 1
	if a.direction_for_action("move_up") != Vector2i(0, -1): fails += 1
	a.text_scale = 1.25
	a.high_contrast = true
	a.reduced_motion = true
	a.bind("ability", KEY_Z)
	if a.key_action(KEY_Z) != "ability": fails += 1
	if a.key_action(KEY_Q) != "": fails += 1
	var b = load("res://scripts/accessibility.gd").new()
	var decoded:Dictionary = JSON.parse_string(JSON.stringify(a.snapshot()))
	b.load_data(decoded)
	if not is_equal_approx(b.text_scale, 1.25) or not b.high_contrast or not b.reduced_motion:
		fails += 1
	if b.key_action(KEY_Z) != "ability": fails += 1
	if b.bind("not_an_action", KEY_X): fails += 1
	print("=== ACCESSIBILITY DONE fails=%d ===" % fails)
	get_tree().quit(0 if fails == 0 else 1)
