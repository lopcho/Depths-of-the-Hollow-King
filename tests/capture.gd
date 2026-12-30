extends Node
## Dev-only: boots the game on the real display, plays a few scripted moments
## and saves PNGs to /tmp/opencode for inspection. Not part of the test trio.

func _ready():
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	_shot(main, "menu")
	main._start_run("warrior")
	await get_tree().create_timer(1.2).timeout
	_shot(main, "run")
	main._toggle_view3d()
	await get_tree().create_timer(1.0).timeout
	_shot(main, "view3d")
	main._toggle_view3d()
	await get_tree().create_timer(0.2).timeout
	# a scripted moment: a lunge, a hit burst, a slain burst, a heal
	var g = main.game
	var pp:Vector2i = g.player["pos"]
	main._on_lunge(pp, pp + Vector2i(1, 0))
	g.fx.emit(pp + Vector2i(1, 0), "-7", Color(1.0, 0.9, 0.3))
	g.fx.emit(pp + Vector2i(0, 1), "slain", Color(0.85, 0.85, 0.95))
	g.fx.emit(pp + Vector2i(-1, 0), "+4", Color(0.4, 1.0, 0.4))
	await get_tree().create_timer(0.25).timeout
	_shot(main, "fx")
	# shop: force a merchant next to the hero and open it
	var g2 = main.game
	g2.merchant = {"pos": g2.player["pos"] + Vector2i(1,0), "stock": g2._make_shop_stock(),
		"hire": g2._hire_options(), "bounties": g2._make_bounties(), "wander": true}
	main.shop_open = true
	main._update_shop()
	await get_tree().create_timer(0.4).timeout
	_shot(main, "shop")
	main.shop_open = false
	main._update_shop()
	# hurt flash on a nearby foe + descent fade
	var foes:Array = g2.enemies.filter(func(e): return e["alive"] == true)
	if not foes.is_empty():
		var fe:Dictionary = foes[0]
		fe["hp"] = int(fe["hp"]) - 3
		g2.fx.emit(fe["pos"], "-3", Color.WHITE)
	await get_tree().create_timer(0.08).timeout
	_shot(main, "hurt")
	# the hero flushes red when struck
	g2.fx.emit(g2.player["pos"], "-4", Color(1.0,0.35,0.3))
	await get_tree().create_timer(0.06).timeout
	_shot(main, "phit")
	# QoL: gear slips into an empty slot; the mouse tile gets an outline
	g2.items.append({"pos": g2.player["pos"], "id": "wpn_sword", "amount": 1, "locked": false})
	g2._pickup_at(g2.player["pos"])
	for d2 in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var stp:Vector2i = g2.player["pos"] + d2
		if g2.walkable(stp): main.hover_tile = stp; break
	main.queue_redraw()
	await get_tree().create_timer(0.2).timeout
	_shot(main, "qol")
	# hover: a faint route toward the mouse, and a foe's readout
	main.path_preview = g2.find_path(g2.player["pos"] + Vector2i(3,0))
	var ef0 = g2.enemies[0] if not g2.enemies.is_empty() else null
	if ef0 != null: main._show_tip_at(main._foe_blurb(ef0), Vector2(760, 300))
	main.queue_redraw()
	await get_tree().create_timer(0.2).timeout
	_shot(main, "hover")
	main._hide_tip()
	main.path_preview = []
	# a slain foe dissolves
	var vis_foes:Array = g2.enemies.filter(func(e): return e["alive"] == true and g2.sees(e["pos"]))
	if not vis_foes.is_empty():
		g2._kill_enemy(vis_foes[0])
	await get_tree().create_timer(0.18).timeout
	_shot(main, "dissolve")
	g2._descend()
	g2._end_turn()
	await get_tree().create_timer(0.12).timeout
	_shot(main, "descent")
	await get_tree().create_timer(0.7).timeout
	# inventory
	main.inv_open = true
	g2._give("pot_red"); g2._give("torch"); g2._give("scroll_map")
	main._update_inventory()
	main._show_tip(main._item_blurb("ring_ember"), main.inv_panel)
	await get_tree().create_timer(0.4).timeout
	_shot(main, "inv")
	main._hide_tip()
	main.inv_open = false
	main._update_inventory()
	# talent cards
	main.inv_open = false
	main._update_inventory()
	g2.talent_queue = 1
	g2.talent_offers = ["t_brutal", "t_stonehide", "t_swift"]
	main._show_talents()
	await get_tree().create_timer(0.4).timeout
	_shot(main, "talent")
	g2.talent_queue = 0
	g2.talent_offers = []
	main._talent_ui.visible = false
	# pause
	main.pause_open = true
	main._set_pause_ui(true)
	await get_tree().create_timer(0.3).timeout
	_shot(main, "pause")
	main.pause_open = false
	main._set_pause_ui(false)
	# bestiary
	# targeting preview
	g2.targeting = true
	main._update_ability()
	main.queue_redraw()
	await get_tree().create_timer(0.2).timeout
	_shot(main, "target")
	g2.targeting = false
	main._update_ability()
	# perk cards
	g2.perk_offers = DB.PERKS.keys().slice(0, 3)
	main._show_perks()
	await get_tree().create_timer(0.3).timeout
	_shot(main, "perks")
	main._perk_ui.visible = false
	# boss banner
	main.banner.text = "--  THE HOLLOW KING  --"
	main._banner_show(5.0)
	await get_tree().create_timer(0.6).timeout
	_shot(main, "banner")
	main._show_bestiary()
	await get_tree().create_timer(0.3).timeout
	_shot(main, "bestiary")
	main._bestiary_ui.queue_free()
	await get_tree().create_timer(0.1).timeout
	# low-HP vignette
	g2.player["hp"] = 3
	await get_tree().create_timer(0.2).timeout
	_shot(main, "lowhp")
	# end screen
	main._show_end(false)
	await get_tree().create_timer(0.4).timeout
	_shot(main, "dead")
	if main.view3d != null:
		main.view3d.queue_free()
		main.view3d = null
	main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()

func _shot(main, name:String):
	var img: Image = main.get_viewport().get_texture().get_image()
	img.save_png("/tmp/opencode/shot_%s.png" % name)
	print("CAPTURED ", name)