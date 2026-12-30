extends Node
## UI smoke test: boots the real scene, starts a run and exercises the view
## layer's update paths headlessly (drawing itself is skipped headless).

func _ready():
	print("=== SMOKE START ===")
	var fails := 0
	var main:Node2D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	if not main.running:
		main._start_run("warrior")
	await get_tree().process_frame
	var g = main.game
	if not main._item_blurb("wpn_gloomblade").contains("Trade-off"):
		fails += 1; push_error("SMOKE: cursed gear tooltip omitted its trade-off")
	var intent_foe:Dictionary = g._make_enemy("rat", g.player["pos"])
	intent_foe["intent"] = "ranged"
	intent_foe["phase_name"] = "Test Form"
	var intent_blurb:String = main._foe_blurb(intent_foe)
	if not intent_blurb.contains("Intent: ranged") or not intent_blurb.contains("Phase — Test Form"):
		fails += 1; push_error("SMOKE: foe tooltip omitted intent or boss phase")
	# walk a few random steps through the full change pipeline
	for i in range(30):
		g.player_move(randi_range(-1,1), randi_range(-1,1))
		main._on_game_changed()
	# save / continue cycle (autosave should have fired during the walk)
	if not main._has_save():
		fails += 1; push_error("SMOKE: no autosave after moves")
	main.running = false
	main._show_select()
	await get_tree().process_frame
	if not main._has_save():
		fails += 1; push_error("SMOKE: save vanished at menu")
	if not main._load_run():
		fails += 1; push_error("SMOKE: load failed")
	if not main.running:
		fails += 1; push_error("SMOKE: not running after load")
	await get_tree().process_frame
	main._delete_save()
	if main._has_save():
		fails += 1; push_error("SMOKE: save not deleted")
	# meta: a finished run is recorded; legacy bonuses apply on the next run
	if FileAccess.file_exists(main.META_PATH): DirAccess.remove_absolute(main.META_PATH)
	main._show_end(false)
	var mm:Dictionary = main._load_meta()
	if int(mm["runs"]) != 1:
		fails += 1; push_error("SMOKE: meta run not recorded: %d" % int(mm["runs"]))
	main._start_run("warrior")
	g = main.game
	var pots0 := 0
	for x in g.player["inv"]:
		if str(x) == "pot_red": pots0 += 1
	if int(g.player["gold"]) != 0 or pots0 != 2:
		fails += 1; push_error("SMOKE: legacy applied with zero wins (gold=%d pots=%d)" % [int(g.player["gold"]), pots0])
	mm["wins"] = 2
	main._save_meta(mm)
	main._start_run("warrior")
	g = main.game
	var pots1 := 0
	for x in g.player["inv"]:
		if str(x) == "pot_red": pots1 += 1
	if int(g.player["gold"]) != 20 or pots1 != 3:
		fails += 1; push_error("SMOKE: legacy bonus missing (gold=%d pots=%d)" % [int(g.player["gold"]), pots1])
	if FileAccess.file_exists(main.META_PATH): DirAccess.remove_absolute(main.META_PATH)
	# force a merchant next to the player and open the shop UI
	g.merchant = {"pos": g.player["pos"] + Vector2i(1,0), "stock": g._make_shop_stock()}
	main.shop_open = true
	main._on_game_changed()
	await get_tree().process_frame
	if not main.shop_panel.visible:
		fails += 1; push_error("SMOKE: shop panel not visible")
	main._on_buy(0)
	await get_tree().process_frame
	# shop sell and training rows through the UI layer
	g.player["gold"] = 200
	var atk_b := int(g.player["base_atk"])
	main._on_train("atk")
	if int(g.player["base_atk"]) != atk_b + 1:
		fails += 1; push_error("SMOKE: train via UI failed")
	var g2 := int(g.player["gold"])
	main._on_sell("pot_red")
	if int(g.player["gold"]) <= g2:
		fails += 1; push_error("SMOKE: sell via UI failed")
	# hire a companion through the shop UI
	g.depth = 4
	g.merchant["hire"] = g._hire_options()
	g.player["gold"] = 500
	if g.merchant["hire"].is_empty():
		fails += 1; push_error("SMOKE: merchant offers no hirelings at depth 4")
	else:
		main._update_shop()
		main._on_hire(0)
		if g.hireling.is_empty():
			fails += 1; push_error("SMOKE: hiring a companion failed")
		else:
			var hname := str(g.hireling["name"])
			main._update_shop()   # rebuilds: hire rows now disabled
			main._on_hire(0)      # second hire must be refused
			if str(g.hireling["name"]) != hname:
				fails += 1; push_error("SMOKE: second hire replaced the companion")
	# status effects on the HUD
	g.add_status(g.player, "poison", 3, 2)
	g.add_status(g.player, "regen", 3, 1)
	g.add_status(g.player, "atkup", 3, 2)
	main._on_game_changed()
	# forced level-up: talent cards first (levels 5/10/15), then the perk overlay
	g._gain_xp(1000)
	main._on_game_changed()
	await get_tree().process_frame
	if int(g.talent_queue) > 0:
		if main._talent_ui == null or not main._talent_ui.visible:
			fails += 1; push_error("SMOKE: talent overlay not visible")
		else:
			var tguard := 0
			while int(g.talent_queue) > 0 and tguard < 30:
				tguard += 1
				if g.talent_offers.is_empty(): break
				main._on_talent(str(g.talent_offers[0]))
			await get_tree().process_frame
		if main._talent_ui != null and main._talent_ui.visible:
			fails += 1; push_error("SMOKE: talent overlay still visible over the perk cards")
	if g.perk_queue <= 0 or g.perk_offers.is_empty():
		fails += 1; push_error("SMOKE: perk overlay not queued")
	elif main._perk_ui == null or not main._perk_ui.visible:
		fails += 1; push_error("SMOKE: perk overlay not visible")
	else:
		var guard := 0
		while int(g.perk_queue) > 0 and guard < 30:
			guard += 1
			if g.perk_offers.is_empty(): break
			main._on_perk(str(g.perk_offers[0]))
		await get_tree().process_frame
		if int(g.perk_queue) != 0:
			fails += 1; push_error("SMOKE: perk queue not drained via UI")
	# difficulty pick flows into the run
	main._set_diff("nightmare")
	if str(main.select_panel.get_meta("diff")) != "nightmare":
		fails += 1; push_error("SMOKE: diff meta not set")
	var diff_btn := main.select_panel.find_child("Diff_nightmare", true, false) as Button
	if diff_btn == null or not diff_btn.button_pressed:
		fails += 1; push_error("SMOKE: nightmare button not pressed")
	main._start_run("warrior")
	g = main.game
	if str(g.diff) != "nightmare":
		fails += 1; push_error("SMOKE: run did not take difficulty")
	# bestiary panel opens and closes
	main._show_bestiary()
	if main._bestiary_ui == null:
		fails += 1; push_error("SMOKE: bestiary panel not shown")
	main._bestiary_ui.queue_free(); main._bestiary_ui = null
	# bestiary merge into meta is correct and idempotent
	if FileAccess.file_exists(main.META_PATH): DirAccess.remove_absolute(main.META_PATH)
	g.kill_counts["rat"] = 2
	g.seen_foes["rat"] = true
	main._merge_bestiary()
	main._merge_bestiary()
	var bm2:Dictionary = main._load_meta().get("bestiary", {})
	if not bm2.has("rat") or int((bm2["rat"] as Dictionary).get("k", 0)) != 2:
		fails += 1; push_error("SMOKE: bestiary merge wrong: %s" % str(bm2))
	# achievements unlock live and persist into meta.json
	main.game.player["gold"] = 150
	main._check_achievements()
	if not ((main._load_meta().get("achv", [])) as Array).has("hoarder"):
		fails += 1; push_error("SMOKE: hoarder not unlocked")
	if not main.achv_toast.visible:
		fails += 1; push_error("SMOKE: no achievement toast")
	# relic + hireling achievements unlock from live state
	g.relics = ["ember_idol"]
	g.hireling = {"id": "war_hound", "name": "War Hound", "pos": g.player["pos"],
		"hp": 10, "maxhp": 20, "atk": 5, "def": 1, "xp": 0, "level": 1,
		"tint": Color.WHITE, "ranged": false, "ranged_dmg": 0, "range": 0}
	g.depth = 2
	main._check_achievements()
	var ach_arr: Array = main._load_meta().get("achv", [])
	if not ach_arr.has("relic_hunter") or not ach_arr.has("company"):
		fails += 1; push_error("SMOKE: relic/hireling achievements not unlocked")
	g.fairy_blessings = 1
	g.caravan_trades = 1
	main._check_achievements()
	ach_arr = main._load_meta().get("achv", [])
	if not ach_arr.has("charmed") or not ach_arr.has("caravan"):
		fails += 1; push_error("SMOKE: event achievements not unlocked")
	g.relics = []
	g.hireling = {}
	g.fairy_blessings = 0
	g.caravan_trades = 0
	# floor events: F near a fairy blesses; near a merchant it opens the shop
	var epos2:Vector2i = g.player["pos"] + Vector2i(1,0)
	if not g.walkable(epos2): epos2 = g.player["pos"] + Vector2i(-1,0)
	g.events.clear()
	g.events.append({"kind": "fairy", "pos": epos2, "t": 0})
	main._try_interact()
	if not g.events.is_empty():
		fails += 1; push_error("SMOKE: fairy not consumed by interact")
	g.merchant = {}
	g.events.clear()
	g.events.append({"kind": "merchant", "pos": epos2, "t": 25})
	main._try_interact()
	if g.merchant.is_empty() or main.shop_open != true:
		fails += 1; push_error("SMOKE: wandering merchant did not open the shop")
	main.shop_open = false
	g.merchant = {}
	g.events.clear()
	# bounties: the shop lists offers and take_bounty records one; achievement follows
	g.merchant = {"pos": g.player["pos"], "stock": [], "hire": [], "bounties": g._make_bounties()}
	var boff2:Array = g.merchant["bounties"]
	main.shop_open = true
	main._update_shop()
	if not boff2.is_empty():
		if not g.take_bounty(0):
			fails += 1; push_error("SMOKE: take_bounty failed")
		main._update_shop()   # must not crash with an in-progress bounty listed
	main.shop_open = false
	# fairy merchant: its stall renders (fairy_bless is a DB.ITEMS entry) and buys
	g.merchant = {"pos": g.player["pos"], "stock": g._make_fairy_stock(), "hire": [],
		"bounties": [], "wander": true, "fairy": true}
	g.player["gold"] = 500
	var fb_before := int(g.fairy_blessings)
	main.shop_open = true
	main._update_shop()
	if not g.shop_buy(g.merchant["stock"].size() - 1):
		fails += 1; push_error("SMOKE: fairy_bless buy failed")
	if int(g.fairy_blessings) <= fb_before:
		fails += 1; push_error("SMOKE: fairy_bless did not bless")
	main.shop_open = false
	g.merchant = {}
	g.bounties_done = 1
	main._check_achievements()
	if not ((main._load_meta().get("achv", [])) as Array).has("bounty_master"):
		fails += 1; push_error("SMOKE: bounty achievement not unlocked")
	g.bounties_taken = []
	g.bounties_done = 0
	g.merchant = {}
	# mimic achievement reads the bestiary kill counts
	g.kill_counts["mimic"] = 1
	main._check_achievements()
	if not ((main._load_meta().get("achv", [])) as Array).has("chest_buster"):
		fails += 1; push_error("SMOKE: mimic achievement not unlocked")
	g.kill_counts.erase("mimic")
	# lore: reading a tablet collects a fragment; meta merge, achievement, codex render
	g.lore_tablets.append({"pos": g.player["pos"], "id": "lore_crown"})
	if not g.read_tablet():
		fails += 1; push_error("SMOKE: read_tablet failed")
	g.lore_found = ["lore_crown","lore_first","lore_torch","lore_echo","lore_vault"]
	main._merge_bestiary()
	if not ((main._load_meta().get("lore", [])) as Array).has("lore_crown"):
		fails += 1; push_error("SMOKE: lore not merged into meta")
	main._check_achievements()
	if not ((main._load_meta().get("achv", [])) as Array).has("lore_scholar"):
		fails += 1; push_error("SMOKE: lore achievement not unlocked")
	main._show_bestiary()   # the codex (with its LORE section) must build headlessly
	if main._bestiary_ui != null:
		main._bestiary_ui.queue_free()
		main._bestiary_ui = null
	g.lore_found = []
	# slayer ranks for the bestiary
	if main._kill_rank(0) != "" or main._kill_rank(9) != "":
		fails += 1; push_error("SMOKE: kill rank wrong below 10")
	if main._kill_rank(10) != "★" or main._kill_rank(24) != "★":
		fails += 1; push_error("SMOKE: kill rank wrong at 10")
	if main._kill_rank(25) != "★★" or main._kill_rank(49) != "★★":
		fails += 1; push_error("SMOKE: kill rank wrong at 25")
	if main._kill_rank(50) != "★★★" or main._kill_rank(120) != "★★★":
		fails += 1; push_error("SMOKE: kill rank wrong at 50")
	# a slain-heavy bestiary must still render
	var mk3:Dictionary = main._load_meta()
	var bm3:Dictionary = mk3.get("bestiary", {})
	bm3["rat"] = {"seen": true, "k": 60}
	mk3["bestiary"] = bm3
	main._save_meta(mk3)
	main._show_bestiary()
	if main._bestiary_ui != null:
		main._bestiary_ui.queue_free()
		main._bestiary_ui = null
	(mk3["bestiary"] as Dictionary).erase("rat")
	main._save_meta(mk3)
	# the end-screen summary lists the run's deeds when there were any
	g.relics = ["ember_idol"]
	g.elite_kills = 2
	g.fairy_blessings = 1
	var summ: String = main._run_summary()
	var sl := summ.to_lower()
	if not sl.contains("relics") or not sl.contains("elites") or not sl.contains("blessings"):
		fails += 1; push_error("SMOKE: run summary incomplete: %s" % summ)
	g.relics = []
	g.elite_kills = 0
	g.fairy_blessings = 0
	g.caravan_trades = 0
	if main._run_summary() != "":
		fails += 1; push_error("SMOKE: empty run summary should be blank")
	main._update_shop(); main._update_hint()
	# music toggle is a safe no-op headless but must not crash
	Audio.toggle_music(); Audio.toggle_music()
	# overlays open/close
	main._set_help_ui(true); main._set_help_ui(false)
	main._set_pause_ui(true); main._set_pause_ui(false)
	# NG+ continue from the win overlay
	g.depth = 15
	g.won = true
	main._show_end(true)
	await get_tree().process_frame
	var ngbtn := main.overlay.find_child("NgBtn", true, false) as Button
	if ngbtn == null or not ngbtn.visible:
		fails += 1; push_error("SMOKE: NG+ button not shown on win")
	else:
		main._on_ng_continue()
		await get_tree().process_frame
		if main.ended or main.overlay.visible:
			fails += 1; push_error("SMOKE: NG+ continue did not resume the run")
		if g.ng_plus != 1 or g.won:
			fails += 1; push_error("SMOKE: NG+ state wrong after continue")
		if g.depth != 16:
			fails += 1; push_error("SMOKE: NG+ did not descend (depth %d)" % g.depth)
	# true ending: a win with every tablet read (in meta) unlocks truth_seeker
	var mte:Dictionary = main._load_meta()
	var lore_all: Array = []
	for lk in DB.LORE.keys(): lore_all.append(str(lk))
	mte["lore"] = lore_all
	main._save_meta(mte)
	g.won = true
	g.depth = 15
	main._meta_run_counted = false
	main._show_end(true)
	await get_tree().process_frame
	if not ((main._load_meta().get("achv", [])) as Array).has("truth_seeker"):
		fails += 1; push_error("SMOKE: truth_seeker not unlocked")
	var stxt: String = ""
	var stl := main.overlay.find_child("Stats", true, false) as Label
	if stl != null: stxt = stl.text
	if not ("hollow" in stxt.to_lower()):
		fails += 1; push_error("SMOKE: true ending text missing")
	# with a tablet unread the epilogue must NOT appear
	mte = main._load_meta()
	(mte["lore"] as Array).pop_back()
	main._save_meta(mte)
	main._meta_run_counted = false
	main._show_end(true)
	await get_tree().process_frame
	stxt = ""
	stl = main.overlay.find_child("Stats", true, false) as Label
	if stl != null: stxt = stl.text
	if ("hollow" in stxt.to_lower()):
		fails += 1; push_error("SMOKE: true ending text shown with lore incomplete")
	# daily challenge: deterministic seed, run takes it, best depth recorded
	var ds1:int = main._daily_seed()
	var ds2:int = main._daily_seed()
	if ds1 != ds2 or ds1 == 0:
		fails += 1; push_error("SMOKE: daily seed not deterministic")
	main._set_daily(true)
	main._start_run("warrior")
	g = main.game
	if not g.daily or g.seed_base != main._daily_seed():
		fails += 1; push_error("SMOKE: daily run not started with daily seed")
	g.depth = 7
	main._show_end(false)
	await get_tree().process_frame
	var dm:Dictionary = main._load_meta().get("daily", {})
	if int(dm.get("depth", 0)) != 7:
		fails += 1; push_error("SMOKE: daily depth not recorded: %s" % str(dm))
	g.depth = 3
	main._show_end(false)
	dm = main._load_meta().get("daily", {})
	if int(dm.get("depth", 0)) != 7:
		fails += 1; push_error("SMOKE: daily best depth overwritten")
	main._set_daily(false)
	# weekly challenge: deterministic seed, mutual exclusion with daily, best kept
	var ws1:int = main._weekly_seed()
	var ws2:int = main._weekly_seed()
	if ws1 != ws2 or ws1 == 0:
		fails += 1; push_error("SMOKE: weekly seed not deterministic")
	main._set_daily(true)
	main._set_weekly(true)
	if main.select_panel.get_meta("daily"):
		fails += 1; push_error("SMOKE: weekly did not cancel the daily toggle")
	main._start_run("warrior")
	g = main.game
	if not g.weekly or g.daily or g.seed_base != main._weekly_seed():
		fails += 1; push_error("SMOKE: weekly run not started with weekly seed")
	g.depth = 9
	main._show_end(false)
	await get_tree().process_frame
	var wm:Dictionary = main._load_meta().get("weekly", {})
	if int(wm.get("depth", 0)) != 9:
		fails += 1; push_error("SMOKE: weekly depth not recorded: %s" % str(wm))
	g.depth = 2
	main._show_end(false)
	wm = main._load_meta().get("weekly", {})
	if int(wm.get("depth", 0)) != 9:
		fails += 1; push_error("SMOKE: weekly best depth overwritten")
	main._set_weekly(false)
	# volume options: setters clamp and persist; pause-menu sliders drive them
	Audio.set_master(0.5); Audio.set_music_vol(2.0); Audio.set_sfx_vol(-1.0)
	if absf(Audio.vol_master - 0.5) > 0.001 or absf(Audio.vol_music - 1.0) > 0.001 or absf(Audio.vol_sfx - 0.0) > 0.001:
		fails += 1; push_error("SMOKE: volume setters/clamps wrong")
	main._set_pause_ui(true)
	var vsl := main._pause_ui.find_child("Slider_vol_music", true, false) as HSlider
	if vsl == null:
		fails += 1; push_error("SMOKE: volume slider missing")
	else:
		vsl.value = 0.4
		if absf(Audio.vol_music - 0.4) > 0.001:
			fails += 1; push_error("SMOKE: slider did not drive the volume")
	main._set_pause_ui(false)
	Audio.set_master(1.0); Audio.set_music_vol(1.0); Audio.set_sfx_vol(1.0)
	if FileAccess.file_exists(Audio.SETTINGS_PATH): DirAccess.remove_absolute(Audio.SETTINGS_PATH)
	# accessibility: toggles persist and reload
	main._set_pause_ui(true)
	var shk := main._pause_ui.find_child("ShakeChk", true, false) as CheckButton
	var cbk := main._pause_ui.find_child("CbChk", true, false) as CheckButton
	if shk == null or cbk == null:
		fails += 1; push_error("SMOKE: accessibility toggles missing")
	else:
		shk.button_pressed = false
		cbk.button_pressed = true
		if main.shake_on or not main.cb_palette:
			fails += 1; push_error("SMOKE: accessibility toggles did not set the vars")
		main._load_ui_settings()
		if main.shake_on or not main.cb_palette:
			fails += 1; push_error("SMOKE: accessibility settings did not persist")
		shk.button_pressed = true
		cbk.button_pressed = false
	main._set_pause_ui(false)
	# the pause menu's remapping editor captures and persists a new key
	main._show_remap_ui()
	var saved_bindings:Dictionary = main.access.snapshot()
	main.remap_action = "ability"
	var remap_event := InputEventKey.new()
	remap_event.pressed = true
	remap_event.keycode = KEY_Z
	main._unhandled_input(remap_event)
	if main.access.key_action(KEY_Z) != "ability":
		fails += 1; push_error("SMOKE: remapping did not bind the chosen key")
	if not FileAccess.file_exists(main.UI_SETTINGS_PATH):
		fails += 1; push_error("SMOKE: remapping was not persisted")
	main.access.load_data(saved_bindings)
	main._save_ui_settings()
	if main._remap_ui != null: main._remap_ui.visible = false
	# touch controls: visible in a run, handlers mirror the keyboard paths
	main.touch_on = true
	main._start_run("warrior")
	g = main.game
	main._update_touch_visible()
	if main._touch_ui == null or not main._touch_ui.visible:
		fails += 1; push_error("SMOKE: touch UI not visible in a run")
	var turn0 := int(g.turn)
	main._touch_dir(0, 0)
	if int(g.turn) != turn0 + 1:
		fails += 1; push_error("SMOKE: touch wait did not consume a turn")
	main._touch_inventory()
	if not main.inv_open:
		fails += 1; push_error("SMOKE: touch inventory toggle failed")
	# relics show up in the inventory panel
	g.relics = ["vampiric_fang"]
	g.relic_stone = 4
	main._update_inventory()
	var found_relic := false
	for c in main.inv_list.get_children():
		if c is Label and str((c as Label).text).begins_with("RELICS"):
			found_relic = true
	if not found_relic:
		fails += 1; push_error("SMOKE: inventory did not list relics")
	g.relics = []
	main._update_inventory()
	main._touch_inventory()
	main._touch_pause()
	if not main.pause_open:
		fails += 1; push_error("SMOKE: touch pause failed")
	main._touch_pause()
	main.running = false
	main._show_select()
	if main._touch_ui.visible:
		fails += 1; push_error("SMOKE: touch UI visible at menu")
	# gamepad: face buttons route through the same handlers
	main._start_run("warrior")
	g = main.game
	var ev := InputEventJoypadButton.new()
	ev.pressed = true
	ev.button_index = JoyButton.JOY_BUTTON_A
	var turn1 := int(g.turn)
	main._unhandled_input(ev)
	if int(g.turn) != turn1 + 1:
		fails += 1; push_error("SMOKE: gamepad A did not wait a turn")
	ev.button_index = JoyButton.JOY_BUTTON_START
	main._unhandled_input(ev)
	if not main.pause_open:
		fails += 1; push_error("SMOKE: gamepad Start did not pause")
	main._unhandled_input(ev)
	if main.pause_open:
		fails += 1; push_error("SMOKE: gamepad Start did not unpause")
	# tap to move: queue a path to a walkable neighbour and take one step
	var pp2:Vector2i = g.player["pos"]
	var tgt2 := Vector2i.ZERO
	var found2 := false
	for dd in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		if g.walkable(pp2 + dd) and g.enemy_at(pp2 + dd) == null:
			tgt2 = pp2 + dd; found2 = true; break
	if not found2:
		fails += 1; push_error("SMOKE: no walkable neighbour for the path test")
	else:
		var pth:Array = g.find_path(tgt2)
		if pth.is_empty():
			fails += 1; push_error("SMOKE: find_path to an adjacent tile is empty")
		else:
			main.path_queue = pth
			main._step_path(1.0)
			if Vector2i(g.player["pos"]) != tgt2:
				fails += 1; push_error("SMOKE: tap-move did not step to the target")
	# the second-ability button names the class's second ability
	main._update_ability()
	if main.ability2_btn.text == "" or not main.ability2_btn.visible:
		fails += 1; push_error("SMOKE: ability2 button missing name or hidden")
	# swipe-to-move: drags map to a direction, taps stay taps
	if main._swipe_dir(Vector2(80, 10)) != Vector2i(1, 0):
		fails += 1; push_error("SMOKE: swipe right mapped wrong")
	if main._swipe_dir(Vector2(-10, -80)) != Vector2i(0, -1):
		fails += 1; push_error("SMOKE: swipe up mapped wrong")
	if main._swipe_dir(Vector2(50, 45)) != Vector2i(1, 1):
		fails += 1; push_error("SMOKE: diagonal swipe mapped wrong")
	# Gold Coffin: dying with 200+ gold unlocks it
	main.game.alive = false
	main.game.player["gold"] = 250
	main._check_achievements()
	var gcoin2: Array = main._load_meta().get("achv", [])
	if not gcoin2.has("gold_coffin"):
		fails += 1; push_error("SMOKE: gold_coffin not unlocked on a rich death")
	# Chain Master / Insured / Eternal Delve
	main.game.alive = true
	main.game.bounties_done = 3
	main.game.insured_paid = 1
	main.game.won = true
	main.game.ng_plus = 1
	main._check_achievements()
	var ach3: Array = main._load_meta().get("achv", [])
	if not ach3.has("chain_master") or not ach3.has("insured") or not ach3.has("eternal_delve"):
		fails += 1; push_error("SMOKE: chain/insurance/NG+ achievements not unlocked")
	for b in DB.BIOMES:
		if not b.has("prop") or str(b["prop"]) == "":
			fails += 1; push_error("SMOKE: biome %s has no prop" % str(b["name"]))
	main.game.kill_counts = {"rat":1,"bat":1,"slime":1,"spider":1,"crab":1,"skeleton":1,
		"ghost":1,"golem":1,"wisp":1,"imp":1,"mimic":1,"vermin":1}
	main._check_achievements()
	var ach4: Array = main._load_meta().get("achv", [])
	if not ach4.has("exterminator"):
		fails += 1; push_error("SMOKE: exterminator not unlocked on 12 kinds")
	main.game.kill_counts = {}
	# Guild rep: completed bounties fold into meta and buy a discount
	var bt0: int = int(main._load_meta().get("bounties_total", 0))
	main.game.meta_bounty_base = 0
	main.game.bounties_done = 3
	main._merge_bestiary()
	var bt1: int = int(main._load_meta().get("bounties_total", 0))
	if bt1 != bt0 + 3:
		fails += 1; push_error("SMOKE: bounties_total %d -> %d, want +3" % [bt0, bt1])
	if main.guild_discount() != clampi(bt1 / 5, 0, 20):
		fails += 1; push_error("SMOKE: guild_discount does not follow bounties_total")
	# a second merge must not double-count
	main._merge_bestiary()
	if int(main._load_meta().get("bounties_total", 0)) != bt1:
		fails += 1; push_error("SMOKE: bounties double-counted on re-merge")
	main.game.bounties_done = 0
	main.game.insured_paid = 0
	main.game.won = false
	main.game.ng_plus = 0
	# D-pad auto-repeat timer decays and stops cleanly
	main._rep_active = true; main._rep_t = 0.35; main._rep_dx = 0; main._rep_dy = 0
	main._repeat_tick(0.10)
	if main._rep_t >= 0.35:
		fails += 1; push_error("SMOKE: repeat timer did not decay")
	main._repeat_stop()
	if main._rep_active:
		fails += 1; push_error("SMOKE: repeat did not stop")
	# end overlay
	main._show_end(false)
	await get_tree().process_frame
	if FileAccess.file_exists(main.META_PATH): DirAccess.remove_absolute(main.META_PATH)
	if FileAccess.file_exists(main.UI_SETTINGS_PATH): DirAccess.remove_absolute(main.UI_SETTINGS_PATH)
	print("=== SMOKE DONE fails=%d ===" % fails)
	get_tree().quit(1 if fails > 0 else 0)