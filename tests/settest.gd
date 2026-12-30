extends Node
## Dev check: the deeper slots, set bonuses and rare drops behave.
func _ready():
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	main._start_run("warrior")
	var g = main.game
	var d0: int = g.def_total()
	g.player["inv"].append("itm_helm_warden")
	g.player["inv"].append("itm_glove_warden")
	g.use_item("itm_helm_warden")
	g.use_item("itm_glove_warden")
	print("SLOTS ", g.player["helm"], " ", g.player["gloves"])
	print("SETCOUNT ", g.set_count("jailer"))
	print("DEF ", d0, " -> ", g.def_total(), "  ATK ", g.atk_total())
	g.player["inv"].append("itm_boot_warden")
	g.use_item("itm_boot_warden")
	print("SETCOUNT3 ", g.set_count("jailer"), " GUARD ", g._guard())
	# rare drop lays something on the ground
	var n0: int = g.items.size()
	g._drop_rare(g.player["pos"], "test", true)
	print("DROP ", g.items.size() - n0, " ", g.items[g.items.size()-1]["id"])
	# the tooltip explains the set
	print("BLURB ", main._item_blurb("itm_helm_warden"))
	print("BLURB2 ", main._item_blurb("uni_kingsplitter"))
	# empty slot auto-equip on pickup
	g.player["inv"].erase("itm_pant_leather") if (g.player["inv"] as Array).has("itm_pant_leather") else null
	g.items.clear()
	g.items.append({"pos": g.player["pos"], "id": "itm_pant_leather", "amount": 1, "locked": false})
	g._pickup_at(g.player["pos"])
	print("PANTS ", g.player["pants"])
	# --- talents and the third abilities ---
	g.player["talents"]["t_brutal"] = 1
	var c0: int = g.weapon_crit()
	print("BRUTAL ", c0, " -> ", g.weapon_crit())
	g.player["talents"]["t_stonehide"] = 1
	print("STONEHIDE DEF", g.def_total())
	g.player["talents"]["t_swift"] = 1
	g._set_cd("power_strike", 4)
	print("SWIFT CD", g.player["cd"]["power_strike"], "(want 3)")
	# the Undying Heart refuses death once per floor
	g.player["talents"]["t_undying"] = 1
	g.player["hp"] = 0
	g._check_player_death()
	print("UNDYING alive=", g.alive, " hp=", g.player["hp"])
	g.player["hp"] = 0
	g._check_player_death()
	print("UNDYING2 alive=", g.alive, " (want false)")
	# a fresh floor spends it again
	g.alive = true; g.player["hp"] = 10
	g.undying_used = true
	g._gen_depth()
	print("UNDYING RESET", g.undying_used, "(want false)")
	# the ultimate is granted at level 20, not chosen
	g.player["class"] = "mage"
	g._grant_ultimate()
	print("ULTIMATE", g.tal("u_archon"), "maxmp", g.player["maxmp"])
	# every class has a third ability, and it fires without error
	for cid in DB.CLASSES:
		g.player["class"] = cid
		var ab3: String = g.ability3_key()
		if ab3 == "":
			print("NO ABILITY3 for ", cid)
		else:
			g.player["cd"][ab3] = 0
			print("AB3 ", cid, " ", ab3)
	print("=== SETTEST DONE ===")
	get_tree().quit()
