extends Node
## Headless checks for the menu polish: every class ability has a DB entry,
## every tooltip renders, every icon draws without error, the help panel
## builds with its rows.

var fails := 0

func _ready():
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	# 1. every ability referenced by a class exists in DB.ABILITIES
	var seen := {}
	for cid in DB.CLASSES:
		var c:Dictionary = DB.CLASSES[cid]
		for k in ["ability", "ability2", "ability3"]:
			var ab := str(c.get(k, ""))
			if ab == "": continue
			seen[ab] = true
			if not DB.ABILITIES.has(ab):
				fails += 1
				print("FAIL: class ", cid, " uses ", ab, " with no DB.ABILITIES entry")
			else:
				var d:Dictionary = DB.ABILITIES[ab]
				for f in ["name", "desc", "mp", "cd"]:
					if not d.has(f):
						fails += 1
						print("FAIL: ", ab, " missing field ", f)
	for ab in DB.ABILITIES:
		if not seen.has(ab):
			print("NOTE: DB.ABILITIES entry unused by any class: ", ab)
	# 2. tooltips for all three slots, every class
	main._start_run("warrior")
	for cid in DB.CLASSES:
		main.game.player["class"] = cid
		for i in range(3):
			var ab:String = main.game.call(["ability_key", "ability2_key", "ability3_key"][i])
			var txt:String = main._ability_tip(ab, i)
			if txt.find("Key ") < 0:
				fails += 1
				print("FAIL: tip for ", ab, " (", cid, ") lacks key line: ", txt)
	# 3. every icon draws
	var ic = load("res://scripts/ability_icon.gd").new()
	add_child(ic)
	for ab in DB.ABILITIES:
		ic.id = ab
		ic.queue_redraw()
	ic.id = "no_such_ability"
	ic.queue_redraw()
	await get_tree().process_frame
	# 4. help panel builds and holds its sections
	main._set_help_ui(true)
	var hb = main._help_ui
	if hb == null:
		fails += 1
		print("FAIL: help ui not built")
	else:
		var found := {"controls": false, "descent": false, "rows": 0}
		var stack := []
		_collect(hb, stack)
		for n in stack:
			if n is Label:
				var t:String = (n as Label).text
				if t == "CONTROLS": found["controls"] = true
				if t == "THE DESCENT": found["descent"] = true
				if t.begins_with("Arrows") or t.begins_with("Gamepad") or t.find(" / ") >= 0: found["rows"] += 1
		if not found["controls"] or not found["descent"]:
			fails += 1
			print("FAIL: help sections missing ", found)
		if found["rows"] < 2:
			fails += 1
			print("FAIL: help key rows missing")
	# 5. ability buttons show name + icons as children
	main._update_ability()
	for b in [main.ability_btn, main.ability2_btn, main.ability3_btn]:
		var kids := 0
		for c in b.get_children():
			if c.get_script() != null and "ability_icon" in c.get_script().resource_path: kids += 1
		if kids != 1:
			fails += 1
			print("FAIL: button ", b.name, " has ", kids, " icon children")
		if b.text == "":
			fails += 1
			print("FAIL: button ", b.name, " has no text")
	print("=== MENUTEST DONE fails=", fails, " ===")
	get_tree().quit(0 if fails == 0 else 1)

func _collect(n:Node, out:Array) -> void:
	out.append(n)
	for c in n.get_children(): _collect(c, out)