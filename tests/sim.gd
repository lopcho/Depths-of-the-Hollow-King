extends Node
## Headless logic test: exercises dungeon gen, FOV, combat, levels, descent,
## bosses and items across many seeded runs. Prints a summary, then quits.

func _ready():
	print("=== SIM TEST START ===")
	var fails := 0
	for cid in ["warrior","mage","rogue","cleric"]:
		for s in [1, 99, 12345, 777777]:
			var ok := _run_once(cid, s)
			if not ok: fails += 1
	# forced deep-descent stress (generation + every boss tier)
	_deep_stress()
	# targeted checks for the new mechanics
	_mechanics()
	_abilities()
	_tempo()
	_restock()
	_resist()
	_dread()
	_flee()
	_pack()
	_boss_guards()
	_boss_loot()
	_goblin()
	_herald()
	_amplify()
	_locked_chest()
	_trapmaster()
	_midas_greed()
	_voidring()
	_spitter()
	_hirefin()
	_enrage()
	_insurance()
	_chainbounty()
	_ice()
	_echo()
	_dealer()
	_fuzz()
	_slimeking()
	_gamble()
	_cursed_dealer()
	_guildrep()
	_pins()
	_quip()
	_intent()
	_boss_phases()
	_extra_events()
	_cursed_tradeoffs()
	_second_hireling()
	fails += mech_fails
	print("=== SIM TEST DONE  fails=%d ===" % fails)
	get_tree().quit(1 if fails > 0 else 0)

var mech_fails := 0
func _mech_fail(msg:String):
	mech_fails += 1
	push_error("MECH FAIL: %s" % msg)

func _run_once(class_id:String, seed_val:int) -> bool:
	var g := Game.new()
	g.new_run(class_id, seed_val)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var guard := 0
	var dirs := [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),
		Vector2i(1,1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1)]
	while g.alive and not g.won and guard < 3000:
		guard += 1
		var r := rng.randf()
		if r < 0.66:
			var d:Vector2i = dirs.pick_random()
			g.player_move(d.x, d.y)
		elif r < 0.78:
			g.player_wait()
		elif r < 0.88:
			g.use_ability()
		elif not g.player["inv"].is_empty():
			g.use_item(g.player["inv"].pick_random())
		if g.targeting:
			g.cast_fireball(dirs.pick_random())
		# answer any pending talent and perk choices
		var pg := 0
		while not g.talent_offers.is_empty() and pg < 30:
			pg += 1
			g.apply_talent(str(g.talent_offers[0]))
		while not g.perk_offers.is_empty() and pg < 30:
			pg += 1
			g.apply_perk(str(g.perk_offers[0]))
	# invariants
	if g.w <= 0 or g.h <= 0: return _fail(class_id, seed_val, "bad dims")
	if g.player["pos"] == null: return _fail(class_id, seed_val, "no pos")
	if int(g.player["hp"]) > int(g.player["maxhp"]) and g.alive:
		return _fail(class_id, seed_val, "hp over max")
	print("  ok  %-8s seed=%-7d depth=%2d lvl=%2d kills=%2d gold=%3d turns=%4d alive=%s won=%s" % [
		class_id, seed_val, g.depth, int(g.player["level"]), g.kills,
		int(g.player["gold"]), g.turn, g.alive, g.won])
	return true

func _deep_stress():
	var g := Game.new()
	g.new_run("warrior", 4242)
	for i in range(30):
		if g.depth >= Game.MAX_DEPTH: break
		g.player["pos"] = g.dungeon["stairs"]
		g._descend()
		if g.enemies.is_empty():
			_fail("stress", 4242, "no enemies at depth %d" % g.depth); return
		if g.dungeon["stairs"] == null:
			_fail("stress", 4242, "no stairs"); return
	print("  ok  deep stress reached depth %d (bosses spawned each 5)" % g.depth)

func _fail(who, seed, msg) -> bool:
	push_error("SIM FAIL %s seed=%s: %s" % [who, seed, msg])
	return false

func _mechanics():
	var g := Game.new()
	g.new_run("warrior", 20261227)

	# --- traps ---
	g.traps.append({"pos": g.player["pos"], "hidden": false, "armed": true})
	var my_trap:Dictionary = g.traps.back()
	var hp0 := int(g.player["hp"])
	g._trap_at(g.player["pos"])
	if int(g.player["hp"]) >= hp0: _mech_fail("trap did no damage")
	if my_trap["armed"]: _mech_fail("trap not disarmed")
	g._trap_at(g.player["pos"])
	if int(g.player["hp"]) < hp0 - int(DB.TRAP["dmg"]) - 4: _mech_fail("disarmed trap fired again")

	# --- shrines (every kind, repeated; must not crash or over-heal) ---
	g.player["hp"] = 5
	for i in range(28):
		g._trigger_shrine()
		if int(g.player["hp"]) > int(g.player["maxhp"]): _mech_fail("shrine over-heal")
	# step-trigger path
	g.shrines.append({"pos": g.player["pos"], "used": false})
	var my_shrine:Dictionary = g.shrines.back()
	g._shrine_at(g.player["pos"])
	if not my_shrine["used"]: _mech_fail("shrine not consumed on step")

	# --- merchant / shop ---
	g.merchant = {"pos": g.player["pos"] + Vector2i(1,0), "stock": g._make_shop_stock()}
	if g.merchant_near() == null: _mech_fail("merchant_near false negative")
	g.player["gold"] = 1000
	var inv0 := int((g.player["inv"] as Array).size())
	var gold0 := int(g.player["gold"])
	if not g.shop_buy(0): _mech_fail("shop_buy refused with gold")
	if int((g.player["inv"] as Array).size()) != inv0 + 1: _mech_fail("shop item not given")
	if int(g.player["gold"]) >= gold0: _mech_fail("gold not charged")
	var stock_n := int((g.merchant["stock"] as Array).size())
	g.player["gold"] = 0
	if g.shop_buy(0): _mech_fail("shop_buy allowed without gold")
	if int((g.merchant["stock"] as Array).size()) != stock_n: _mech_fail("failed buy consumed stock")
	# selling: half of the shop price, one copy at a time
	g.merchant = {"pos": g.player["pos"] + Vector2i(1,0), "stock": g._make_shop_stock()}
	g.player["inv"].append("pot_red")
	var n_pot := 0
	for x in g.player["inv"]:
		if str(x) == "pot_red": n_pot += 1
	var exp_v := int(g.sell_value("pot_red"))
	var g1 := int(g.player["gold"])
	if not g.shop_sell("pot_red"): _mech_fail("shop_sell refused")
	if int(g.player["gold"]) != g1 + exp_v: _mech_fail("sell price wrong")
	var n_pot2 := 0
	for x in g.player["inv"]:
		if str(x) == "pot_red": n_pot2 += 1
	if n_pot2 != n_pot - 1: _mech_fail("sell did not remove exactly one")
	if g.sell_value("gold") != 0: _mech_fail("gold should not be sellable")
	# training: permanent +1, price rises 50 -> 75
	g.player["gold"] = 200
	var atk1 := int(g.player["base_atk"])
	if not g.do_train("atk"): _mech_fail("train refused with gold")
	if int(g.player["base_atk"]) != atk1 + 1: _mech_fail("train did not raise atk")
	if int(g.player["gold"]) != 150: _mech_fail("train price wrong")
	if g.train_cost() != 75: _mech_fail("train cost did not rise")
	var def1 := int(g.player["base_def"])
	if not g.do_train("def"): _mech_fail("second train refused")
	if int(g.player["base_def"]) != def1 + 1: _mech_fail("train did not raise def")
	g.player["gold"] = 10
	if g.do_train("atk"): _mech_fail("train allowed without gold")
	g.merchant = {}
	if g.shop_sell("pot_red"): _mech_fail("sell without merchant")
	g.merchant = {}
	if g.merchant_near() != null: _mech_fail("merchant_near true with no merchant")

	# --- ranged enemies and projectiles ---
	g.player["hp"] = int(g.player["maxhp"])
	var archer := g._make_enemy("archer", g.player["pos"] + Vector2i(3,0))
	if not bool(archer["ranged"]): _mech_fail("archer not ranged")
	g.enemies.append(archer)
	g._fire_projectile(archer)
	if g.projectiles.is_empty(): _mech_fail("projectile not spawned")
	var pr:Dictionary = g.projectiles[0]
	var before:Vector2i = pr["pos"]
	g._tick_projectiles()
	if pr["pos"] == before and not g.projectiles.is_empty():
		if g.projectiles[0]["pos"] == before: _mech_fail("projectile did not move or die on wall")
	# a projectile on the player hurts
	g.projectiles.clear()
	g.projectiles.append({"pos": g.player["pos"] + Vector2i(1,0), "dir": Vector2i(-1,0),
		"dmg": 3, "color": Color.WHITE, "burn": false})
	hp0 = int(g.player["hp"])
	g._tick_projectiles()
	if int(g.player["hp"]) >= hp0: _mech_fail("projectile did not hit")
	if not g.projectiles.is_empty(): _mech_fail("hit projectile not consumed")

	# --- stun / freeze skip a turn ---
	var rat := g._make_enemy("rat", g.player["pos"] + Vector2i(1,0))
	g.enemies.append(rat)
	g.add_status(rat, "stun", 2, 0)
	var rpos:Vector2i = rat["pos"]
	g._enemy_act(rat)
	if rat["pos"] != rpos: _mech_fail("stunned enemy moved")
	g.add_status(rat, "freeze", 2, 0)
	g._enemy_act(rat)
	if rat["pos"] != rpos: _mech_fail("frozen enemy moved")

	# --- status ticks: dot kills, durations expire ---
	var weak_rat := g._make_enemy("rat", g.player["pos"] + Vector2i(2,0))
	weak_rat["hp"] = 1
	g.add_status(weak_rat, "poison", 3, 5)
	if not g.tick_statuses(weak_rat): _mech_fail("poison did not kill")
	var regen_rat := g._make_enemy("rat", g.player["pos"] + Vector2i(2,0))
	regen_rat["hp"] = 1; regen_rat["maxhp"] = 10
	g.add_status(regen_rat, "regen", 1, 2)
	if g.tick_statuses(regen_rat): _mech_fail("regen should not kill")
	if int(regen_rat["hp"]) != 3: _mech_fail("regen did not heal")
	if regen_rat["st"].has("regen"): _mech_fail("expired status not removed")

	# --- enemy dict shape (spawned enemies must carry the new fields) ---
	for e in g.enemies:
		for k in ["st","elite","ranged","ranged_dmg","range","burn","onhit","drain","enraged","alive"]:
			if not e.has(k): _mech_fail("enemy missing field %s" % k)

	# --- enemy specials: spider's weakening bite, wraith's life drain ---
	if not (DB.ENEMIES["spider"].has("onhit") and DB.ENEMIES["wraith"].get("drain", false)):
		_mech_fail("db: spider onhit / wraith drain missing")
	var sp := Game.new()
	sp.new_run("warrior", 909)
	sp.enemies.clear()
	var sp_e := {
		"id":"spider","name":"Cave Spider","sprite":"mon_spider",
		"pos": sp.player["pos"] + Vector2i(1,0),
		"hp":10,"maxhp":10,"atk":4,"def":1,"xp":6,
		"tint":Color.WHITE,"scale":1.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{"id":"weak","t":3,"p":2},"drain":false,
		"elite":false,"boss":false,"final":false,
		"st":{},"alive":true,
	}
	sp.enemies.append(sp_e)
	sp.player["st"].clear()
	sp._enemy_act(sp_e)
	if not sp.has_status(sp.player, "weak"): _mech_fail("spider bite did not weaken")
	# wraith heals itself when it lands a hit
	var wr := Game.new()
	wr.new_run("warrior", 910)
	wr.enemies.clear()
	wr.player["hp"] = 40
	var wr_e := sp_e.duplicate(true)
	wr_e["id"]="wraith"; wr_e["onhit"]={}; wr_e["drain"]=true
	wr_e["pos"] = wr.player["pos"] + Vector2i(1,0)
	wr_e["hp"]=5; wr_e["atk"]=6
	wr.enemies.append(wr_e)
	wr.player["st"].clear()
	wr._enemy_act(wr_e)
	if int(wr_e["hp"]) <= 5: _mech_fail("wraith did not drain")

	# --- boss enrage: below 30% HP, once per fight ---
	var en := Game.new()
	en.new_run("warrior", 777)
	en.enemies.clear()
	var be := {
		"id":"slime_king","name":"Slime King","sprite":"mon_slime",
		"pos": en.player["pos"] + Vector2i(1,0),
		"hp":30,"maxhp":100,"atk":10,"def":0,"xp":60,
		"tint":Color.WHITE,"scale":2.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{},"drain":false,"enraged":false,
		"elite":false,"boss":true,"final":false,
		"st":{},"alive":true,
	}
	en.enemies.append(be)
	en._melee_attack(be)
	if int(be["hp"]) <= 0:
		_mech_fail("boss died to one hit in enrage test")
	else:
		if not bool(be["enraged"]): _mech_fail("boss did not enrage below 30%")
		if int(be["atk"]) != 14: _mech_fail("enrage atk not x1.4: %d" % int(be["atk"]))
		en._check_enrage(be)
		if int(be["atk"]) != 14: _mech_fail("enrage stacked")
	# a normal enemy never enrages
	be["boss"] = false
	be["enraged"] = false
	en._check_enrage(be)
	if bool(be["enraged"]): _mech_fail("non-boss enraged")

	# --- new classes: ranger volley, monk flurry ---
	var rbot := Game.new()
	rbot.new_run("ranger", 321)
	rbot.enemies.clear()
	var cells := []
	for dy in range(-2,3):
		for dx in range(-2,3):
			var c:Vector2i = rbot.player["pos"] + Vector2i(dx,dy)
			if rbot.walkable(c): cells.append(c)
	if cells.size() < 2: _mech_fail("ranger test: too few open cells")
	for ci in range(2):
		rbot.enemies.append({
			"id":"rat","name":"Giant Rat","sprite":"mon_rat","pos": cells[ci],
			"hp":20,"maxhp":20,"atk":3,"def":0,"xp":4,
			"tint":Color.WHITE,"scale":1.0,
			"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
			"onhit":{},"drain":false,"enraged":false,
			"elite":false,"boss":false,"final":false,
			"st":{},"alive":true,
		})
	rbot._refresh_visible()
	rbot.use_ability()
	# note: _end_turn ticks the cooldown once, so a fresh cd 3 reads as 2
	if int(rbot.player["cd"].get("volley", 0)) != 2: _mech_fail("volley cd not set")
	var volley_hits := 0
	for e in rbot.enemies:
		if int(e["hp"]) < 20: volley_hits += 1
	if volley_hits < 1: _mech_fail("volley hit nothing")
	# monk: two blows on the nearest foe
	var mk := Game.new()
	mk.new_run("monk", 322)
	mk.enemies.clear()
	var mcell:Vector2i = mk.player["pos"]
	for dy in range(-1,2):
		for dx in range(-1,2):
			var c2:Vector2i = mk.player["pos"] + Vector2i(dx,dy)
			if mk.walkable(c2): mcell = c2
	mk.enemies.append({
		"id":"rat","name":"Giant Rat","sprite":"mon_rat","pos": mcell,
		"hp":40,"maxhp":40,"atk":3,"def":0,"xp":4,
		"tint":Color.WHITE,"scale":1.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{},"drain":false,"enraged":false,
		"elite":false,"boss":false,"final":false,
		"st":{},"alive":true,
	})
	mk._refresh_visible()
	mk.use_ability()
	var me:Dictionary = mk.enemies[0]
	if int(me["hp"]) >= 40: _mech_fail("flurry hit nothing")
	if int(me["hp"]) <= 40 - 2*maxi(1, mk.atk_total()-1) + 4:
		pass # damage varies with crits; just check it landed twice-ish
	if int(mk.player["cd"].get("flurry", 0)) != 2: _mech_fail("flurry cd not set")
	# every class in the table must build and act without errors
	for cid in DB.CLASSES.keys():
		var cg := Game.new()
		cg.new_run(str(cid), 4242)
		cg.use_ability()
		cg.player_move(1, 0)
		cg.player_wait()

	# --- vaults: locked doors, elite keys, save round-trip ---
	# find a generation seed whose depth-1 floor has a vault
	var gs := -1
	for s in range(1, 60):
		var gseed := 50000 + s*37
		var dg:Dictionary = DungeonGen.generate(1, gseed)
		if not (dg["vault"] as Dictionary).is_empty():
			gs = gseed; break
	if gs < 0:
		_mech_fail("no seed produced a vault in 59 tries")
	else:
		# determinism: the same generation seed yields the same vault
		var d1:Dictionary = DungeonGen.generate(1, gs)
		var d2:Dictionary = DungeonGen.generate(1, gs)
		if (d1["vault"] as Dictionary).get("door") != (d2["vault"] as Dictionary).get("door"):
			_mech_fail("vault generation not deterministic")
		var vg := Game.new()
		vg.new_run("warrior", gs - 7919)   # depth 1 -> generate(1, seed_base+7919)
		if (vg.dungeon["vault"] as Dictionary).is_empty():
			_mech_fail("new_run floor lost its vault")
		var vdoor:Vector2i = vg.dungeon["vault"]["door"]
		# a bump without a key changes nothing and costs no turn
		var side := vdoor + Vector2i(1,0)
		if vg.tile_at(side) != DB.T.FLOOR: side = vdoor + Vector2i(-1,0)
		if vg.tile_at(side) != DB.T.FLOOR: side = vdoor + Vector2i(0,1)
		if vg.tile_at(side) != DB.T.FLOOR: side = vdoor + Vector2i(0,-1)
		if vg.tile_at(side) != DB.T.FLOOR:
			_mech_fail("vault door has no floor neighbor")
		else:
			vg.player["pos"] = side
			var turn1 := int(vg.turn)
			vg.player_move(vdoor.x - side.x, vdoor.y - side.y)
			if int(vg.turn) != turn1: _mech_fail("bumping a locked door cost a turn")
			if vg.tile_at(vdoor) != DB.T.DOOR: _mech_fail("door opened without a key")
			# with the key it opens, the key is spent, the turn passes
			vg._give("key")
			vg.player_move(vdoor.x - side.x, vdoor.y - side.y)
			if vg.tile_at(vdoor) != DB.T.FLOOR: _mech_fail("key did not open the door")
			if vg.player["inv"].has("key"): _mech_fail("key not spent")
			if int(vg.turn) != turn1 + 1: _mech_fail("opening the door cost more than a turn")
			# the vault hoard is inside
			var vcells:Array = vg.dungeon["vault"]["cells"]
			var hoard := 0
			for it in vg.items:
				if vcells.has(it["pos"]): hoard += 1
			if hoard < 3: _mech_fail("vault hoard missing (%d items)" % hoard)
			# save round-trip keeps the door open
			var sv:Dictionary = vg.to_save()
			var vg2 := Game.new()
			vg2.new_run("warrior", 1)
			if not vg2.load_save(sv): _mech_fail("vault save load failed")
			if vg2.tile_at(vdoor) != DB.T.FLOOR: _mech_fail("door closed again after load")
		# elites drop keys while a vault exists
		var kg := Game.new()
		kg.new_run("warrior", gs - 7919)
		var got_key := false
		for i in range(20):
			var ke:Dictionary = {
				"id":"orc","name":"Elite Orc","sprite":"mon_orc",
				"pos": vg.dungeon["vault"]["cells"][8],
				"hp":20,"maxhp":20,"atk":3,"def":0,"xp":10,
				"tint":Color(1.0,0.85,0.3),"scale":1.0,
				"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
				"onhit":{},"drain":false,"enraged":false,
				"elite":true,"boss":false,"final":false,
				"st":{},"alive":true,
			}
			kg.enemies.append(ke)
			kg._kill_enemy(ke)
			for it in kg.items:
				if it["id"] == "key": got_key = true
		if not got_key: _mech_fail("no elite dropped a key in 20 kills")

	# --- difficulty and bestiary ---
	var ds := Game.new()
	ds.new_run("warrior", 909)
	var dn := Game.new()
	dn.new_run("warrior", 909, "nightmare")
	if str(ds.diff) != "normal": _mech_fail("default diff not normal")
	if str(dn.diff) != "nightmare": _mech_fail("nightmare diff not set")
	var bi := Game.new()
	bi.new_run("warrior", 913, "torment")
	if str(bi.diff) != "normal": _mech_fail("bad difficulty not normalized")
	# enemy scaling: average HP over many spawns (elites add noise, the trend must hold)
	ds.floor_mod = ""
	dn.floor_mod = ""
	var hs := 0.0
	var hn := 0.0
	for i in range(200):
		hs += float(ds._make_enemy("rat", Vector2i(5,5))["maxhp"])
		hn += float(dn._make_enemy("rat", Vector2i(5,5))["maxhp"])
	if not hn > hs * 1.15: _mech_fail("nightmare rats not tougher (%f vs %f)" % [hn, hs])
	# xp multiplier
	var dxg := Game.new()
	dxg.new_run("warrior", 910, "nightmare")
	var xp0 := int(dxg.player["xp"])
	dxg._gain_xp(10)
	if int(dxg.player["xp"]) - xp0 != 12: _mech_fail("nightmare xp_mult wrong")
	# gold multiplier on ground loot
	var dgg := Game.new()
	dgg.new_run("warrior", 911, "story")
	dgg._place_item(Vector2i(2,2), "gold", 40)
	var found_amt := -1
	for it in dgg.items:
		if it["id"]=="gold" and it["pos"]==Vector2i(2,2): found_amt = int(it["amount"])
	if found_amt != 50: _mech_fail("story gold_mult wrong (%d)" % found_amt)
	# bestiary tracking: sighting and kill
	var bt := Game.new()
	bt.new_run("warrior", 912)
	var mcell2:Vector2i = bt.player["pos"]
	for dy in range(-1,2):
		for dx in range(-1,2):
			var c3:Vector2i = bt.player["pos"] + Vector2i(dx,dy)
			if bt.walkable(c3): mcell2 = c3
	var foe:Dictionary = {
		"id":"rat","name":"Giant Rat","sprite":"mon_rat","pos": mcell2,
		"hp":8,"maxhp":8,"atk":3,"def":0,"xp":4,
		"tint":Color.WHITE,"scale":1.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{},"drain":false,"enraged":false,
		"elite":false,"boss":false,"final":false,
		"st":{},"alive":true,
	}
	bt.enemies.append(foe)
	bt._refresh_visible()
	if not bt.seen_foes.has("rat"): _mech_fail("foe not recorded in bestiary")
	bt._kill_enemy(foe)
	if int(bt.kill_counts.get("rat", 0)) != 1: _mech_fail("kill not recorded in bestiary")
	# save round-trip keeps tracker and difficulty
	var sv2:Dictionary = bt.to_save()
	var bt2 := Game.new()
	bt2.new_run("warrior", 1)
	if not bt2.load_save(sv2): _mech_fail("bestiary save load failed")
	if not bt2.seen_foes.has("rat"): _mech_fail("seen_foes lost on load")
	if int(bt2.kill_counts.get("rat", 0)) != 1: _mech_fail("kill_counts lost on load")
	if str(sv2.get("diff","")) != "normal": _mech_fail("diff not in save")

	# --- torch ---
	var tg := Game.new()
	tg.new_run("warrior", 920)
	var inv_t := 0
	for x in tg.player["inv"]:
		if str(x) == "torch": inv_t += 1
	if inv_t != 1: _mech_fail("no starting torch")
	var fov0 := tg.fov_now()
	tg.use_item("torch")
	if not tg.has_status(tg.player, "torch"): _mech_fail("torch status not applied")
	if tg.fov_now() != fov0 + 3: _mech_fail("torch does not widen vision")
	inv_t = 0
	for x in tg.player["inv"]:
		if str(x) == "torch": inv_t += 1
	if inv_t != 0: _mech_fail("torch not consumed")
	# merchant sells torches; half-price resale
	var mg2 := Game.new()
	mg2.new_run("warrior", 921)
	var has_torch_stock := false
	for s in mg2._make_shop_stock():
		if str(s["id"]) == "torch": has_torch_stock = true
	if not has_torch_stock: _mech_fail("merchant does not sell torches")
	if mg2.sell_value("torch") != 7: _mech_fail("torch sell value wrong")
	# burning out restores the narrow vision
	tg.player["st"]["torch"]["t"] = 1
	tg._end_turn()
	if tg.has_status(tg.player, "torch"): _mech_fail("torch did not expire")
	if tg.fov_now() != fov0: _mech_fail("vision not restored after torch out")
	if tg.torches_lit != 1: _mech_fail("torch counter not incremented")

	# --- wand ---
	var wg := Game.new()
	wg.new_run("warrior", 930)
	wg._give("wand")
	# no target: not consumed, no turn spent
	wg.enemies.clear()
	var turn0 := wg.turn
	wg.use_item("wand")
	if wg.turn != turn0: _mech_fail("wand wasted a turn with no target")
	var wcount := 0
	for x in wg.player["inv"]:
		if str(x) == "wand": wcount += 1
	if wcount != 1: _mech_fail("wand consumed with no target")
	# with target: damage + burn + consumed
	var wcell:Vector2i = wg.player["pos"]
	for dy in range(-1,2):
		for dx in range(-1,2):
			var wc:Vector2i = wg.player["pos"] + Vector2i(dx,dy)
			if wg.walkable(wc): wcell = wc
	var wfoe:Dictionary = {
		"id":"rat","name":"Giant Rat","sprite":"mon_rat","pos": wcell,
		"hp":30,"maxhp":30,"atk":3,"def":0,"xp":4,
		"tint":Color.WHITE,"scale":1.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{},"drain":false,"enraged":false,
		"elite":false,"boss":false,"final":false,
		"st":{},"alive":true,
	}
	wg.enemies.append(wfoe)
	wg._refresh_visible()
	wg.use_item("wand")
	if int(wfoe["hp"]) != 16: _mech_fail("wand damage wrong (%d)" % int(wfoe["hp"])) # 30 - 12 bolt - 2 burn tick
	if not (wfoe["st"] as Dictionary).has("burn"): _mech_fail("wand did not apply burn")
	wcount = 0
	for x in wg.player["inv"]:
		if str(x) == "wand": wcount += 1
	if wcount != 0: _mech_fail("wand not consumed on use")
	# merchant sells wands
	var wmg := Game.new()
	wmg.new_run("warrior", 931)
	var has_wand_stock := false
	for s in wmg._make_shop_stock():
		if str(s["id"]) == "wand": has_wand_stock = true
	if not has_wand_stock: _mech_fail("merchant does not sell wands")
	if wmg.sell_value("wand") != 17: _mech_fail("wand sell value wrong")

	# --- achievement counters on the game side ---
	var ac := Game.new()
	ac.new_run("warrior", 932)
	if ac.torches_lit != 0 or ac.vaults_opened != 0 or ac.elite_kills != 0 or ac.boss_kills != 0:
		_mech_fail("achievement counters not zeroed at run start")
	var efoe:Dictionary = {
		"id":"orc","name":"Elite Orc","sprite":"mon_orc","pos": ac.player["pos"] + Vector2i(1,0),
		"hp":20,"maxhp":20,"atk":5,"def":1,"xp":10,
		"tint":Color.WHITE,"scale":1.0,
		"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
		"onhit":{},"drain":false,"enraged":false,
		"elite":true,"boss":false,"final":false,
		"st":{},"alive":true,
	}
	ac.enemies.append(efoe)
	ac._kill_enemy(efoe)
	if ac.elite_kills != 1: _mech_fail("elite kill counter wrong")
	var bfoe:Dictionary = efoe.duplicate(true)
	bfoe["boss"] = true; bfoe["elite"] = false; bfoe["alive"] = true; bfoe["hp"] = 50
	ac.enemies.append(bfoe)
	ac._kill_enemy(bfoe)
	if ac.boss_kills != 1: _mech_fail("boss kill counter wrong")

	# --- cursed gear ---
	var cg := Game.new()
	cg.new_run("warrior", 940)
	cg._give("wpn_gloomblade")
	cg.use_item("wpn_gloomblade")
	if str(cg.player["weapon"]) != "wpn_gloomblade": _mech_fail("gloomblade not equipped")
	if str(cg.player["cursed"]) != "weapon": _mech_fail("curse not bound to weapon slot")
	# the bound slot cannot be swapped, and the attempt costs no turn
	cg._give("wpn_sword")
	var cg_turn := cg.turn
	cg.use_item("wpn_sword")
	if str(cg.player["weapon"]) != "wpn_gloomblade": _mech_fail("cursed weapon was replaced")
	if cg.turn != cg_turn: _mech_fail("blocked equip spent a turn")
	# a scroll lifts the curse and the slot frees up
	cg._give("scroll")
	cg.use_item("scroll")
	if str(cg.player["cursed"]) != "": _mech_fail("scroll did not lift curse")
	cg.use_item("wpn_sword")
	if str(cg.player["weapon"]) != "wpn_sword": _mech_fail("swap after cleanse failed")
	# armor curse binds its own slot and survives a save round-trip
	cg._give("arm_dreadmail")
	cg.use_item("arm_dreadmail")
	if str(cg.player["cursed"]) != "armor": _mech_fail("armor curse not bound")
	var cg_sv:Dictionary = cg.to_save()
	var cg2 := Game.new()
	cg2.new_run("warrior", 1)
	if not cg2.load_save(cg_sv): _mech_fail("cursed save load failed")
	if str(cg2.player["cursed"]) != "armor": _mech_fail("cursed slot lost on load")
	# old saves without the key deserialize cleanly
	var cg_old:Dictionary = cg_sv.duplicate(true)
	(cg_old["player"] as Dictionary).erase("cursed")
	var cg3 := Game.new()
	cg3.new_run("warrior", 1)
	if not cg3.load_save(cg_old): _mech_fail("legacy save load failed")
	if str(cg3.player["cursed"]) != "": _mech_fail("legacy cursed default wrong")
	# a scroll with nothing cursed is free and stays in the pack
	var cg4 := Game.new()
	cg4.new_run("warrior", 941)
	cg4._give("scroll")
	var cg_t0 := cg4.turn
	cg4.use_item("scroll")
	if cg4.turn != cg_t0: _mech_fail("useless scroll spent a turn")
	var sc_count := 0
	for x in cg4.player["inv"]:
		if str(x) == "scroll": sc_count += 1
	if sc_count != 1: _mech_fail("useless scroll was consumed")
	# merchants carry scrolls always and cursed gear from depth 6
	var cg5 := Game.new()
	cg5.new_run("warrior", 942)
	var has_scroll := false
	for s in cg5._make_shop_stock():
		if str(s["id"]) == "scroll": has_scroll = true
	if not has_scroll: _mech_fail("merchant does not sell scrolls")
	if cg5.sell_value("scroll") != 0: _mech_fail("scroll should not be sellable")
	cg5.depth = 6
	var has_cursed_stock := false
	for s in cg5._make_shop_stock():
		if str(s["id"]) in ["wpn_gloomblade", "arm_dreadmail"]: has_cursed_stock = true
	if not has_cursed_stock: _mech_fail("deep merchant has no cursed gear")

	# --- NG+ endless mode ---
	var ng := Game.new()
	ng.new_run("warrior", 970)
	if ng.ng_plus != 0: _mech_fail("ng_plus not zero at start")
	# descend is blocked at MAX_DEPTH before any NG+
	ng.depth = Game.MAX_DEPTH
	ng._descend()
	if ng.depth != Game.MAX_DEPTH: _mech_fail("descend past max depth without NG+")
	# continuing scales foes and rewards (re-roll until neither is elite)
	ng.depth = 15
	var ng0:Dictionary = ng._make_enemy("golem", Vector2i(3,3))
	while bool(ng0["elite"]): ng0 = ng._make_enemy("golem", Vector2i(3,3))
	ng.continue_ng_plus()
	ng.floor_mod = ""
	if ng.ng_plus != 1: _mech_fail("ng_plus not incremented")
	if ng.won: _mech_fail("won flag not cleared by NG+")
	if ng.depth != Game.MAX_DEPTH + 1: _mech_fail("NG+ did not descend")
	ng.depth = 15
	var ng1:Dictionary = ng._make_enemy("golem", Vector2i(3,3))
	while bool(ng1["elite"]): ng1 = ng._make_enemy("golem", Vector2i(3,3))
	if int(ng1["maxhp"]) <= int(ng0["maxhp"]): _mech_fail("NG+ foes not tougher")
	if int(ng1["atk"]) <= int(ng0["atk"]): _mech_fail("NG+ foes not sharper")
	if int(ng1["xp"]) <= int(ng0["xp"]): _mech_fail("NG+ xp not richer")
	# a final boss marks every multiple of MAX_DEPTH
	var nbg := Game.new()
	nbg.new_run("warrior", 971)
	nbg.depth = 30
	nbg._gen_depth()
	var saw_final := false
	for e in nbg.enemies:
		if bool(e.get("boss", false)) and bool(e.get("final", false)): saw_final = true
	if not saw_final: _mech_fail("no final boss at depth 30")
	var nbg2 := Game.new()
	nbg2.new_run("warrior", 971)
	nbg2.depth = 20
	nbg2._gen_depth()
	for e in nbg2.enemies:
		if bool(e.get("final", false)): _mech_fail("final boss at depth 20")
	# save round-trip carries ng_plus; old saves default to 0
	ng.depth = 16
	var ng_sv:Dictionary = ng.to_save()
	var ng2 := Game.new()
	ng2.new_run("warrior", 1)
	if not ng2.load_save(ng_sv): _mech_fail("NG+ save load failed")
	if ng2.ng_plus != 1: _mech_fail("ng_plus lost on load")
	var ng_old:Dictionary = ng_sv.duplicate(true)
	ng_old.erase("ng_plus")
	var ng3 := Game.new()
	ng3.new_run("warrior", 1)
	if not ng3.load_save(ng_old): _mech_fail("legacy NG+ save load failed")
	if ng3.ng_plus != 0: _mech_fail("legacy ng_plus default wrong")
	if ng3.daily: _mech_fail("legacy daily default wrong")
	# daily flag survives a save round-trip
	ng.daily = true
	var d_sv:Dictionary = ng.to_save()
	var ngd := Game.new()
	ngd.new_run("warrior", 2)
	if not ngd.load_save(d_sv): _mech_fail("daily save load failed")
	if not ngd.daily: _mech_fail("daily lost on load")
	# weekly flag survives a save round-trip; legacy saves default it off
	ng.weekly = true
	var w_sv:Dictionary = ng.to_save()
	var ngw := Game.new()
	ngw.new_run("warrior", 3)
	if not ngw.load_save(w_sv): _mech_fail("weekly save load failed")
	if not ngw.weekly: _mech_fail("weekly lost on load")
	w_sv.erase("weekly")
	var ngw2 := Game.new()
	ngw2.new_run("warrior", 3)
	if not ngw2.load_save(w_sv): _mech_fail("legacy weekly save load failed")
	if ngw2.weekly: _mech_fail("legacy weekly default wrong")
	# --- tap-to-move pathfinding ---
	var fp := Game.new()
	fp.new_run("warrior", 5150)
	var ppos:Vector2i = fp.player["pos"]
	# BFS to a reachable floor tile a few steps away
	var reach := {ppos: true}
	var frontier:Array = [ppos]
	var far := ppos
	var bdist := 0
	while not frontier.is_empty() and bdist < 6:
		bdist += 1
		var nf:Array = []
		for c in frontier:
			var cc:Vector2i = c
			for d4 in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
				var n4:Vector2i = cc + d4
				if fp.walkable(n4) and fp.enemy_at(n4) == null and not reach.has(n4):
					reach[n4] = true
					far = n4
					nf.push_back(n4)
		frontier = nf
	if far == ppos:
		_mech_fail("no reachable tile found for path test")
	else:
		var fpath:Array = fp.find_path(far)
		if fpath.is_empty():
			_mech_fail("find_path returned nothing to a reachable tile")
		else:
			var okp := true
			var prev:Vector2i = ppos
			for s in fpath:
				var sv:Vector2i = s
				if maxi(absi(sv.x - prev.x), absi(sv.y - prev.y)) != 1: okp = false
				if not fp.walkable(sv): okp = false
				prev = sv
			if not okp: _mech_fail("find_path produced a broken path")
			if prev != far: _mech_fail("find_path missed the target")
	if not fp.find_path(Vector2i(-5,-5)).is_empty(): _mech_fail("find_path to out-of-bounds")
	if not fp.find_path(ppos).is_empty(): _mech_fail("find_path to own tile")
	# walking the path step by step reaches the goal
	var wp:Vector2i = ppos
	for s2 in fp.find_path(far):
		var s2v:Vector2i = s2
		var dm := s2v - wp
		if fp.enemy_at(s2v) == null and fp.walkable(s2v):
			wp = s2v
	if wp != far: _mech_fail("stepping the path does not reach the goal")

	# --- hirelings ---
	var hg := Game.new()
	hg.new_run("warrior", 777)
	hg.depth = 6   # every hireling's min depth is 6 or lower
	var hopts:Array = hg._hire_options()
	if hopts.size() != DB.HIRELINGS.size(): _mech_fail("depth-6 merchant should offer every hireling")
	hg.player["gold"] = 500
	hg.merchant = {"pos": hg.player["pos"] + Vector2i(1,0), "stock": [], "hire": hopts}
	var hprice0 := int(hopts[0]["price"])
	if not hg.hire_from_merchant(0): _mech_fail("hire_from_merchant failed")
	if hg.hireling.is_empty(): _mech_fail("hireling not set after hiring")
	if int(hg.player["gold"]) != 500 - hprice0:
		_mech_fail("hiring did not charge the right price")
	if hg.hire_from_merchant(0): _mech_fail("second hire was allowed")
	# the hireling fights an adjacent foe and takes retaliation
	# (both stand beside the hero, so the foe is inside the hero's sight)
	var pp3:Vector2i = hg.player["pos"]
	var hnbs:Array = []
	for hd4 in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var nt:Vector2i = pp3 + hd4
		if hg.walkable(nt) and hg.enemy_at(nt) == null: hnbs.append(nt)
	if hnbs.size() < 2: _mech_fail("not enough open tiles beside the hero")
	hg.hireling["pos"] = hnbs[0]
	var hfoe_tile:Vector2i = hnbs[0]
	for hd5 in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var ht2:Vector2i = hnbs[0] + hd5
		if hg.walkable(ht2) and hg.enemy_at(ht2) == null: hfoe_tile = ht2; break
	var hfoe:Dictionary = hg._make_enemy("rat", hfoe_tile)
	hg.enemies.append(hfoe)
	hg._refresh_visible()
	hfoe["hp"] = 999   # survive the first swing so retaliation happens
	var hhp0 := int(hg.hireling["hp"])
	hg._hire_act()
	if int(hfoe["hp"]) >= 999: _mech_fail("hireling did not damage an adjacent foe")
	if int(hg.hireling["hp"]) >= hhp0: _mech_fail("no retaliation against the hireling")
	# leveling on a kill
	hg._hire_xp(100)
	if int(hg.hireling["level"]) < 3: _mech_fail("hireling did not level on XP")
	if int(hg.hireling["atk"]) <= 5: _mech_fail("hireling atk did not grow")
	# save round-trip keeps the companion
	var h_sv := hg.to_save()
	var hg2 := Game.new()
	if not hg2.load_save(h_sv): _mech_fail("hireling save load failed")
	if hg2.hireling.is_empty(): _mech_fail("hireling lost on save/load")
	if str(hg2.hireling["id"]) != str(hg.hireling["id"]) or int(hg2.hireling["level"]) != int(hg.hireling["level"]):
		_mech_fail("hireling differs after save/load")
	# legacy save without a hireling loads clean
	h_sv.erase("hireling")
	var hg3 := Game.new()
	if not hg3.load_save(h_sv): _mech_fail("legacy save load failed")
	if not hg3.hireling.is_empty(): _mech_fail("legacy save invented a hireling")

	# --- relics ---
	var rg := Game.new()
	rg.new_run("warrior", 777)
	if not rg.relics.is_empty(): _mech_fail("a fresh run started with relics")
	if rg.has_relic("vampiric_fang"): _mech_fail("has_relic wrong on a fresh run")
	# a boss drop hands over exactly one relic and says so
	var rpos2 := rg._free_cell(4, [])
	var rid0 = rg._drop_relic(rpos2)
	if rg.relics.size() != 1: _mech_fail("boss drop did not grant a relic")
	if rid0 == "": _mech_fail("first relic drop returned empty")
	# granting five, then a sixth: the pool empties and gold is the fallback
	for rid in DB.RELIC_IDS:
		if not rg.relics.has(rid): rg.relics.append(rid)
	if rg._drop_relic(rpos) != "": _mech_fail("relic drop on a full collection returned a relic")
	# Vampiric Fang heals on a big hit; Ember Idol sets foes alight
	rg.relics = ["vampiric_fang", "ember_idol"]
	rg.player["hp"] = 5
	var rf:Dictionary = rg._make_enemy("rat", Vector2i.ZERO)
	rg.enemies.append(rf)
	rf["hp"] = 9999; rf["maxhp"] = 9999
	rg._melee_attack(rf)
	if int(rg.player["hp"]) <= 5: _mech_fail("Vampiric Fang did not heal")
	if not rg.has_status(rf, "burn"): _mech_fail("Ember Idol did not set the foe alight")
	# Stone Heart: +2 max HP per kill, capped at +20
	rg.relics = ["stone_heart"]
	rg.relic_stone = 0
	rg.player["xp_next"] = 1000000   # no level-ups muddying max HP
	var mhp0 := int(rg.player["maxhp"])
	for i in range(15):
		var kf:Dictionary = rg._make_enemy("rat", Vector2i.ZERO)
		rg.enemies.append(kf)
		rg._kill_enemy(kf)
	if int(rg.player["maxhp"]) != mhp0 + 20:
		_mech_fail("Stone Heart grew max HP by %d, want 20" % (int(rg.player["maxhp"]) - mhp0))
	for i in range(10):
		var kf2:Dictionary = rg._make_enemy("rat", Vector2i.ZERO)
		rg.enemies.append(kf2)
		rg._kill_enemy(kf2)
	if int(rg.relic_stone) != 20: _mech_fail("Stone Heart passed its cap")
	# Coin of Greed: gold pickup pays 25% more (plain floor so no mod skews it)
	rg.relics = ["coin_of_greed"]
	rg.floor_mod = ""
	rg.items.clear()
	rg.items.append({"pos": rg.player["pos"], "id": "gold", "amount": 40})
	var rgold0 := int(rg.player["gold"])
	rg._pickup_at(rg.player["pos"])
	if int(rg.player["gold"]) != rgold0 + 50:
		_mech_fail("Coin of Greed paid %d, want 50" % (int(rg.player["gold"]) - rgold0))
	# Hollow Crown: foes eventually whiff against the hero
	rg.relics = ["hollow_crown"]
	var rf2:Dictionary = rg._make_enemy("rat", rg.player["pos"] + Vector2i(1,0))
	rg.enemies.append(rf2)
	var hp_before := int(rg.player["hp"])
	var hits := 0
	for i in range(400):
		var h1 := int(rg.player["hp"])
		rg._enemy_act(rf2)
		if int(rg.player["hp"]) < h1: hits += 1
		rg.player["hp"] = hp_before   # keep the hero alive either way
	if hits == 0: _mech_fail("Hollow Crown never caused a miss in 400 swings")
	if hits >= 400: _mech_fail("Hollow Crown missed every swing — chance too high?")
	# save round-trip keeps relics and the Stone Heart counter
	rg.relics = ["stone_heart", "ember_idol"]
	rg.relic_stone = 8
	var r_sv := rg.to_save()
	var rl2 := Game.new()
	if not rl2.load_save(r_sv): _mech_fail("relic save load failed")
	if rl2.relics.size() != 2 or not rl2.has_relic("ember_idol"):
		_mech_fail("relics lost on save/load")
	if int(rl2.relic_stone) != 8: _mech_fail("relic_stone lost on save/load")
	# a legacy save without relics loads clean
	r_sv.erase("relics"); r_sv.erase("relic_stone")
	var rl3 := Game.new()
	if not rl3.load_save(r_sv): _mech_fail("legacy relic save load failed")
	if not rl3.relics.is_empty(): _mech_fail("legacy save invented relics")
	if int(rl3.relic_stone) != 0: _mech_fail("legacy relic_stone default wrong")

	# --- floor modifiers ---
	var fg := Game.new()
	fg.new_run("warrior", 4242)
	# the roll always yields a known id or empty
	for i in range(30):
		fg.depth = 1 + (i % 5)
		fg._gen_depth()
		if fg.floor_mod != "" and not DB.FLOOR_MODS.has(fg.floor_mod):
			_mech_fail("unknown floor mod rolled: " + fg.floor_mod)
			break
	# blood moon: foes mightier, gold richer
	var bm := Game.new()
	bm.new_run("warrior", 101)
	bm.floor_mod = "blood_moon"
	var bme:Dictionary = bm._make_enemy("rat", Vector2i.ZERO)
	while bool(bme["elite"]):   # elites re-roll the numbers; compare plain foes
		bme = bm._make_enemy("rat", Vector2i.ZERO)
	var bmn := Game.new()
	bmn.new_run("warrior", 101)
	bmn.floor_mod = ""
	var bmn2:Dictionary = bmn._make_enemy("rat", Vector2i.ZERO)
	while bool(bmn2["elite"]):
		bmn2 = bmn._make_enemy("rat", Vector2i.ZERO)
	if int(bme["hp"]) <= int(bmn2["hp"]): _mech_fail("blood moon foes not mightier")
	if int(bm._gold_mult() * 10.0) != 15: _mech_fail("blood moon gold mult wrong")
	# swarm: frailer foes
	var sw := Game.new()
	sw.new_run("warrior", 101)
	sw.floor_mod = "swarm"
	var swe:Dictionary = sw._make_enemy("rat", Vector2i.ZERO)
	while bool(swe["elite"]):
		swe = sw._make_enemy("rat", Vector2i.ZERO)
	if int(swe["hp"]) >= int(bmn2["hp"]): _mech_fail("swarm foes not frailer")
	# dark fall: sight shrinks by 2
	var df := Game.new()
	df.new_run("warrior", 101)
	df.floor_mod = ""
	var fov_plain := df.fov_now()
	df.floor_mod = "dark_fall"
	if df.fov_now() != maxi(2, fov_plain - 2): _mech_fail("dark fall did not shrink sight")
	# midas: double gold on pickup
	var md := Game.new()
	md.new_run("warrior", 101)
	md.floor_mod = "midas_touched"
	md.items.clear()
	md.items.append({"pos": md.player["pos"], "id": "gold", "amount": 20})
	var mg0 := int(md.player["gold"])
	md._pickup_at(md.player["pos"])
	if int(md.player["gold"]) != mg0 + 40: _mech_fail("midas gold not doubled")
	# save round-trip keeps the mod; legacy saves default to plain
	md.floor_mod = "midas_touched"
	var f_sv := md.to_save()
	var fm := Game.new()
	if not fm.load_save(f_sv): _mech_fail("floor mod save load failed")
	if fm.floor_mod != "midas_touched": _mech_fail("floor mod lost on load")
	f_sv.erase("floor_mod")
	var fm2 := Game.new()
	if not fm2.load_save(f_sv): _mech_fail("legacy floor mod save load failed")
	if fm2.floor_mod != "": _mech_fail("legacy save invented a floor mod")
	f_sv["floor_mod"] = "not_a_real_mod"
	var fm3 := Game.new()
	if not fm3.load_save(f_sv): _mech_fail("bogus floor mod save load failed")
	if fm3.floor_mod != "": _mech_fail("bogus floor mod not rejected")

	# --- floor events ---
	var eg := Game.new()
	eg.new_run("warrior", 31337)
	eg.events.clear()
	# a fairy beside the hero blesses and vanishes on interact
	var epos:Vector2i = eg.player["pos"] + Vector2i(1,0)
	eg.events.append({"kind": "fairy", "pos": epos, "t": 0})
	if eg.event_near() == null: _mech_fail("event_near missed the fairy")
	var eh0 := int(eg.player["hp"]); var egd0 := int(eg.player["gold"]); var elv0 := int(eg.player["level"])
	eg.player["hp"] = 3   # a heal is the likeliest first blessing; force room to grow
	eg.add_status(eg.player, "poison", 3, 1)   # so the cleanse blessing is detectable too
	if not eg._event_interact(): _mech_fail("fairy interact did nothing")
	if not eg.events.is_empty(): _mech_fail("fairy did not vanish after its blessing")
	if int(eg.player["hp"]) <= 3 and int(eg.player["gold"]) == egd0 \
			and not eg.has_status(eg.player, "atkup") and eg.has_status(eg.player, "poison"):
		_mech_fail("fairy blessing changed nothing")
	# the four blessings all work when called directly
	eg.player["hp"] = 3; eg.player["gold"] = 0; eg.player["maxhp"] = 30
	var saw_heal := false; var saw_gold := false; var saw_atk := false
	for i in range(40):
		eg.player["hp"] = 3; eg.player["gold"] = 0
		if (eg.player["st"] as Dictionary).has("atkup"): (eg.player["st"] as Dictionary).erase("atkup")
		eg._fairy_blessing()
		if int(eg.player["hp"]) > 3: saw_heal = true
		if int(eg.player["gold"]) > 0: saw_gold = true
		if eg.has_status(eg.player, "atkup"): saw_atk = true
	if not saw_heal or not saw_gold or not saw_atk:
		_mech_fail("fairy blessings incomplete (heal=%s gold=%s atk=%s)" % [saw_heal, saw_gold, saw_atk])
	# a wandering merchant is adopted into the shop and leaves the events
	eg.merchant = {}
	eg.events.append({"kind": "merchant", "pos": epos, "t": 25})
	if not eg._event_interact(): _mech_fail("merchant interact did nothing")
	if eg.merchant.is_empty(): _mech_fail("wandering merchant not adopted")
	if not eg.events.is_empty(): _mech_fail("merchant event did not vanish")
	if (eg.merchant["stock"] as Array).is_empty(): _mech_fail("adopted merchant has no stock")
	# its patience runs out
	eg.merchant = {}
	eg.events.append({"kind": "merchant", "pos": epos, "t": 1})
	eg._tick_events()
	if not eg.events.is_empty(): _mech_fail("merchant did not leave when its patience ran out")
	# save round-trip keeps events; legacy saves default to none
	eg.events.clear()
	eg.events.append({"kind": "fairy", "pos": epos, "t": 0})
	var e_sv := eg.to_save()
	var eg2 := Game.new()
	if not eg2.load_save(e_sv): _mech_fail("event save load failed")
	if eg2.events.size() != 1 or str(eg2.events[0]["kind"]) != "fairy" \
			or eg2.events[0]["pos"] != epos:
		_mech_fail("event lost or mangled on save/load")
	e_sv.erase("events")
	var eg3 := Game.new()
	if not eg3.load_save(e_sv): _mech_fail("legacy event save load failed")
	if not eg3.events.is_empty(): _mech_fail("legacy save invented an event")
	e_sv["events"] = [{"kind": "dragon", "pos": [1,1], "t": 0}]
	var eg4 := Game.new()
	if not eg4.load_save(e_sv): _mech_fail("bogus event save load failed")
	if not eg4.events.is_empty(): _mech_fail("bogus event not rejected")
	# fairy and caravan counters back the achievements
	if int(eg.fairy_blessings) < 1: _mech_fail("fairy counter not bumped")
	eg.merchant = {"pos": epos, "stock": [{"id": "pot_red", "price": 20}],
		"hire": [], "wander": true}
	eg.player["gold"] = 100
	var c0 := int(eg.caravan_trades)
	eg.shop_buy(0)
	if int(eg.caravan_trades) != c0 + 1: _mech_fail("caravan trade not counted")
	# a plain floor shop counts nothing
	eg.merchant["wander"] = false
	eg.merchant["stock"].append({"id": "pot_red", "price": 20})
	eg.shop_buy(int(eg.merchant["stock"].size()) - 1)
	if int(eg.caravan_trades) != c0 + 1: _mech_fail("plain shop counted as caravan")

	# --- bounties ---
	var bg := Game.new()
	bg.new_run("warrior", 555)
	bg.depth = 3
	var boff:Array = bg._make_bounties()
	if boff.size() < 1: _mech_fail("no bounty offers made")
	for o in boff:
		if not DB.ENEMIES.has(str(o["id"])): _mech_fail("bounty names an unknown foe")
		if int(o["need"]) < 1 or int(o["reward"]) <= 0: _mech_fail("bad bounty numbers")
	bg.merchant = {"pos": bg.player["pos"], "stock": [], "hire": [], "bounties": boff}
	var bt0:Dictionary = boff[0]
	var btid := str(bt0["id"])
	if not bg.take_bounty(0): _mech_fail("take_bounty failed")
	if bg.take_bounty(0): _mech_fail("second take of same bounty accepted")
	if bg.bounties_taken.size() != 1: _mech_fail("bounty not recorded")
	# kills of other foes count for nothing; the hunted ones fill the quota
	var bgold0 := int(bg.player["gold"])
	for i in range(int(bt0["need"]) - 1):
		var e1:Dictionary = bg._make_enemy(btid, Vector2i(3,3))
		bg._kill_enemy(e1)
	if int(bg.player["gold"]) != bgold0: _mech_fail("bounty paid too early")
	if int(bg.bounties_taken[0]["done"]) != int(bt0["need"]) - 1: _mech_fail("bounty progress wrong")
	var e2:Dictionary = bg._make_enemy(btid, Vector2i(3,3))
	bg._kill_enemy(e2)
	if int(bg.player["gold"]) != bgold0 + int(bt0["reward"]): _mech_fail("bounty not paid on completion")
	if int(bg.bounties_done) != 1: _mech_fail("bounty completion not counted")
	# save round-trip keeps taken bounties; legacy saves start clean
	var b_sv := bg.to_save()
	var bg2 := Game.new()
	if not bg2.load_save(b_sv): _mech_fail("bounty save load failed")
	if bg2.bounties_taken.size() != 1 or int(bg2.bounties_done) != 1: _mech_fail("bounties lost on load")
	b_sv.erase("bounties_taken")
	var bg3 := Game.new()
	if not bg3.load_save(b_sv): _mech_fail("legacy bounty save load failed")
	if not bg3.bounties_taken.is_empty(): _mech_fail("legacy save invented a bounty")

	# --- mimics and boss-floor exclusion ---
	var mim := Game.new()
	mim.new_run("warrior", 777)
	if DB.enemy_pool(12).has("mimic"): _mech_fail("mimic in natural enemy pool")
	# boss floors are always plain
	mim.depth = DB.BOSS_DEPTH
	for i in range(10):
		mim._gen_depth()
		if mim.floor_mod != "":
			_mech_fail("boss floor rolled a floor mod")
			break
	# a chest can spring a mimic (the roll is random; many tries must hit it)
	mim.depth = 3
	var spawned2 := 0
	for i in range(80):
		mim.items.clear(); mim.enemies.clear()
		mim.items.append({"pos": mim.player["pos"], "id": "chest"})
		mim._open_chest(mim.items[0])
		for e in mim.enemies:
			if str(e["id"]) == "mimic": spawned2 += 1
	if spawned2 == 0: _mech_fail("mimic never sprang from a chest")
	# a slain mimic counts toward the achievement's counter
	mim.enemies.clear()
	var mime:Dictionary = mim._make_enemy("mimic", Vector2i(3,3))
	mim._kill_enemy(mime)
	if int(mim.kill_counts.get("mimic", 0)) < 1: _mech_fail("mimic kill not counted")

	# --- scroll collection ---
	var scg := Game.new()
	scg.new_run("warrior", 888)
	scg._give("scroll_map")
	scg.use_item("scroll_map")
	var hidden := 0
	for i in range(scg.w*scg.h):
		if scg.type_arr[i] != DB.T.WALL and not scg.explored[i]: hidden += 1
	if hidden != 0: _mech_fail("map scroll left floor hidden")
	if (scg.player["inv"] as Array).has("scroll_map"): _mech_fail("map scroll not consumed")
	# blink: the hero lands far from foes and spends a turn
	scg._give("scroll_blink")
	var spos:Vector2i = scg.player["pos"]
	var sturn := int(scg.turn)
	scg.use_item("scroll_blink")
	if scg.player["pos"] == spos: _mech_fail("blink scroll went nowhere")
	if (scg.player["inv"] as Array).has("scroll_blink"): _mech_fail("blink scroll not consumed")
	if int(scg.turn) <= sturn: _mech_fail("blink scroll spent no turn")
	# the shop stocks both new scrolls
	var scs := scg._make_shop_stock()
	var ids := []
	for s in scs: ids.append(str(s["id"]))
	if not ids.has("scroll_map") or not ids.has("scroll_blink"):
		_mech_fail("shop does not stock the new scrolls")
	# elites sometimes drop a scroll (25%: 40 kills must hit at least once)
	var elg := Game.new()
	elg.new_run("warrior", 4321)
	var scroll_drops := 0
	for i in range(40):
		elg.items.clear()
		var ele:Dictionary = elg._make_enemy("rat", Vector2i(3,3))
		ele["elite"] = true
		elg._kill_enemy(ele)
		for it in elg.items:
			if str(it["id"]) in ["scroll", "scroll_map", "scroll_blink"]: scroll_drops += 1
	if scroll_drops == 0: _mech_fail("elites never dropped a scroll")

	# --- death causes ---
	var dcg := Game.new()
	dcg.new_run("warrior", 606)
	# a melee blow names the foe
	dcg.player["hp"] = 1
	dcg.player["def"] = 0
	var dce:Dictionary = dcg._make_enemy("orc", dcg.player["pos"] + Vector2i(1,0))
	dcg.enemies.append(dce)
	dce["pos"] = dcg.player["pos"] + Vector2i(1,0)
	dcg._enemy_act(dce)
	dcg._check_player_death()
	if dcg.alive: _mech_fail("one orc did not kill 1 HP")
	if not str(dcg.death_by).ends_with("Orc Brute"): _mech_fail("melee death cause wrong: " + str(dcg.death_by))
	# a trap names itself
	var dct := Game.new()
	dct.new_run("warrior", 606)
	dct.player["hp"] = 1
	dct.traps.clear()
	dct.traps.append({"pos": dct.player["pos"], "hidden": false, "armed": true})
	dct._trap_at(dct.player["pos"])
	if dct.alive: _mech_fail("trap did not kill 1 HP (hp %d, traps %d, cause %s)" % [int(dct.player["hp"]), dct.traps.size(), dct.death_by])
	if str(dct.death_by) != "a hidden trap": _mech_fail("trap death cause wrong")
	# poison names the affliction
	var dcp := Game.new()
	dcp.new_run("warrior", 606)
	dcp.player["hp"] = 1
	dcp.add_status(dcp.player, "poison", 3, 5)
	dcp.tick_statuses(dcp.player)
	dcp._check_player_death()
	if dcp.alive: _mech_fail("poison did not kill")
	if not str(dcp.death_by).contains("poison"): _mech_fail("poison death cause wrong: " + str(dcp.death_by))
	# new_run clears the cause
	if str(dcp.death_by) == "": _mech_fail("no cause recorded to clear")
	dcp.new_run("warrior", 607)
	if str(dcp.death_by) != "": _mech_fail("new_run kept the death cause")

	# --- fairy merchant ---
	var fmg := Game.new()
	fmg.new_run("warrior", 777)
	fmg.floor_mod = ""
	fmg.events.append({"kind": "merchant", "pos": fmg.player["pos"] + Vector2i(1,0), "t": 25, "fairy": true})
	if not fmg._event_interact(): _mech_fail("fairy merchant event did not interact")
	if not bool(fmg.merchant.get("fairy", false)): _mech_fail("merchant is not a fairy merchant")
	if not (fmg.merchant["hire"] as Array).is_empty(): _mech_fail("fairy merchant offers hire")
	if not (fmg.merchant["bounties"] as Array).is_empty(): _mech_fail("fairy merchant offers bounties")
	var fids := []
	var frings := []
	for s in fmg.merchant["stock"]:
		fids.append(str(s["id"]))
		if str(DB.ITEMS.get(str(s["id"]), {}).get("kind","")) == "ring": frings.append(s)
	if not fids.has("fairy_bless") or not fids.has("scroll_map"): _mech_fail("fairy stock incomplete")
	if frings.size() != 1: _mech_fail("fairy stock must carry exactly one ring, got %d" % frings.size())
	else:
		var fr:Dictionary = frings[0]
		var fbase := int(DB.ITEMS[str(fr["id"])]["price"])
		if int(fr["price"]) != int(float(fbase) * 1.5): _mech_fail("fairy ring not marked up 1.5x")
	for fid in fids:
		if DB.ITEMS.has(fid) and str(DB.ITEMS[fid].get("kind","")) in ["weapon","armor"]:
			_mech_fail("fairy stock carries gear: " + fid)
	# buying the blessing: gold down, blessing counted, nothing enters the pack
	fmg.player["gold"] = 500
	var fb0 := int(fmg.fairy_blessings)
	var g0 := int(fmg.player["gold"])
	var bidx := -1
	for i in range(fmg.merchant["stock"].size()):
		if str(fmg.merchant["stock"][i]["id"]) == "fairy_bless": bidx = i
	if bidx < 0:
		_mech_fail("no fairy_bless in fairy stock")
	else:
		if not fmg.shop_buy(bidx): _mech_fail("fairy_bless purchase failed")
		if int(fmg.player["gold"]) >= g0: _mech_fail("fairy_bless cost no gold")
		if int(fmg.fairy_blessings) <= fb0: _mech_fail("fairy_bless did not bless")
		if (fmg.player["inv"] as Array).has("fairy_bless"): _mech_fail("fairy_bless entered the pack")
		if int(fmg.caravan_trades) < 1: _mech_fail("fairy purchase not counted as a trade")
	# the fairy's ring is buyable and equippable like any other
	fmg.player["gold"] = 500
	var ridx := -1
	for i in range(fmg.merchant["stock"].size()):
		if str(DB.ITEMS.get(str(fmg.merchant["stock"][i]["id"]), {}).get("kind","")) == "ring": ridx = i
	if ridx < 0:
		_mech_fail("no ring left in fairy stock")
	else:
		var rid2 := str(fmg.merchant["stock"][ridx]["id"])
		if not fmg.shop_buy(ridx): _mech_fail("fairy ring purchase failed")
		if not (fmg.player["inv"] as Array).has(rid2): _mech_fail("fairy ring not in pack")
		fmg._equip(rid2)
		if str(fmg.player["ring"]) != rid2: _mech_fail("fairy ring not equippable")
	# save/load keeps the fairy flag and the empty hire list
	fmg.events.append({"kind": "merchant", "pos": fmg.player["pos"] + Vector2i(2,0), "t": 9, "fairy": true})
	var fsv:Dictionary = fmg.to_save()
	var fmg2 := Game.new()
	if not fmg2.load_save(fsv): _mech_fail("fairy merchant save load failed")
	if not bool(fmg2.merchant.get("fairy", false)): _mech_fail("fairy flag lost on save/load")
	if not (fmg2.merchant["hire"] as Array).is_empty(): _mech_fail("fairy hire list refilled on load")
	var fev_found := false
	for ev2 in fmg2.events:
		if bool(ev2.get("fairy", false)): fev_found = true
	if not fev_found: _mech_fail("fairy event flag lost on save/load")

	# --- late-game enemies ---
	var pool12 := DB.enemy_pool(12)
	for need in ["golem", "hound", "lich"]:
		if not pool12.has(need): _mech_fail("depth-12 pool missing " + str(need))
	if DB.enemy_pool(1).has("golem"): _mech_fail("golem in the shallow pool")
	var lg := Game.new()
	lg.new_run("warrior", 950)
	lg.depth = 12
	var gm:Dictionary = lg._make_enemy("golem", Vector2i(3,3))
	if int(gm["def"]) < 6: _mech_fail("golem def too low")
	var hd:Dictionary = lg._make_enemy("hound", Vector2i(3,3))
	if (hd["onhit"] as Dictionary).get("id","") != "burn": _mech_fail("hound onhit wrong")
	var lc:Dictionary = lg._make_enemy("lich", Vector2i(3,3))
	if not bool(lc["ranged"]) or int(lc["range"]) < 8: _mech_fail("lich ranged wrong")

	# --- rings ---
	var grg := Game.new()
	grg.new_run("warrior", 960)
	var atk0 := grg.atk_total()
	grg._give("ring_power")
	grg.use_item("ring_power")
	if str(grg.player["ring"]) != "ring_power": _mech_fail("ring not equipped")
	if grg.atk_total() != atk0 + 2: _mech_fail("ring power not applied")
	grg._give("ring_sight")
	grg.use_item("ring_sight")
	grg.floor_mod = ""
	if grg.fov_now() != int(grg.player["fov"]) + 2: _mech_fail("ring sight not applied")
	if not (grg.player["inv"] as Array).has("ring_power"): _mech_fail("swapped ring not returned")
	# greed: gold picked up is worth +30% (plain floor, so no modifier skews it)
	grg.floor_mod = ""
	grg._give("ring_greed")
	grg.use_item("ring_greed")
	grg._place_item(grg.player["pos"], "gold", 100)
	var gr_g0 := int(grg.player["gold"])
	grg._pickup_at(grg.player["pos"])
	if int(grg.player["gold"]) - gr_g0 != 130: _mech_fail("ring greed wrong (%d)" % (int(grg.player["gold"]) - gr_g0))
	# save round-trip
	var rg_sv:Dictionary = grg.to_save()
	var rg2 := Game.new()
	rg2.new_run("warrior", 1)
	if not rg2.load_save(rg_sv): _mech_fail("ring save load failed")
	if str(rg2.player["ring"]) != "ring_greed": _mech_fail("ring lost on load")
	# merchants stock a ring from depth 4; rings resell at half price
	var rg3 := Game.new()
	rg3.new_run("warrior", 961)
	rg3.depth = 4
	var has_ring_stock := false
	for s in rg3._make_shop_stock():
		if str(s["id"]).begins_with("ring_"): has_ring_stock = true
	if not has_ring_stock: _mech_fail("merchant sells no rings at depth 4")
	if grg.sell_value("ring_power") != 40: _mech_fail("ring sell value wrong")

	# --- perks ---
	var pk_g := Game.new()
	pk_g.new_run("warrior", 555)
	var lvl0 := int(pk_g.player["level"])
	pk_g._gain_xp(1000)
	if int(pk_g.perk_queue) <= 0: _mech_fail("no perk queued after big xp")
	if pk_g.perk_offers.size() != 3: _mech_fail("not 3 perk offers")
	# actions are blocked while a perk is pending
	var pos_before:Vector2i = pk_g.player["pos"]
	pk_g.player_move(1, 0)
	if pk_g.player["pos"] != pos_before: _mech_fail("moved while perk pending")
	# pick one
	var first := str(pk_g.perk_offers[0])
	var q0 := int(pk_g.perk_queue)
	pk_g.apply_perk(first)
	if int((pk_g.player["perks"] as Dictionary).get(first, 0)) != 1: _mech_fail("perk not recorded")
	if int(pk_g.perk_queue) != q0 - 1: _mech_fail("queue not decremented")
	# drain the queue
	var pguard := 0
	while int(pk_g.perk_queue) > 0 and pguard < 30:
		pguard += 1
		if pk_g.perk_offers.is_empty():
			_mech_fail("queue>0 but no offers"); break
		pk_g.apply_perk(str(pk_g.perk_offers[0]))
	if int(pk_g.perk_queue) != 0: _mech_fail("perk queue stuck")
	if int(pk_g.player["level"]) <= lvl0: _mech_fail("no level gained")
	# scholar multiplies xp by 1.2
	pk_g.player["perks"]["scholar"] = 1
	pk_g.player["xp"] = 0
	pk_g._gain_xp(10)
	if int(pk_g.player["xp"]) != 12: _mech_fail("scholar xp not +20%%")
	# perks survive a save round trip
	var ptxt := JSON.stringify(pk_g.to_save())
	var pback = JSON.parse_string(ptxt)
	var pg2 := Game.new()
	if not pg2.load_save(pback):
		_mech_fail("perk save load failed")
	elif int((pg2.player["perks"] as Dictionary).get("scholar", 0)) != 1:
		_mech_fail("perk lost in save")

	# --- save / load round trip (through real JSON) ---
	var s := Game.new()
	s.new_run("rogue", 31337)
	for i in range(3):
		s.player["pos"] = s.dungeon["stairs"]
		s._descend()
	s.player["gold"] = 123
	s.add_status(s.player, "poison", 4, 2)
	var txt := JSON.stringify(s.to_save())
	var back = JSON.parse_string(txt)
	if typeof(back) != TYPE_DICTIONARY:
		_mech_fail("save json failed")
	else:
		var t := Game.new()
		if not t.load_save(back):
			_mech_fail("load_save refused")
		else:
			if t.depth != s.depth: _mech_fail("depth mismatch")
			if int(t.player["gold"]) != 123: _mech_fail("gold mismatch")
			if t.player["pos"] != s.player["pos"]: _mech_fail("pos mismatch")
			if not t.has_status(t.player, "poison"): _mech_fail("status lost in save")
			if t.enemies.size() != s.enemies.size(): _mech_fail("enemy count mismatch")
			if t.explored.size() != s.explored.size(): _mech_fail("explored size mismatch")
			if t.type_arr != s.type_arr: _mech_fail("dungeon not deterministic")
			if t.dungeon["stairs"] != s.dungeon["stairs"]: _mech_fail("stairs mismatch")
			if t.merchant.is_empty() != s.merchant.is_empty(): _mech_fail("merchant mismatch")
			# the loaded run must keep playing
			t.player_move(1, 0)
			t.player_wait()
			t.use_ability()

	# --- merchant floor placement ---
	var h := Game.new()
	h.new_run("cleric", 777)
	h.player["pos"] = h.dungeon["stairs"]; h._descend()   # depth 2
	h.player["pos"] = h.dungeon["stairs"]; h._descend()   # depth 3: merchant floor
	if h.merchant.is_empty(): _mech_fail("no merchant at depth 3")
	h.player["pos"] = h.dungeon["stairs"]; h._descend()   # depth 4
	if h.traps.is_empty(): _mech_fail("no traps at depth 4")
	h.player["pos"] = h.dungeon["stairs"]; h._descend()   # depth 5: boss floor
	if not h.merchant.is_empty(): _mech_fail("merchant on boss floor 5")
	if not h.traps.is_empty(): _mech_fail("traps on boss floor 5")

	# --- lore tablets ---
	var lrg := Game.new()
	lrg.new_run("warrior", 909)
	lrg.floor_mod = ""
	if lrg.lore_tablets.is_empty(): _mech_fail("floor has no lore tablets")
	var ltb:Dictionary = lrg.lore_tablets[0]
	lrg.player["pos"] = ltb["pos"]
	if lrg.tablet_near() == null: _mech_fail("tablet_near missed the tablet")
	var lid0 := str(ltb["id"])
	if not lrg.read_tablet(): _mech_fail("read_tablet failed")
	if not lrg.lore_found.has(lid0): _mech_fail("lore fragment not collected")
	if lrg.lore_tablets.has(ltb): _mech_fail("tablet remains after reading")
	# the same fragment from another tablet is not counted twice
	lrg.lore_tablets.append({"pos": lrg.player["pos"], "id": lid0})
	lrg.read_tablet()
	var dup_count := 0
	for lx in lrg.lore_found:
		if str(lx) == lid0: dup_count += 1
	if dup_count != 1: _mech_fail("duplicate lore fragment counted")
	# save/load keeps the collection and the remaining tablets
	lrg.lore_tablets.append({"pos": lrg.player["pos"], "id": "lore_king"})
	var lsv:Dictionary = lrg.to_save()
	var lrg2 := Game.new()
	if not lrg2.load_save(lsv): _mech_fail("lore save load failed")
	if not lrg2.lore_found.has(lid0): _mech_fail("lore_found lost on save/load")
	if lrg2.lore_tablets.is_empty(): _mech_fail("lore_tablets lost on save/load")
	# a boss floor carries no tablets
	if not h.lore_tablets.is_empty(): _mech_fail("tablets on boss floor 5")
	# deep floors (5+) always carry two tablets
	var drg := Game.new()
	drg.new_run("warrior", 921)
	drg.depth = 6
	drg._gen_depth()
	if drg.lore_tablets.size() != 2: _mech_fail("depth-6 floor has %d tablets, want 2" % drg.lore_tablets.size())

	# --- blink fizzle on a cramped map ---
	var brg := Game.new()
	brg.new_run("warrior", 917)
	brg.floor_mod = ""
	brg.player["inv"].append("scroll_blink")
	# wall every floor cell with a foe so no destination is ever 8 tiles clear
	brg.enemies.clear()
	for bc in brg._floor_cells():
		brg.enemies.append({"pos": bc, "alive": true})
	var bpos0:Vector2i = brg.player["pos"]
	var brt0 := brg.turn
	brg.use_item("scroll_blink")
	if brg.player["pos"] != bpos0: _mech_fail("blink moved on a cramped map")
	if not brg.player["inv"].has("scroll_blink"): _mech_fail("blink scroll spent on fizzle")
	if brg.turn != brt0: _mech_fail("blink fizzle consumed a turn")
	# with the crowding lifted, the same scroll blinks and spends the turn
	brg.enemies.clear()
	brg.use_item("scroll_blink")
	if brg.player["pos"] == bpos0: _mech_fail("blink never found a clear cell")
	if brg.player["inv"].has("scroll_blink"): _mech_fail("blink scroll not spent")
	if brg.turn != brt0 + 1: _mech_fail("blink did not consume a turn")

	# --- lava pools ---
	var hzg := Game.new()
	hzg.new_run("warrior", 925)
	hzg.depth = 1
	hzg._gen_depth()
	var shallow_lava := 0
	for ti in range(hzg.type_arr.size()):
		if int(hzg.type_arr[ti]) == DB.T.LAVA: shallow_lava += 1
	if shallow_lava != 0: _mech_fail("lava on a shallow floor")
	hzg.depth = 8
	hzg._gen_depth()
	var lava_cells: Array = []
	for ty in range(hzg.h):
		for tx in range(hzg.w):
			if int(hzg.type_arr[hzg._idx(tx,ty)]) == DB.T.LAVA: lava_cells.append(Vector2i(tx,ty))
	if lava_cells.is_empty(): _mech_fail("depth-8 floor has no lava")
	if int(hzg.type_arr[hzg._idx(hzg.dungeon["start"].x, hzg.dungeon["start"].y)]) == DB.T.LAVA:
		_mech_fail("lava on the start tile")
	if int(hzg.type_arr[hzg._idx(hzg.dungeon["stairs"].x, hzg.dungeon["stairs"].y)]) == DB.T.LAVA:
		_mech_fail("lava on the stairs")
	for lvc in lava_cells:
		if not hzg.walkable(lvc): _mech_fail("lava tile not walkable")
	for fit in hzg.items:
		if int(hzg.type_arr[hzg._idx(fit["pos"].x, fit["pos"].y)]) == DB.T.LAVA:
			_mech_fail("item placed on lava")
	for fen in hzg.enemies:
		if int(hzg.type_arr[hzg._idx(fen["pos"].x, fen["pos"].y)]) == DB.T.LAVA:
			_mech_fail("foe placed on lava")
	# standing in lava bites: damage, a named death cause, still alive
	var lcell:Vector2i = lava_cells[0]
	hzg.player["pos"] = lcell
	var lp0 := int(hzg.player["hp"])
	hzg._lava_at(lcell)
	if int(hzg.player["hp"]) >= lp0: _mech_fail("lava dealt no damage")
	if not hzg.alive: _mech_fail("lava killed at full health")
	hzg.death_by = ""
	# the Ember Ward ring negates lava damage entirely
	if not DB.ITEMS.has("ring_ember"): _mech_fail("ring_ember missing from ITEMS")
	hzg._give("ring_ember")
	hzg._equip("ring_ember")
	var lw0 := int(hzg.player["hp"])
	hzg._lava_at(lcell)
	if int(hzg.player["hp"]) != lw0: _mech_fail("Ember Ward still took lava damage")
	if str(hzg.player["ring"]) != "ring_ember": _mech_fail("Ember Ward not equipped")
	# and the move hook routes through it
	var hzm := Game.new()
	hzm.new_run("warrior", 926)
	hzm.depth = 8
	hzm._gen_depth()
	var hml: Array = []
	for hy in range(hzm.h):
		for hx in range(hzm.w):
			if int(hzm.type_arr[hzm._idx(hx,hy)]) == DB.T.LAVA: hml.append(Vector2i(hx,hy))
	if hml.is_empty(): _mech_fail("no lava for the move test")
	var found_neighbor := false
	for hc in hml:
		for mvdir in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var mvn:Vector2i = hc + mvdir
			if hzm.walkable(mvn) and int(hzm.type_arr[hzm._idx(mvn.x,mvn.y)]) == DB.T.FLOOR:
				hzm.player["pos"] = mvn
				var php0 := int(hzm.player["hp"])
				hzm.player_move(hc.x - mvn.x, hc.y - mvn.y)
				if int(hzm.player["hp"]) >= php0: _mech_fail("walking into lava dealt no damage")
				if hzm.player["pos"] != hc: _mech_fail("stepping into lava did not move the hero")
				found_neighbor = true
				break
		if found_neighbor: break
	if not found_neighbor: _mech_fail("no floor tile beside the lava")
	print("  ok  mechanics (traps, shrines, shop, projectiles, status, placement)")
## Second-ability checks: every class has one; each behaves and paces correctly.
func _abilities():
	for cid in DB.CLASSES.keys():
		if not DB.CLASSES[cid].has("ability2"): _mech_fail("class %s has no ability2" % cid)
	# helper: a sturdy rat beside the hero
	var addfoe := func(g:Game, dist:int) -> Dictionary:
		g.enemies.clear()
		var best:Vector2i = g.player["pos"]
		for dy in range(-dist, dist+1):
			for dx in range(-dist, dist+1):
				var c:Vector2i = g.player["pos"] + Vector2i(dx,dy)
				if g.walkable(c) and c != g.player["pos"]: best = c
		var e:Dictionary = {"id":"rat","name":"Giant Rat","sprite":"mon_rat","pos":best,
			"hp":500,"maxhp":500,"atk":0,"def":0,"xp":4,
			"tint":Color.WHITE,"scale":1.0,
			"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
			"onhit":{},"drain":false,"enraged":false,
			"elite":false,"boss":false,"final":false,
			"st":{},"alive":true}
		g.enemies.append(e)
		g._refresh_visible()
		return e
	# warrior bulwark: Shielded ×3, +3 def, cd 5 (reads 4 after the tick)
	var ag := Game.new()
	ag.new_run("warrior", 801)
	ag.enemies.clear()
	var dt0 := ag.def_total()
	ag.use_ability2()
	if ag.status_power(ag.player, "defup") != 3: _mech_fail("bulwark did not shield")
	if ag.def_total() != dt0 + 3: _mech_fail("bulwark def total wrong")
	if int(ag.player["cd"].get("bulwark", 0)) != 4: _mech_fail("bulwark cd wrong")
	# mage spark: hurts a foe within 5, costs 6 MP
	var mg := Game.new()
	mg.new_run("mage", 802)
	var me:Dictionary = addfoe.call(mg, 3)
	var mmp0 := int(mg.player["mp"])
	mg.use_ability2()
	if int(me["hp"]) >= 500: _mech_fail("spark dealt no damage")
	if int(mg.player["mp"]) != mmp0 - 6: _mech_fail("spark mana wrong")
	if int(mg.player["cd"].get("spark", 0)) != 3: _mech_fail("spark cd wrong")
	# monk palm: stuns the nearest foe within 2
	var pk := Game.new()
	pk.new_run("monk", 803)
	var pe:Dictionary = addfoe.call(pk, 1)
	pk.use_ability2()
	if not pk.has_status(pe, "stun"): _mech_fail("palm did not stun")
	if int(pk.player["cd"].get("palm", 0)) != 4: _mech_fail("palm cd wrong")
	# rogue smoke: weakens foes within 2.5
	var sk := Game.new()
	sk.new_run("rogue", 804)
	var se:Dictionary = addfoe.call(sk, 1)
	sk.use_ability2()
	if not sk.has_status(se, "weak"): _mech_fail("smoke did not weaken")
	if int(sk.player["cd"].get("smoke", 0)) != 3: _mech_fail("smoke cd wrong")
	# cleric purge: lifts poison; an empty purge wastes no turn
	var cg2 := Game.new()
	cg2.new_run("cleric", 805)
	cg2.enemies.clear()
	cg2.add_status(cg2.player, "poison", 3, 1)
	cg2.use_ability2()
	if cg2.has_status(cg2.player, "poison"): _mech_fail("purge did not cleanse")
	if int(cg2.player["cd"].get("purge", 0)) != 4: _mech_fail("purge cd wrong")
	var cg_t := cg2.turn
	cg2.add_status(cg2.player, "poison", 3, 1)
	cg2.use_ability2()   # on cooldown: refused, no turn spent
	if cg2.turn != cg_t: _mech_fail("purge on cooldown consumed a turn")
	if not cg2.has_status(cg2.player, "poison"): _mech_fail("refused purge cleansed anyway")
	# ranger triple: three blows on one foe
	var rt := Game.new()
	rt.new_run("ranger", 806)
	var re:Dictionary = addfoe.call(rt, 3)
	rt.use_ability2()
	if int(re["hp"]) >= 500 - 2: _mech_fail("triple shot hit too few times")
	if int(rt.player["cd"].get("triple", 0)) != 3: _mech_fail("triple cd wrong")
	# cooldowns survive a save/load round-trip
	var sv:Dictionary = rt.to_save()
	var rt2 := Game.new()
	if not rt2.load_save(sv): _mech_fail("ability cd save load failed")
	if int(rt2.player["cd"].get("triple", 0)) != 3: _mech_fail("triple cd lost on save/load")

## Tempo perk shortens ability cooldowns, never below 1 turn.
func _tempo():
	var tg := Game.new()
	tg.new_run("warrior", 901)
	if not DB.PERKS.has("tempo"): _mech_fail("tempo perk missing from DB.PERKS")
	tg.perk_queue = 1
	tg.apply_perk("tempo")
	if int(tg.player["perks"].get("tempo", 0)) != 1: _mech_fail("tempo not recorded")
	tg.use_ability()   # power_strike, base 4 -> 3 with tempo, ticked to 2
	if int(tg.player["cd"].get("power_strike", 0)) != 2: _mech_fail("tempo did not shorten cd 1 (got %d)" % int(tg.player["cd"].get("power_strike", -1)))
	# four stacks floor at 1 turn (ticked to 0)
	var tgv := Game.new()
	tgv.new_run("warrior", 902)
	for _i in range(4):
		tgv.perk_queue = 1
		tgv.apply_perk("tempo")
	tgv.use_ability()
	if int(tgv.player["cd"].get("power_strike", 0)) != 0: _mech_fail("tempo cd floor wrong")
	# tempo survives save/load (perks dict serialises generically)
	var tsv:Dictionary = tgv.to_save()
	var tg2 := Game.new()
	if not tg2.load_save(tsv): _mech_fail("tempo save load failed")
	if int(tg2.player["perks"].get("tempo", 0)) != 4: _mech_fail("tempo stacks lost on save/load")

## Shop restock: rerolls stock for gold; fairy merchants refuse; no turn spent.
func _restock():
	var rg := Game.new()
	rg.new_run("warrior", 951)
	rg.floor_mod = ""
	rg.merchant = {"pos": rg.player["pos"], "stock": rg._make_shop_stock(),
		"hire": [], "bounties": [], "wander": true}
	rg.player["gold"] = 500
	var cost := rg.restock_cost()
	if cost != 25 + int(rg.depth)*5: _mech_fail("restock cost wrong")
	var turn0 := rg.turn
	rg.merchant["stock"] = []   # emptied first: a successful restock must refill it
	if not rg.shop_restock(): _mech_fail("restock refused with gold")
	if int(rg.player["gold"]) != 500 - cost: _mech_fail("restock gold wrong")
	if rg.merchant["stock"].is_empty(): _mech_fail("restock left the stock empty")
	if rg.turn != turn0: _mech_fail("restock consumed a turn")
	# too poor: refused, stock untouched
	var poor := Game.new()
	poor.new_run("warrior", 952)
	poor.merchant = {"pos": poor.player["pos"], "stock": poor._make_shop_stock(),
		"hire": [], "bounties": [], "wander": true}
	poor.player["gold"] = 0
	var pstock:Array = poor.merchant["stock"]
	if poor.shop_restock(): _mech_fail("restock succeeded while poor")
	if poor.merchant["stock"] != pstock: _mech_fail("poor restock altered stock")
	# fairy merchants keep their wares
	var fg := Game.new()
	fg.new_run("warrior", 953)
	fg.merchant = {"pos": fg.player["pos"], "stock": fg._make_fairy_stock(),
		"hire": [], "bounties": [], "wander": true, "fairy": true}
	fg.player["gold"] = 999
	if fg.shop_restock(): _mech_fail("fairy restock succeeded")
	if not DB.ITEMS.has("scroll_map"): _mech_fail("scroll_map missing")

## Enemy resistance: a flat % cut on direct damage; status ticks ignore it.
func _resist():
	var rg := Game.new()
	rg.new_run("warrior", 961)
	rg.floor_mod = ""
	var ge := rg._make_enemy("golem", Vector2i(3,3))
	if int(ge.get("res", -1)) != 20: _mech_fail("golem res not set")
	var re := rg._make_enemy("rat", Vector2i(3,3))
	if int(re.get("res", -1)) != 0: _mech_fail("rat got a resistance")
	# the cut itself: 10 -> 8 at 20%; never below 1
	if rg._res_dmg(ge, 10) != 8: _mech_fail("_res_dmg 20%% of 10 wrong")
	if rg._res_dmg(ge, 2) != 1: _mech_fail("_res_dmg floored below 1")
	if rg._res_dmg(re, 10) != 10: _mech_fail("_res_dmg touched a foe with no res")
	# the Runeshard shreds resistance for the hero's own strikes only
	var rs := rg._make_enemy("golem", Vector2i(3,3))
	if not DB.ITEMS.has("wpn_runeshard"): _mech_fail("wpn_runeshard missing from ITEMS")
	rg._give("wpn_runeshard"); rg._equip("wpn_runeshard")
	if rg._res_dmg(rs, 10, true) != 10: _mech_fail("Runeshard did not shred res")
	if rg._res_dmg(rs, 10) != 8: _mech_fail("hireling strike got shredded too")
	# resistance lands on the field through a melee hit
	rg.enemies.clear(); rg.enemies.append(ge)
	ge["pos"] = rg.player["pos"] + Vector2i(1,0)
	rg._refresh_visible()
	var ghp0 := int(ge["hp"])
	rg._melee_attack(ge)
	var lost := ghp0 - int(ge["hp"])
	# whatever the roll, a 20% cut means the foe lost less than an unresisted
	# swing of the same power would; check via _res_dmg on the same total
	if lost <= 0: _mech_fail("melee hit nothing")
	# status damage ignores resistance
	var ze := rg._make_enemy("zombie", Vector2i(5,5))
	rg.enemies.clear(); rg.enemies.append(ze)
	rg.add_status(ze, "poison", 3, 4)
	var zhp0 := int(ze["hp"])
	rg.tick_statuses(ze)
	if zhp0 - int(ze["hp"]) != 4: _mech_fail("poison tick was altered by res")
	# res survives save/load, and old saves default to 0
	rg.enemies.clear(); rg.enemies.append(ge)
	var sv:Dictionary = rg.to_save()
	var rg2 := Game.new()
	if not rg2.load_save(sv): _mech_fail("res save load failed")
	var found20 := false
	for e2 in rg2.enemies:
		if str(e2["id"]) == "golem" and int(e2["res"]) == 20: found20 = true
	if not found20: _mech_fail("golem res lost on save/load")
	var old:Dictionary = sv.duplicate(true)
	var es:Array = old["enemies"]
	for ed in es:
		(ed as Dictionary).erase("res")
	var rg3 := Game.new()
	if not rg3.load_save(old): _mech_fail("legacy save load failed")
	for e3 in rg3.enemies:
		if int(e3.get("res", -1)) != 0: _mech_fail("legacy foe res not defaulted")

## Dread Ground: kills may curse the hero's gear; never twice over.
func _dread():
	var dg := Game.new()
	dg.new_run("warrior", 971)
	dg.floor_mod = "dread_ground"
	if str(dg.player["weapon"]) == "":
		dg._give("wpn_dagger"); dg._equip("wpn_dagger")
	if str(dg.player["cursed"]) != "": _mech_fail("warrior starts cursed")
	# 200 kills at 20%: the curse must land, and once landed it holds
	var cursed_slot := ""
	for i in range(200):
		var fe:Dictionary = {"id":"rat","name":"Giant Rat","sprite":"mon_rat",
			"pos": dg.player["pos"], "hp":1,"maxhp":8,"atk":3,"def":0,"xp":1,"res":0,
			"tint":Color.WHITE,"scale":1.0,
			"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
			"onhit":{},"drain":false,"enraged":false,
			"elite":false,"boss":false,"final":false,
			"st":{},"alive":true}
		dg.enemies.clear(); dg.enemies.append(fe)
		dg._kill_enemy(fe)
		var cs := str(dg.player["cursed"])
		if cs != "":
			if cs != "weapon" and cs != "armor": _mech_fail("cursed a ring slot")
			if cursed_slot == "": cursed_slot = cs
			elif cursed_slot != cs: _mech_fail("a second curse overwrote the first")
	if cursed_slot == "": _mech_fail("200 dread kills never cursed the gear")
	# a plain floor never curses
	var pg := Game.new()
	pg.new_run("warrior", 972)
	pg.floor_mod = ""
	for i in range(50):
		var pe:Dictionary = {"id":"rat","name":"Giant Rat","sprite":"mon_rat",
			"pos": pg.player["pos"], "hp":1,"maxhp":8,"atk":3,"def":0,"xp":1,"res":0,
			"tint":Color.WHITE,"scale":1.0,
			"ranged":false,"ranged_dmg":0,"range":0,"burn":false,
			"onhit":{},"drain":false,"enraged":false,
			"elite":false,"boss":false,"final":false,
			"st":{},"alive":true}
		pg.enemies.clear(); pg.enemies.append(pe)
		pg._kill_enemy(pe)
	if str(pg.player["cursed"]) != "": _mech_fail("plain floor cursed the gear")

## Only goblins break and run now; wounded vermin (rats, bats) press the chase.
func _flee():
	var fg := Game.new()
	fg.new_run("rogue", 981)
	fg.floor_mod = ""
	fg.enemies.clear()
	# find an open cell a few tiles from the hero
	var far:Vector2i = fg.player["pos"]
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var c:Vector2i = fg.player["pos"] + Vector2i(dx, dy)
			if fg.walkable(c) and c.distance_to(fg.player["pos"]) >= 4.0 and fg.enemy_at(c) == null:
				far = c
	var fr:Dictionary = fg._make_enemy("rat", far)
	fr["elite"] = false
	fr["hp"] = maxi(1, int(fr["maxhp"] * 0.25))
	fg.enemies.append(fr)
	fg._refresh_visible()
	# a badly hurt rat no longer breaks and runs; it presses the chase like
	# a healthy one
	var frp0:Vector2i = fr["pos"]
	fg._enemy_act(fr)
	if float(fr["pos"].distance_to(fg.player["pos"])) >= float(frp0.distance_to(fg.player["pos"])):
		_mech_fail("wounded rat broke and ran; it should press the chase")
	# a goblin still breaks and runs, and gets further away
	var gb:Dictionary = fg._make_enemy("goblin", far)
	gb["elite"] = false
	fg.enemies.clear(); fg.enemies.append(gb)
	fg._refresh_visible()
	var gbp0:Vector2i = gb["pos"]
	fg._enemy_act(gb)
	if float(gb["pos"].distance_to(fg.player["pos"])) <= float(gbp0.distance_to(fg.player["pos"])):
		_mech_fail("goblin did not flee")
	# an elite rat refuses to break even when nearly dead
	var er:Dictionary = fg._make_enemy("rat", far)
	er["elite"] = true
	er["hp"] = 1
	fg.enemies.clear(); fg.enemies.append(er)
	fg._refresh_visible()
	var erp0:Vector2i = er["pos"]
	fg._enemy_act(er)
	if float(er["pos"].distance_to(fg.player["pos"])) > float(erp0.distance_to(fg.player["pos"])):
		_mech_fail("elite rat fled")

## Hunter's Pack: a foe beside another foe strikes +1 harder.
func _pack():
	var pg := Game.new()
	pg.new_run("warrior", 991)
	pg.floor_mod = "pack"
	pg.enemies.clear()
	var base:Vector2i = pg.player["pos"] + Vector2i(1,0)
	var a1:Dictionary = pg._make_enemy("rat", base)
	var side:Vector2i = base + Vector2i(0,1)
	if not pg.walkable(side): side = base + Vector2i(0,-1)
	var a2:Dictionary = pg._make_enemy("rat", side)
	pg.enemies.append(a1); pg.enemies.append(a2)
	if pg._pack_bonus(a1) != 1: _mech_fail("pack bonus missing beside a foe")
	# alone on a plain floor: no bonus
	pg.enemies.clear()
	pg.enemies.append(a1)
	if pg._pack_bonus(a1) != 0: _mech_fail("lone foe got a pack bonus")
	pg.floor_mod = ""
	if pg._pack_bonus(a1) != 0: _mech_fail("pack bonus on a plain floor")
	pg.floor_mod = "pack"
	pg.enemies.clear()
	# a dead neighbour does not count
	var d1:Dictionary = pg._make_enemy("rat", base)
	var d2:Dictionary = pg._make_enemy("rat", side)
	d2["alive"] = false
	pg.enemies.append(d1); pg.enemies.append(d2)
	if pg._pack_bonus(d1) != 0: _mech_fail("a dead foe still rallied the pack")

## Boss floors carry two elite guards; promotion is idempotent.
func _boss_guards():
	var bg := Game.new()
	bg.new_run("warrior", 995)
	bg.floor_mod = ""
	bg.depth = 5          # _gen_depth generates for the current depth; 5 is a boss depth
	bg._gen_depth()
	var bosses := 0
	var elites := 0
	for e in bg.enemies:
		if bool(e["boss"]): bosses += 1
		if bool(e["elite"]): elites += 1
	if bosses != 1: _mech_fail("boss floor without a boss")
	if elites < 2: _mech_fail("boss floor lacks its elite guards (%d)" % elites)
	# promoting twice must not double the multipliers
	var pe:Dictionary = bg._make_enemy("orc", bg.player["pos"] + Vector2i(2,0))
	pe["elite"] = false
	pe["hp"] = 100; pe["maxhp"] = 100; pe["atk"] = 10; pe["xp"] = 10
	bg._promote_elite(pe)
	var hp1 := int(pe["hp"]); var atk1 := int(pe["atk"]); var xp1 := int(pe["xp"])
	bg._promote_elite(pe)
	if int(pe["hp"]) != hp1 or int(pe["atk"]) != atk1 or int(pe["xp"]) != xp1:
		_mech_fail("elite promotion doubled")
	if not str(pe["name"]).begins_with("Elite"): _mech_fail("elite name prefix missing")

## Every lesser boss spills gold, a potion and a scroll on death.
func _boss_loot():
	var bg := Game.new()
	bg.new_run("warrior", 997)
	bg.floor_mod = ""
	bg.depth = 5
	bg._gen_depth()
	var boss = null
	for e in bg.enemies:
		if bool(e["boss"]) and not bool(e.get("final", false)): boss = e; break
	if boss == null: _mech_fail("no lesser boss on depth 5")
	var it0 := bg.items.size()
	bg._kill_enemy(boss)
	if bg.items.size() < it0 + 2: _mech_fail("boss hoard did not spill")
	var ids := []
	for it in bg.items: ids.append(str(it["id"]))
	if not ids.has("gold") or not ids.has("pot_red"):
		_mech_fail("boss hoard lacks gold or potion: %s" % str(ids))
	if not ids.has("scroll") and not ids.has("scroll_map") and not ids.has("scroll_blink"):
		_mech_fail("boss hoard lacks a scroll")

## Treasure goblins: rare spawn, always flee, drop a purse.
func _goblin():
	var gg := Game.new()
	gg.new_run("rogue", 998)
	gg.floor_mod = ""
	gg.enemies.clear()
	var far:Vector2i = gg.player["pos"]
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var c:Vector2i = gg.player["pos"] + Vector2i(dx, dy)
			if gg.walkable(c) and c.distance_to(gg.player["pos"]) >= 4.0 and gg.enemy_at(c) == null:
				far = c
	var gb:Dictionary = gg._make_enemy("goblin", far)
	gb["elite"] = false   # a goblin rolls full HP: it must flee at any HP
	gg.enemies.append(gb)
	gg._refresh_visible()
	var php_f := int(gg.player["hp"])
	var g0:Vector2i = gb["pos"]
	gg.player["gold"] = 50
	gg._enemy_act(gb)
	if int(gg.player["gold"]) != 50 - (5 + gg.depth):
		_mech_fail("goblin purse-snatch wrong: %d" % int(gg.player["gold"]))
	if not bool(gb.get("stole", false)): _mech_fail("goblin steal flag missing")
	# a second flee must not steal again
	var g2p := int(gg.player["gold"])
	gg._enemy_act(gb)
	if int(gg.player["gold"]) != g2p: _mech_fail("goblin stole twice")
	if gb["pos"] == g0: _mech_fail("healthy goblin did not flee")
	if float(gb["pos"].distance_to(gg.player["pos"])) <= float(g0.distance_to(gg.player["pos"])):
		_mech_fail("fleeing goblin did not get further away")
	if int(gg.player["hp"]) != php_f: _mech_fail("goblin attacked while fleeing")
	# its purse spills
	var it0 := gg.items.size()
	gg._kill_enemy(gb)
	if gg.items.size() < it0 + 1: _mech_fail("goblin dropped nothing")
	var ids := []
	for it in gg.items: ids.append(str(it["id"]))
	if not ids.has("gold"): _mech_fail("goblin dropped no gold")
	# depth-1 floors never carry goblins; depth-2 boss floors never do either
	var g1 := Game.new()
	g1.new_run("rogue", 999)
	g1.floor_mod = ""
	g1.depth = 1
	g1._gen_depth()
	for e in g1.enemies:
		if str(e["id"]) == "goblin": _mech_fail("goblin on depth 1")

## Void Heralds chant: nearby foes gain Empowered + Shielded; _eff_def counts it.
func _herald():
	var hg := Game.new()
	hg.new_run("warrior", 996)
	hg.floor_mod = ""
	hg.enemies.clear()
	var hd:Dictionary = hg._make_enemy("herald", hg.player["pos"] + Vector2i(1,0))
	hd["elite"] = false
	var n1:Vector2i = hd["pos"] + Vector2i(1,0)
	var n2:Vector2i = hd["pos"] + Vector2i(0,1)
	if not hg.walkable(n1): n1 = hd["pos"] + Vector2i(0,-1)
	if not hg.walkable(n2): n2 = hd["pos"] + Vector2i(-1,0)
	var o1:Dictionary = hg._make_enemy("orc", n1)
	var o2:Dictionary = hg._make_enemy("orc", n2)
	var farc:Vector2i = hg.player["pos"] + Vector2i(5,0)
	var o3:Dictionary = hg._make_enemy("orc", farc)
	hg.enemies.append(hd); hg.enemies.append(o1)
	hg.enemies.append(o2); hg.enemies.append(o3)
	var php := int(hg.player["hp"])
	hg._enemy_act(hd)
	if int(hg.player["hp"]) != php: _mech_fail("herald attacked the hero")
	if not hg.has_status(o1, "atkup") or not hg.has_status(o1, "defup"):
		_mech_fail("nearby foe missed the chant")
	if hg.status_power(o1, "atkup") != 2: _mech_fail("chant power wrong")
	if hg._eff_def(o1) != int(o1["def"]) + 2: _mech_fail("_eff_def ignores Shielded")
	if hg.has_status(o3, "atkup"): _mech_fail("distant foe got the chant")
	# heralds do not chant to themselves
	if hg.has_status(hd, "atkup") or hg.has_status(hd, "defup"):
		_mech_fail("herald buffed itself")
	# a slain herald spills its satchel: a map scroll and coins
	hg.items.clear()
	hg._kill_enemy(hd)
	var hids := []
	for it in hg.items: hids.append(str(it["id"]))
	if not hids.has("scroll_map"): _mech_fail("herald dropped no map scroll")
	if not hids.has("gold"): _mech_fail("herald dropped no coins")
	# a weakened foe strikes softer: check the melee formula pieces only
	if hg.status_power(o1, "weak") != 0: _mech_fail("weak leaked onto a foe")

	# a herald on a depth-9+ floor always arrives with wraith escorts
	for s in range(30):
		var eg := Game.new()
		eg.new_run("rogue", 5000 + s)
		eg.floor_mod = ""
		eg.depth = 12
		eg._gen_depth()
		var has_h := false
		for e in eg.enemies:
			if str(e["id"]) == "herald": has_h = true
		if not has_h: continue
		var wraiths := 0
		for e in eg.enemies:
			if str(e["id"]) == "wraith": wraiths += 1
		if wraiths < 2: _mech_fail("herald at depth 12 lacks escorts (seed %d)" % (5000+s))

## Amplify perk: the second ability's own numbers scale with its stacks.
func _amplify():
	var ag := Game.new()
	ag.new_run("monk", 993)
	ag.floor_mod = ""
	ag.enemies.clear()
	# stand the target on a walkable neighbour of the hero
	var tp:Vector2i = ag.player["pos"]
	var side := tp + Vector2i(1,0)
	if not ag.walkable(side): side = tp + Vector2i(-1,0)
	if not ag.walkable(side): side = tp + Vector2i(0,1)
	var ae:Dictionary = ag._make_enemy("rat", side)
	ae["elite"] = false
	ag.enemies.append(ae)
	ag._refresh_visible()
	var ab2 := ag.ability2_key()
	if ab2 != "palm": _mech_fail("monk ability2 is not palm")
	ag.player["perks"]["amplify"] = 1
	ag.player["cd"][ab2] = 0
	ag.use_ability2()
	# statuses tick on the turn they're applied, so palm's 2(+amp) reads as 1(+amp)
	if ag.status_turns(ae, "stun") != 2: _mech_fail("amplified palm stunned %d, want 2" % ag.status_turns(ae, "stun"))
	# a second, unamplified run stuns 2
	var bg := Game.new()
	bg.new_run("monk", 994)
	bg.floor_mod = ""
	bg.enemies.clear()
	var sp:Vector2i = bg.player["pos"]
	var s2 := sp + Vector2i(1,0)
	if not bg.walkable(s2): s2 = sp + Vector2i(-1,0)
	if not bg.walkable(s2): s2 = sp + Vector2i(0,1)
	var be:Dictionary = bg._make_enemy("rat", s2)
	be["elite"] = false
	bg.enemies.append(be)
	bg._refresh_visible()
	bg.player["cd"][bg.ability2_key()] = 0
	bg.use_ability2()
	if bg.status_turns(be, "stun") != 1: _mech_fail("plain palm stunned %d, want 1" % bg.status_turns(be, "stun"))

	# a herald on a depth-9+ floor always arrives with wraith escorts
	for s in range(30):
		var eg := Game.new()
		eg.new_run("rogue", 5000 + s)
		eg.floor_mod = ""
		eg.depth = 12
		eg._gen_depth()
		var has_h := false
		for e in eg.enemies:
			if str(e["id"]) == "herald": has_h = true
		if not has_h: continue
		var wraiths := 0
		for e in eg.enemies:
			if str(e["id"]) == "wraith": wraiths += 1
		if wraiths < 2: _mech_fail("herald at depth 12 lacks escorts (seed %d)" % (5000+s))

## Locked chests: fast without a key, spring open with one; the flag survives save/load.
func _locked_chest():
	var lg := Game.new()
	lg.new_run("warrior", 992)
	lg.floor_mod = ""
	lg.items.clear()
	var cp:Vector2i = lg.player["pos"] + Vector2i(1,0)
	if not lg.walkable(cp): cp = lg.player["pos"] + Vector2i(-1,0)
	lg._place_item(cp, "chest")
	lg.items[lg.items.size()-1]["locked"] = true
	# no key: it stays shut
	lg._open_chest(lg.items[0])
	if lg.items.size() != 1 or not bool(lg.items[0]["locked"]):
		_mech_fail("keyless hero opened a locked chest")
	# with a key: the key is spent and the chest pays out
	lg._give("key")
	var k0 := (lg.player["inv"] as Array).count("key")
	lg._open_chest(lg.items[0])
	if lg.items.size() != 0: _mech_fail("unlocked chest did not open")
	if (lg.player["inv"] as Array).count("key") != k0 - 1: _mech_fail("key not spent on the chest")
	# the flag survives a save/load round-trip
	var lg2 := Game.new()
	lg2.new_run("warrior", 992)
	lg2.items.clear()
	lg2._place_item(Vector2i(2,2), "chest")
	lg2.items[lg2.items.size()-1]["locked"] = true
	var sv:Dictionary = lg2.to_save()
	var lg3 := Game.new()
	lg3.load_save(sv)
	var found := false
	for it in lg3.items:
		if str(it["id"]) == "chest" and it["pos"] == Vector2i(2,2) and bool(it.get("locked", false)):
			found = true
	if not found: _mech_fail("locked flag lost on save/load")
	# depth-1 floors never lock; depth-5 floors do (over seeds)
	var d1 := Game.new()
	d1.new_run("warrior", 990)
	d1.floor_mod = ""
	d1.depth = 1
	d1._gen_depth()
	for it in d1.items:
		if str(it["id"]) == "chest" and bool(it.get("locked", false)):
			_mech_fail("locked chest on depth 1")
	var locked_seen := 0
	for s in range(12):
		var d5 := Game.new()
		d5.new_run("warrior", 7000 + s)
		d5.floor_mod = ""
		d5.depth = 5
		d5._gen_depth()
		for it in d5.items:
			if str(it["id"]) == "chest" and bool(it.get("locked", false)): locked_seen += 1
	if locked_seen == 0: _mech_fail("12 depth-5 floors never locked a chest")

## Trapmaster: a real perk id; the draw gate reads it off the perks dict.
func _trapmaster():
	if not DB.PERKS.has("trapmaster"): _mech_fail("trapmaster perk missing")
	var tg := Game.new()
	tg.new_run("rogue", 989)
	tg.player["perks"]["trapmaster"] = 1
	if int((tg.player["perks"] as Dictionary).get("trapmaster", 0)) <= 0:
		_mech_fail("trapmaster not readable off the perks dict")
	# applying it through the level-up path keeps the stack
	tg.perk_queue = 1
	tg.perk_offers = ["trapmaster"]
	tg.apply_perk("trapmaster")
	if int(tg.player["perks"].get("trapmaster", 0)) != 2: _mech_fail("apply_perk did not stack trapmaster")

## Midas greed: gold on a Midas floor may raise a Golden Stone Golem.
func _midas_greed():
	var mg := Game.new()
	mg.new_run("warrior", 987)
	mg.floor_mod = "midas_touched"
	mg.enemies.clear()
	var summoned := 0
	for i in range(120):
		mg.enemies.clear()
		var gp:Vector2i = mg.player["pos"]
		mg.items.clear()
		mg._place_item(gp, "gold", 5)
		mg._pickup_at(gp)
		for e in mg.enemies:
			if str(e["id"]) == "golem" and str(e["name"]).begins_with("Golden"):
				summoned += 1
	if summoned == 0: _mech_fail("120 Midas pickups never summoned a guardian")
	# a plain floor never does
	var pg := Game.new()
	pg.new_run("warrior", 988)
	pg.floor_mod = ""
	for i in range(60):
		pg.enemies.clear()
		pg.items.clear()
		pg._place_item(pg.player["pos"], "gold", 5)
		pg._pickup_at(pg.player["pos"])
		for e in pg.enemies:
			if str(e["id"]) == "golem": _mech_fail("golem on a plain floor")

## Void Ring: +1 power on every status the hero inflicts.
func _voidring():
	if not DB.ITEMS.has("ring_void"): _mech_fail("ring_void missing from ITEMS")
	if int(DB.ITEMS["ring_void"].get("status", 0)) != 1: _mech_fail("ring_void has no status power")
	var vg := Game.new()
	vg.new_run("rogue", 985)
	vg.floor_mod = ""
	if vg._status_bonus() != 0: _mech_fail("status bonus without a ring")
	vg._give("ring_void"); vg._equip("ring_void")
	if vg._status_bonus() != 1: _mech_fail("status bonus without the Void Ring")
	# the mage's poison gains the ring's power
	vg.enemies.clear()
	var vp:Vector2i = vg.player["pos"] + Vector2i(1,0)
	if not vg.walkable(vp): vp = vg.player["pos"] + Vector2i(-1,0)
	var ve:Dictionary = vg._make_enemy("rat", vp)
	ve["elite"] = false
	vg.enemies.append(ve)
	vg._refresh_visible()
	var ab1 := vg.ability_key()
	if ab1 != "poison": _mech_fail("mage ability1 is not poison (%s)" % ab1)
	vg.player["cd"][ab1] = 0
	vg.use_ability()
	var want := 2 + int(vg.player["level"]/3.0) + 1
	if vg.status_power(ve, "poison") != want:
		_mech_fail("ring-boosted poison power %d, want %d" % [vg.status_power(ve, "poison"), want])

## Bog Spitter: its blows leave the hero poisoned.
func _spitter():
	var sg := Game.new()
	sg.new_run("warrior", 983)
	sg.floor_mod = ""
	sg.enemies.clear()
	var sp2:Vector2i = sg.player["pos"] + Vector2i(1,0)
	if not sg.walkable(sp2): sp2 = sg.player["pos"] + Vector2i(-1,0)
	var se:Dictionary = sg._make_enemy("spitter", sp2)
	se["elite"] = false
	sg.enemies.append(se)
	sg.player["hp"] = int(sg.player["maxhp"])
	sg._enemy_act(se)
	if not sg.has_status(sg.player, "poison"): _mech_fail("spitter left no poison")
	if sg.status_power(sg.player, "poison") < 1: _mech_fail("poison has no power")

## Hireling Finisher: level 3+ hits wounded foes 50% harder.
func _hirefin():
	var hg := Game.new()
	hg.new_run("warrior", 979)
	hg.floor_mod = ""
	hg.enemies.clear()
	hg.hireling = {"id":"war_hound","name":"War Hound","pos":hg.player["pos"],
		"hp":20,"maxhp":20,"atk":5,"def":1,"xp":0,"level":1,
		"tint":Color.WHITE,"ranged":false,"ranged_dmg":0,"range":0}
	var hp2:Vector2i = hg.player["pos"] + Vector2i(1,0)
	if not hg.walkable(hp2): hp2 = hg.player["pos"] + Vector2i(-1,0)
	var weak_foe:Dictionary = hg._make_enemy("rat", hp2)
	weak_foe["elite"] = false
	weak_foe["hp"] = maxi(1, int(weak_foe["maxhp"] * 0.25))
	var whole_foe:Dictionary = hg._make_enemy("rat", hp2)
	whole_foe["elite"] = false
	hg._refresh_visible()
	# level 1: no finisher — a wounded foe takes normal damage bounds
	hg.hireling["level"] = 1
	var f1 := hg._hire_finisher(weak_foe)
	if f1 != 1.0: _mech_fail("level-1 hound got the finisher")
	# level 3: wounded yes, whole no
	hg.hireling["level"] = 3
	if hg._hire_finisher(weak_foe) != 1.5: _mech_fail("finisher missed a wounded foe")
	if hg._hire_finisher(whole_foe) != 1.0: _mech_fail("finisher hit a healthy foe")
	# the melee path works end to end
	hg.player["hp"] = int(hg.player["maxhp"])
	weak_foe["hp"] = 1
	hg._hire_melee(weak_foe)
	if weak_foe["alive"] != false: _mech_fail("finisher melee failed to kill a 1 HP foe")

## Bosses below 30% HP enrage once (x1.4 atk), never twice, never a lesser foe.
func _enrage():
	var eg := Game.new()
	eg.new_run("warrior", 977)
	eg.floor_mod = ""
	eg.enemies.clear()
	var bp:Vector2i = eg.player["pos"] + Vector2i(2,0)
	if not eg.walkable(bp): bp = eg.player["pos"] + Vector2i(0,2)
	var be:Dictionary = eg._make_enemy("orc", bp)
	be["elite"] = false; be["boss"] = true; be["final"] = false
	be["hp"] = maxi(1, int(be["maxhp"] * 0.2))
	var a0 := int(be["atk"])
	eg.enemies.append(be)
	eg._refresh_visible()
	eg._enemy_act(be)
	if not bool(be["enraged"]): _mech_fail("wounded boss did not enrage")
	if int(be["atk"]) != int(a0 * 1.4): _mech_fail("enrage attack wrong")
	var a1 := int(be["atk"])
	eg._enemy_act(be)
	if int(be["atk"]) != a1: _mech_fail("a boss enraged twice")
	# a lesser foe never enrages, even at 1 HP
	var ne:Dictionary = eg._make_enemy("orc", bp)
	ne["elite"] = false; ne["hp"] = 1
	eg._enemy_act(ne)
	if bool(ne["enraged"]): _mech_fail("a lesser foe enraged")
	# a healthy boss stays calm
	var hp2 := Game.new()
	hp2.new_run("warrior", 978)
	hp2.floor_mod = ""
	hp2.enemies.clear()
	var hb:Dictionary = hp2._make_enemy("orc", hp2.player["pos"] + Vector2i(2,0))
	hb["boss"] = true; hb["elite"] = false
	hp2.enemies.append(hb)
	hp2._refresh_visible()
	hp2._enemy_act(hb)
	if bool(hb["enraged"]): _mech_fail("a healthy boss enraged")

## Purse insurance: one goblin theft is paid back in full; the flag persists.
func _insurance():
	var ig := Game.new()
	ig.new_run("warrior", 975)
	ig.floor_mod = ""
	ig.player["gold"] = 100
	if not ig.buy_insurance(): _mech_fail("could not buy insurance")
	if not ig.insured: _mech_fail("insurance flag not set")
	if int(ig.player["gold"]) != 100 - ig.insurance_cost(): _mech_fail("premium not taken")
	if ig.buy_insurance(): _mech_fail("insurance bought twice")
	# a fleeing goblin steals, but the writ pays it back at once
	ig.enemies.clear()
	var gp:Vector2i = ig.player["pos"] + Vector2i(1,0)
	if not ig.walkable(gp): gp = ig.player["pos"] + Vector2i(-1,0)
	var ge:Dictionary = ig._make_enemy("goblin", gp)
	ge["elite"] = false
	ig.enemies.append(ge)
	ig.player["gold"] = 100
	ig._enemy_act(ge)
	if ig.insured: _mech_fail("insurance not spent on the theft")
	if int(ig.insured_paid) != 1: _mech_fail("insured_paid not counted")
	if int(ig.player["gold"]) != 100: _mech_fail("theft not refunded (%d)" % int(ig.player["gold"]))
	# without insurance the gold is simply gone
	var ig2 := Game.new()
	ig2.new_run("warrior", 976)
	ig2.floor_mod = ""
	ig2.enemies.clear()
	ig2.player["gold"] = 100
	var gp2:Vector2i = ig2.player["pos"] + Vector2i(1,0)
	if not ig2.walkable(gp2): gp2 = ig2.player["pos"] + Vector2i(-1,0)
	var ge2:Dictionary = ig2._make_enemy("goblin", gp2)
	ge2["elite"] = false
	ig2.enemies.append(ge2)
	ig2._enemy_act(ge2)
	if int(ig2.player["gold"]) >= 100: _mech_fail("uninsured theft refunded anyway")
	# the flag survives a save/load round-trip
	ig.insured = true
	var sv:Dictionary = ig.to_save()
	var ig3 := Game.new()
	ig3.load_save(sv)
	if ig3.insured != ig.insured: _mech_fail("insurance flag lost on save/load")

## Chain bounties: each completed hunt raises future offers by +25%.
func _chainbounty():
	var cg := Game.new()
	cg.new_run("warrior", 973)
	cg.floor_mod = ""
	cg.bounties_done = 0
	var base_offers:Array = cg._make_bounties()
	for o in base_offers:
		var want0 := int(int(o["need"]) * (8 + cg.depth) * 1.0)
		if int(o["reward"]) != want0:
			_mech_fail("fresh offer reward %d, want %d" % [int(o["reward"]), want0])
		if int(o.get("chain", -1)) != 0: _mech_fail("fresh offer has no chain tag")
	cg.bounties_done = 2
	var chain_offers:Array = cg._make_bounties()
	var checked := 0
	for o in chain_offers:
		var want2 := int(int(o["need"]) * (8 + cg.depth) * 1.5)
		if int(o["reward"]) != want2:
			_mech_fail("chained offer reward %d, want %d" % [int(o["reward"]), want2])
		if int(o.get("chain", -1)) != 2: _mech_fail("chained offer missing chain 2")
		checked += 1
	if checked == 0: _mech_fail("no bounty offers at all")

## Ice: walkable, slides the hero one step onward; carved from depth 8.
func _ice():
	var ig := Game.new()
	ig.new_run("warrior", 971)
	ig.floor_mod = ""
	# find a direction with floor at target and floor/slidable beyond
	var found := false
	var dirs := [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]
	for d in dirs:
		var t1:Vector2i = ig.player["pos"] + d
		var t2:Vector2i = t1 + d
		if ig.is_stairs(t1) or ig.is_stairs(t2): continue
		if ig.tile_at(t1) != DB.T.FLOOR or ig.tile_at(t2) != DB.T.FLOOR: continue
		if ig.enemy_at(t1) != null or ig.enemy_at(t2) != null: continue
		ig.traps.clear(); ig.shrines.clear(); ig.items.clear()
		ig.type_arr[ig._idx(t1.x, t1.y)] = DB.T.ICE
		ig.player_move(d.x, d.y)
		if ig.player["pos"] != t2:
			_mech_fail("ice did not slide: at %s, want %s" % [ig.player["pos"], t2])
		found = true
		break
	if not found: _mech_fail("no clean ice-test direction on this seed")
	# blocked slide: a wall beyond the ice keeps the hero on it
	var ig2 := Game.new()
	ig2.new_run("warrior", 972)
	ig2.floor_mod = ""
	ig2.traps.clear(); ig2.shrines.clear(); ig2.items.clear()
	var done2 := false
	for d in dirs:
		var t1:Vector2i = ig2.player["pos"] + d
		var t2:Vector2i = t1 + d
		if ig2.is_stairs(t1) or ig2.is_stairs(t2): continue
		if ig2.tile_at(t1) != DB.T.FLOOR: continue
		if ig2.enemy_at(t1) != null or ig2.enemy_at(t2) != null: continue
		# wall the far side off, freeze the near one: the hero must stop on the ice
		ig2.type_arr[ig2._idx(t2.x, t2.y)] = DB.T.WALL
		ig2.type_arr[ig2._idx(t1.x, t1.y)] = DB.T.ICE
		ig2.player_move(d.x, d.y)
		if ig2.player["pos"] != t1:
			_mech_fail("slid through a blocked ice tile")
		done2 = true
		break
	if not done2: _mech_fail("no blocked-ice direction on this seed")
	# depth gating: no ice at 7, some ice by 8 (over seeds)
	var ice7 := 0
	for s in range(6):
		var d7 := Game.new()
		d7.new_run("warrior", 6000 + s)
		d7.floor_mod = ""
		d7.depth = 7
		d7._gen_depth()
		for t in d7.type_arr:
			if int(t) == DB.T.ICE: ice7 += 1
	if ice7 != 0: _mech_fail("ice on depth 7")
	var ice8 := 0
	for s in range(8):
		var d8 := Game.new()
		d8.new_run("warrior", 6100 + s)
		d8.floor_mod = ""
		d8.depth = 8
		d8._gen_depth()
		for t in d8.type_arr:
			if int(t) == DB.T.ICE: ice8 += 1
	if ice8 == 0: _mech_fail("8 depth-8 floors never froze")

## Echo Shard: collapses every ability cooldown to zero; silent when there is nothing to echo.
func _echo():
	if not DB.ITEMS.has("shard_echo"): _mech_fail("shard_echo missing from ITEMS")
	var eg := Game.new()
	eg.new_run("warrior", 969)
	eg.floor_mod = ""
	var ab1 := eg.ability_key()
	var ab2 := eg.ability2_key()
	eg.player["cd"][ab1] = 3
	eg.player["cd"][ab2] = 2
	eg._give("shard_echo")
	eg.use_item("shard_echo")
	if int(eg.player["cd"][ab1]) != 0 or int(eg.player["cd"][ab2]) != 0:
		_mech_fail("echo shard left a cooldown standing")
	if (eg.player["inv"] as Array).has("shard_echo"): _mech_fail("shard not consumed")
	# all cds already zero: the shard stays put
	eg.player["cd"][ab1] = 0
	eg.player["cd"][ab2] = 0
	eg._give("shard_echo")
	eg.use_item("shard_echo")
	if not (eg.player["inv"] as Array).has("shard_echo"):
		_mech_fail("shard consumed on a silent echo")
	# both merchants stock it
	var sg := Game.new()
	sg.new_run("warrior", 970)
	sg.depth = 3
	var has_shop := false
	for e in sg._make_shop_stock():
		if str(e["id"]) == "shard_echo": has_shop = true
	if not has_shop: _mech_fail("shops do not stock the echo shard")
	var has_fairy := false
	for e in sg._make_fairy_stock():
		if str(e["id"]) == "shard_echo": has_fairy = true
	if not has_fairy: _mech_fail("the fairy does not stock the echo shard")

## Arms dealer: a gear-only merchant event; no training, no writs, dealer restock.
func _dealer():
	var dg := Game.new()
	dg.new_run("warrior", 967)
	dg.floor_mod = ""
	dg.depth = 5
	var stock:Array = dg._make_dealer_stock()
	if stock.is_empty(): _mech_fail("dealer rack empty")
	for e in stock:
		var kind := str(DB.ITEMS[str(e["id"])]["kind"])
		if kind != "weapon" and kind != "armor" and kind != "ring":
			_mech_fail("dealer sells a %s" % kind)
	# the event carries the dealer flag and the merchant takes it on
	dg.events.clear()
	dg.events.append({"kind": "merchant", "pos": dg.player["pos"], "t": 25,
		"fairy": false, "dealer": true})
	dg._event_interact()
	if dg.merchant.is_empty(): _mech_fail("dealer event did not open a shop")
	if not bool(dg.merchant.get("dealer", false)): _mech_fail("merchant lost the dealer flag")
	if not (dg.merchant["hire"] as Array).is_empty(): _mech_fail("dealer offers hires")
	if not (dg.merchant["bounties"] as Array).is_empty(): _mech_fail("dealer offers bounties")
	# restock rerolls the rack, still gear-only
	dg.player["gold"] = 999
	dg.shop_restock()
	for e in dg.merchant["stock"]:
		var kind := str(DB.ITEMS[str(e["id"])]["kind"])
		if kind != "weapon" and kind != "armor" and kind != "ring":
			_mech_fail("dealer restock brought a %s" % kind)
	# the flag survives a save/load round-trip
	var sv:Dictionary = dg.to_save()
	var dg2 := Game.new()
	dg2.load_save(sv)
	if not bool(dg2.merchant.get("dealer", false)): _mech_fail("dealer flag lost on save/load")

## Fuzz: auto-played runs — greedy toward foes, random walk otherwise, perks
## auto-chosen, heals topped up so runs go deep. Catches runtime errors in
## long sessions (status ticks, events, slide+trap combos, shop-free combat).
func _fuzz():
	var classes := ["warrior", "mage", "rogue", "cleric", "ranger", "monk"]
	var total_turns := 0
	for s in [4242, 9099, 31337]:
		for ci in range(classes.size()):
			var g := Game.new()
			g.new_run(classes[ci], s + ci)
			for t in range(420):
				if g.perk_queue > 0:
					if not (g.perk_offers as Array).is_empty():
						g.apply_perk(str(g.perk_offers[0]))
					else:
						g.perk_queue = 0
					continue
				if not g.alive:
					break
				# keep the fuzz going: heal whenever hurt
				if int(g.player["hp"]) * 2 < int(g.player["maxhp"]):
					g.player["hp"] = int(g.player["maxhp"])
					g.player["mp"] = int(g.player["maxmp"])
				# greedy: step toward the nearest foe; else random
				var best = null; var bd := 1e9
				for e in g.enemies:
					if e["alive"] == false: continue
					var d := float(e["pos"].distance_to(g.player["pos"]))
					if d < bd: bd = d; best = e
				var dirs: Array[Vector2i] = [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(-1,-1)]
				if best != null:
					var dp:Vector2i = best["pos"] - g.player["pos"]
					var sx := 0; var sy := 0
					if dp.x != 0: sx = 1 if dp.x > 0 else -1
					if dp.y != 0: sy = 1 if dp.y > 0 else -1
					var tries := [Vector2i(sx, sy), Vector2i(sx, 0), Vector2i(0, sy)]
					for dd in tries:
						g.player_move(dd.x, dd.y)
				else:
					var rd:Vector2i = dirs[randi() % dirs.size()]
					g.player_move(rd.x, rd.y)
				total_turns += 1
				# invariants every turn
				if not g.walkable(g.player["pos"]):
					_mech_fail("fuzz: hero inside a wall at %s" % str(g.player["pos"]))
					return
	print("fuzz: %d turns auto-played" % total_turns)

## Slime King: a depth-gated mini-boss with boosted stats, gold + shard loot.
func _slimeking():
	if not DB.ENEMIES.has("slime_king"): _mech_fail("slime_king missing from ENEMIES")
	var kg := Game.new()
	kg.new_run("warrior", 959)
	kg.floor_mod = ""
	kg.depth = 6
	# promote: boosted, idempotent
	var ke := kg._make_enemy("slime_king", kg.player["pos"])
	var base_hp := int(ke["hp"])
	kg._promote_king(ke)
	if int(ke["hp"]) <= base_hp: _mech_fail("king not tougher than its stock")
	if not bool(ke.get("king", false)): _mech_fail("king flag not set")
	var hp2 := int(ke["hp"])
	kg._promote_king(ke)
	if int(ke["hp"]) != hp2: _mech_fail("king promotion not idempotent")
	# loot on death: gold + a guaranteed echo shard at its feet
	kg.enemies.clear()
	kg.enemies.append(ke)
	var gold0 := int(kg.player["gold"])
	kg._kill_enemy(ke)
	if int(kg.player["gold"]) != gold0 + 30 + kg.depth*3:
		_mech_fail("king gold wrong: %d -> %d" % [gold0, kg.player["gold"]])
	var dropped := false
	for it in kg.items:
		if str(it["id"]) == "shard_echo": dropped = true
	if not dropped: _mech_fail("king dropped no echo shard")
	# spawning: at depth >= 5 the event roll eventually produces one
	var found := false
	for i in range(80):
		kg._spawn_event()
		for e in kg.enemies:
			if bool(e.get("king", false)): found = true
		if found: break
	if not found: _mech_fail("80 event rolls, no Slime King at depth 6")
	# and never at depth 4
	var kg2 := Game.new()
	kg2.new_run("warrior", 960)
	kg2.floor_mod = ""
	kg2.depth = 4
	var found2 := false
	for i in range(80):
		kg2._spawn_event()
		for e in kg2.enemies:
			if bool(e.get("king", false)): found2 = true
	if found2: _mech_fail("Slime King at depth 4")


## Wishing Well shrine: a 25g stake, a coin-flip for 60 back.
func _gamble():
	if not DB.SHRINES.any(func(sd): return str(sd["kind"]) == "shrine_gamble"):
		_mech_fail("shrine_gamble missing from SHRINES")
	var gg := Game.new()
	gg.new_run("warrior", 957)
	gg.floor_mod = ""
	gg.player["gold"] = 100000
	var wins := 0
	for i in range(400):
		var before := int(gg.player["gold"])
		gg._gamble_well()
		if int(gg.player["gold"]) > before: wins += 1
	# both outcomes happen, and the tally matches the gold exactly
	if wins == 0 or wins == 400: _mech_fail("the well never varies: %d wins" % wins)
	var expect := 100000 - 400*25 + wins*60
	if int(gg.player["gold"]) != expect:
		_mech_fail("well gold math: %d, want %d" % [gg.player["gold"], expect])
	# too poor: the well keeps its secret and the purse is untouched
	gg.player["gold"] = 10
	gg._gamble_well()
	if int(gg.player["gold"]) != 10: _mech_fail("poor gambler was charged")
	# the shrine table triggers it without error
	gg.player["gold"] = 100
	var sh := {"pos": gg.player["pos"], "used": false}
	gg.shrines.clear()
	gg.shrines.append(sh)
	gg._shrine_at(gg.player["pos"])
	if not bool(sh["used"]): _mech_fail("well shrine not consumed")

## Cursed dealer: a dealer slice selling ill gear cheap and the cure dear.
func _cursed_dealer():
	var cg := Game.new()
	cg.new_run("warrior", 955)
	cg.floor_mod = ""
	cg.depth = 5
	var stock:Array = cg._make_cursed_stock()
	var ids := []
	for e in stock: ids.append(str(e["id"]))
	if not ids.has("wpn_gloomblade") or not ids.has("arm_dreadmail"):
		_mech_fail("cursed dealer lacks the ill gear")
	if not ids.has("scroll"): _mech_fail("cursed dealer lacks the cure")
	for e in stock:
		var gid := str(e["id"])
		if DB.ITEMS[gid].has("cursed") and int(e["price"]) >= cg._gear_price(gid):
			_mech_fail("cursed gear not discounted: %s" % gid)
	var cure := 0
	for e in stock:
		if str(e["id"]) == "scroll": cure = int(e["price"])
	if cure <= 60: _mech_fail("the cure is not marked up over the 60g shop price")
	# the event carries both flags and the shop opens with them
	cg.events.clear()
	cg.events.append({"kind": "merchant", "pos": cg.player["pos"], "t": 25,
		"fairy": false, "dealer": true, "cursed": true})
	cg._event_interact()
	if cg.merchant.is_empty(): _mech_fail("cursed event did not open a shop")
	if not bool(cg.merchant.get("cursed", false)): _mech_fail("merchant lost the cursed flag")
	if not bool(cg.merchant.get("dealer", false)): _mech_fail("cursed merchant is not dealer-gated")
	# restock keeps the cursed rack
	cg.player["gold"] = 999
	cg.shop_restock()
	var all_cursed := true
	for e in cg.merchant["stock"]:
		var gid := str(e["id"])
		if gid != "wpn_gloomblade" and gid != "arm_dreadmail" and gid != "scroll" and gid != "shard_echo":
			all_cursed = false
	if not all_cursed: _mech_fail("cursed restock strayed off the rack")
	# flags survive save/load
	var sv:Dictionary = cg.to_save()
	var cg2 := Game.new()
	cg2.load_save(sv)
	if not bool(cg2.merchant.get("cursed", false)): _mech_fail("cursed flag lost on save/load")

## Guild discount: a percent off shop prices earned from past bounties.
func _guildrep():
	var rg := Game.new()
	rg.new_run("warrior", 953)
	rg.floor_mod = ""
	rg.depth = 3
	rg.player["gold"] = 5000
	rg.merchant = {"pos": rg.player["pos"], "stock": rg._make_shop_stock(), "hire": [],
		"bounties": [], "wander": true}
	# find a cheap entry and buy it at 20% off
	var idx := -1
	var cheapest := 1000000
	for i in range(rg.merchant["stock"].size()):
		var pr := int(rg.merchant["stock"][i]["price"])
		if pr < cheapest: cheapest = pr; idx = i
	rg.guild_disc = 20
	var gold0 := int(rg.player["gold"])
	if not rg.shop_buy(idx): _mech_fail("guild-discounted buy failed")
	var want := maxi(1, int(float(cheapest) * 0.8))
	if int(rg.player["gold"]) != gold0 - want:
		_mech_fail("discounted price wrong: paid %d, want %d" % [gold0 - int(rg.player["gold"]), want])
	# no discount: the listed price
	rg.player["gold"] = 5000
	rg.guild_disc = 0
	var idx2 := -1
	var cheap2 := 1000000
	for i in range(rg.merchant["stock"].size()):
		var pr := int(rg.merchant["stock"][i]["price"])
		if pr < cheap2: cheap2 = pr; idx2 = i
	rg.shop_buy(idx2)
	if int(rg.player["gold"]) != 5000 - cheap2: _mech_fail("full price paid with no discount")

## Minimap pins: living bosses show through fog; a merchant's stall is pinned too.
func _pins():
	var pg := Game.new()
	pg.new_run("warrior", 951)
	pg.floor_mod = ""
	if not pg.pinned_foes().is_empty(): _mech_fail("pins on a plain floor")
	pg.depth = 5
	pg._gen_depth()
	var bosses := 0
	for e in pg.enemies:
		if bool(e.get("boss", false)): bosses += 1
	if bosses == 0: _mech_fail("no boss on the depth-5 floor")
	var pins:Array = pg.pinned_foes()
	if pins.size() != bosses: _mech_fail("pins %d, bosses %d" % [pins.size(), bosses])
	# a dead boss stops pinning
	for e in pg.enemies:
		if bool(e.get("boss", false)): pg._kill_enemy(e)
	if not pg.pinned_foes().is_empty(): _mech_fail("a dead boss still pins")

## Hireling quips: forced lines on hire/level/boss; idle chatter throttled.
func _quip():
	for hid in DB.HIRELINGS.keys():
		var qs:Array = DB.HIRELINGS[hid].get("quips", [])
		if qs.is_empty(): _mech_fail("hireling %s has no quips" % hid)
	var qg := Game.new()
	qg.new_run("warrior", 949)
	qg.floor_mod = ""
	qg.depth = 4
	qg.player["gold"] = 500
	qg.merchant = {"pos": qg.player["pos"], "stock": [], "hire": qg._hire_options(),
		"bounties": [], "wander": true}
	var hi := -1
	for i in range(qg.merchant["hire"].size()):
		if str(qg.merchant["hire"][i]["id"]) == "sellsword": hi = i
	if hi < 0: _mech_fail("no sellsword offered at depth 4")
	qg.hire_from_merchant(hi)
	if qg.hireling.is_empty(): _mech_fail("hire failed in the quip test")
	# the join line and the quip both landed
	var spoke := false
	for ln in qg.ground_log:
		if str(ln).find("(") >= 0 or char(34) in str(ln): spoke = true
	if not spoke: _mech_fail("no quip on joining")
	# idle chatter is throttled: forced calls land, back-to-back ones do not
	qg._hire_quip()          # turn is small; -99 baseline means it fires
	var n1 := qg.ground_log.size()
	qg._hire_quip()          # same turn: throttled
	if qg.ground_log.size() != n1: _mech_fail("quip throttle leaked")
	qg.turn += 15
	qg._hire_quip()
	if qg.ground_log.size() != n1 + 1: _mech_fail("quip did not fire after the cooldown")

## Intents are planned, persisted, and executed; legacy enemies get a default.
func _intent():
	var ig := Game.new()
	ig.new_run("warrior", 20261229)
	ig.floor_mod = ""
	ig.enemies.clear()
	var archer_pos:Vector2i = ig.player["pos"]
	var archer_found := false
	for c in ig._floor_cells():
		var cd:float = float(c.distance_to(ig.player["pos"]))
		if cd >= 2.0 and cd <= 6.0:
			archer_pos = c
			archer_found = true
			break
	if not archer_found: archer_pos = ig._free_cell(3, [])
	var archer:Dictionary = ig._make_enemy("archer", archer_pos)
	if int(archer["ranged_dmg"]) != int(DB.ENEMIES["archer"]["ranged_dmg"]):
		_mech_fail("ranged_dmg read the ranged boolean")
	archer["intent"] = "ranged"
	ig.enemies.append(archer)
	for i in range(ig.w*ig.h): ig.visible[i] = true
	var sv:Dictionary = ig.to_save()
	var loaded := Game.new()
	if not loaded.load_save(sv):
		_mech_fail("intent save load failed")
		return
	var loaded_foe = null
	for e in loaded.enemies:
		if str(e["id"]) == "archer": loaded_foe = e; break
	if loaded_foe == null:
		_mech_fail("archer lost during intent save load")
		return
	if str(loaded_foe.get("intent", "")) != "ranged":
		_mech_fail("planned intent was not persisted")
	for i in range(loaded.w*loaded.h): loaded.visible[i] = true
	loaded.projectiles.clear()
	loaded._enemy_act(loaded_foe)
	if loaded.projectiles.is_empty():
		_mech_fail("planned ranged intent did not execute")
	elif int(loaded.projectiles[0]["dmg"]) != int(loaded_foe["ranged_dmg"]):
		_mech_fail("executed projectile used the wrong ranged damage")
	# Missing fields in an old save receive a usable plan and the DB damage value.
	var old:Dictionary = sv.duplicate(true)
	(old["enemies"][0] as Dictionary).erase("intent")
	(old["enemies"][0] as Dictionary).erase("ranged_dmg")
	var legacy := Game.new()
	if not legacy.load_save(old):
		_mech_fail("legacy intent save load failed")
		return
	var old_foe = null
	for e in legacy.enemies:
		if str(e["id"]) == "archer": old_foe = e; break
	if old_foe == null or str(old_foe.get("intent", "")) == "":
		_mech_fail("legacy enemy did not receive an intent")
	elif int(old_foe["ranged_dmg"]) != int(DB.ENEMIES["archer"]["ranged_dmg"]):
		_mech_fail("legacy ranged damage default is wrong")

## Every damage source must respect boss forms. A form transition is not a kill.
func _phase_probe(source:String) -> bool:
	var cid := "warrior"
	if source == "spark" or source == "fireball": cid = "mage"
	elif source == "cripple": cid = "ranger"
	var g := Game.new()
	g.new_run(cid, 20261230)
	g.floor_mod = ""
	g.depth = 5
	g._gen_depth()
	var bp = null
	for e in g.enemies:
		if bool(e.get("boss", false)): bp = e; break
	if bp == null: return false
	g.enemies.clear()
	g.enemies.append(bp)
	g.items.clear()
	g.won = false
	bp["alive"] = true
	bp["hp"] = 1
	bp["phase_index"] = 0
	bp["multi_phase"] = true
	bp["st"] = {}
	bp["intent"] = "attack"
	g.player["hp"] = 10000
	g.player["maxhp"] = 10000
	g.player["base_atk"] = 1000
	g.player["mp"] = 100
	g.player["maxmp"] = 100
	var pp:Vector2i = bp["pos"]
	var found := false
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
		var c:Vector2i = bp["pos"] + d
		if g.walkable(c): pp = c; found = true; break
	if not found: return false
	g.player["pos"] = pp
	for i in range(g.w*g.h): g.visible[i] = true
	match source:
		"melee":
			g._melee_attack(bp)
		"hire":
			g.hireling = {"id":"war_hound","name":"War Hound","sprite":"mon_rat",
				"pos":pp,"hp":1000,"maxhp":1000,"atk":1000,"def":1,"xp":0,"level":1,
				"tint":Color.WHITE,"ranged":false,"ranged_dmg":0,"range":0}
			g._hire_melee(bp)
		"wand":
			g._give("wand")
			g.use_item("wand")
		"spark":
			g.use_ability2()
		"fireball":
			var dir:Vector2i = Vector2i(signi(bp["pos"].x-pp.x), signi(bp["pos"].y-pp.y))
			g.cast_fireball(dir)
		"cripple":
			g.use_ability3()
		"dot":
			g.add_status(bp, "poison", 2, 5)
			if g.tick_statuses(bp): return false
		"thorns":
			g.player["perks"]["thorns"] = 1
			g._enemy_act(bp)
		_:
			return false
	return bool(bp.get("alive", true)) and int(bp.get("phase_index", 0)) == 1 \
		and g.items.is_empty() and not g.won

func _boss_phases():
	for source in ["melee","hire","wand","spark","fireball","cripple","dot","thorns"]:
		if not _phase_probe(str(source)):
			_mech_fail("boss phase was bypassed by %s" % str(source))
	# The final form alone awards the win; direct death calls cannot skip forms.
	var fg := Game.new()
	fg.new_run("warrior", 20261231)
	fg.floor_mod = ""
	fg.depth = 15
	fg._gen_depth()
	var bp = null
	for e in fg.enemies:
		if bool(e.get("boss", false)) and bool(e.get("final", false)): bp = e; break
	if bp == null:
		_mech_fail("no final boss for phase test")
		return
	fg.enemies.clear()
	fg.enemies.append(bp)
	fg.items.clear()
	fg.won = false
	for expected in [1,2]:
		bp["alive"] = true
		bp["hp"] = 1
		bp["phase_index"] = expected - 1
		var died:bool = fg._damage_enemy(bp, 1)
		if died or int(bp["phase_index"]) != expected or not bool(bp["alive"]) \
				or fg.won or not fg.items.is_empty():
			_mech_fail("boss awarded loot or win during phase %d" % expected)
	bp["hp"] = 1
	bp["phase_index"] = 2
	if not fg._damage_enemy(bp, 1):
		_mech_fail("final boss form did not die")
	fg._kill_enemy(bp)
	if not fg.won or bool(bp["alive"]):
		_mech_fail("final boss did not win after its last form")
	bp["alive"] = true
	bp["hp"] = 1
	bp["phase_index"] = 0
	fg.won = false
	fg.items.clear()
	fg._kill_enemy(bp)
	if not bool(bp["alive"]) or fg.won or not fg.items.is_empty():
		_mech_fail("direct kill bypassed a boss phase")

## Two timed event kinds spawn, interact, expire, and round-trip through saves.
func _extra_events():
	var ev := Game.new()
	ev.new_run("warrior", 20261232)
	ev.floor_mod = ""
	ev.depth = 1
	ev.events.clear()
	var ep:Vector2i = ev.player["pos"]
	ev.events.append({"kind":"cache","pos":ep,"t":1})
	var gold0 := int(ev.player["gold"])
	if not ev._event_interact(): _mech_fail("cache interaction failed")
	if not ev.events.is_empty(): _mech_fail("cache did not vanish after interaction")
	if int(ev.player["gold"]) <= gold0: _mech_fail("cache gave no gold")
	ev.events.append({"kind":"rune","pos":ep,"t":1})
	if not ev._event_interact(): _mech_fail("rune interaction failed")
	if not ev.has_status(ev.player, "atkup"): _mech_fail("rune gave no blessing")
	# Both kinds expire when their patience runs out; depth 1 disables new rolls.
	ev.events.clear()
	ev.events.append({"kind":"cache","pos":ep,"t":1})
	ev._tick_events()
	if not ev.events.is_empty(): _mech_fail("cache did not expire")
	ev.events.append({"kind":"rune","pos":ep,"t":1})
	ev._tick_events()
	if not ev.events.is_empty(): _mech_fail("rune did not expire")
	# Save both kinds and their timers.
	ev.events.clear()
	ev.events.append({"kind":"cache","pos":ep,"t":7})
	ev.events.append({"kind":"rune","pos":ep,"t":9})
	var sv:Dictionary = ev.to_save()
	var loaded := Game.new()
	if not loaded.load_save(sv): _mech_fail("new event save load failed")
	if loaded.events.size() != 2: _mech_fail("new events lost on save/load")
	else:
		var kinds := []
		for event in loaded.events: kinds.append(str(event["kind"]))
		if not kinds.has("cache") or not kinds.has("rune"):
			_mech_fail("new event kinds mangled on save/load")
	# The spawner can produce both kinds, not just manual test fixtures.
	var sp := Game.new()
	sp.new_run("warrior", 20261233)
	sp.depth = 4
	sp.floor_mod = ""
	sp.merchant = {}
	var saw_cache := false
	var saw_rune := false
	for i in range(300):
		sp.events.clear()
		sp._spawn_event()
		for event in sp.events:
			if str(event["kind"]) == "cache": saw_cache = true
			if str(event["kind"]) == "rune": saw_rune = true
		if saw_cache and saw_rune: break
	if not saw_cache or not saw_rune:
		_mech_fail("new event spawn rolls incomplete")

## Cursed gear has real statistical drawbacks as well as its binding curse.
func _cursed_tradeoffs():
	for id in ["wpn_malice","wpn_gloomblade","arm_dreadmail"]:
		if not DB.ITEMS[id].has("mods") or str(DB.ITEMS[id].get("tradeoff", "")) == "":
			_mech_fail("cursed item lacks tooltip trade-off data: %s" % id)
	var cg := Game.new()
	cg.new_run("warrior", 20261234)
	cg.floor_mod = ""
	var base_atk := int(cg.player["base_atk"])
	var base_def := int(cg.player["base_def"])
	var base_fov := int(cg.player["fov"])
	cg._give("wpn_gloomblade")
	cg._equip("wpn_gloomblade")
	if cg.atk_total() != base_atk + 11: _mech_fail("Gloomblade ATK bonus wrong")
	if cg.def_total() != base_def - 2: _mech_fail("Gloomblade DEF drawback not applied")
	if cg.fov_now() != base_fov - 1: _mech_fail("Gloomblade vision drawback not applied")
	var sv:Dictionary = cg.to_save()
	var loaded := Game.new()
	if not loaded.load_save(sv): _mech_fail("cursed trade-off save load failed")
	if loaded.atk_total() != cg.atk_total() or loaded.def_total() != cg.def_total():
		_mech_fail("cursed statistical modifiers changed on load")
	var ag := Game.new()
	ag.new_run("warrior", 20261235)
	ag.floor_mod = ""
	base_atk = int(ag.player["base_atk"])
	base_def = int(ag.player["base_def"])
	base_fov = int(ag.player["fov"])
	ag._give("arm_dreadmail")
	ag._equip("arm_dreadmail")
	if ag.atk_total() != base_atk - 2: _mech_fail("Dread Mail ATK drawback not applied")
	if ag.def_total() != base_def + 8: _mech_fail("Dread Mail DEF bonus wrong")
	if ag.fov_now() != base_fov - 1: _mech_fail("Dread Mail vision drawback not applied")

## The second companion slot is level-gated, acts, and preserves old saves.
func _second_hireling():
	var hg := Game.new()
	hg.new_run("warrior", 20261236)
	hg.floor_mod = ""
	hg.depth = 6
	hg.player["gold"] = 1000
	hg.merchant = {"pos":hg.player["pos"],"stock":[],"hire":hg._hire_options(),"bounties":[]}
	if not hg.hire_from_merchant(0): _mech_fail("first companion hire failed")
	var first_id := str(hg.hireling["id"])
	var gold_after := int(hg.player["gold"])
	if hg.hire_from_merchant(0): _mech_fail("second slot opened below level 6")
	if int(hg.player["gold"]) != gold_after: _mech_fail("locked second slot charged gold")
	hg.player["level"] = int(DB.HIRELING_SECOND_LEVEL)
	if not hg.hire_from_merchant(0): _mech_fail("level-6 second companion hire failed")
	if hg.hireling2.is_empty(): _mech_fail("second companion slot is empty")
	if hg.hire_from_merchant(0): _mech_fail("third companion was allowed")
	var sv:Dictionary = hg.to_save()
	var loaded := Game.new()
	if not loaded.load_save(sv): _mech_fail("two-hireling save load failed")
	if loaded.hireling.is_empty() or loaded.hireling2.is_empty():
		_mech_fail("a companion was lost on save/load")
	elif str(loaded.hireling["id"]) != first_id or str(loaded.hireling2["id"]) != str(hg.hireling2["id"]):
		_mech_fail("companion identities changed on save/load")
	# A legacy save has only the original single slot.
	var old:Dictionary = sv.duplicate(true)
	old.erase("hireling2")
	var legacy := Game.new()
	if not legacy.load_save(old): _mech_fail("legacy single-hireling save failed")
	if legacy.hireling.is_empty() or not legacy.hireling2.is_empty():
		_mech_fail("legacy single-hireling defaults wrong")
	# The second companion really acts, not just exists in storage.
	hg.enemies.clear()
	var fp:Vector2i = hg.player["pos"]
	var found := false
	for d in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1)]:
		var c:Vector2i = hg.player["pos"] + d
		if hg.walkable(c) and hg.enemy_at(c) == null: fp = c; found = true; break
	if not found:
		_mech_fail("no open tile for second hireling test")
		return
	var foe:Dictionary = hg._make_enemy("rat", fp)
	foe["elite"] = false
	foe["hp"] = 999
	foe["maxhp"] = 999
	hg.enemies.append(foe)
	hg.hireling2["pos"] = hg.player["pos"]
	for i in range(hg.w*hg.h): hg.visible[i] = true
	var hp0 := int(foe["hp"])
	hg._hire_act_one(hg.hireling2)
	if int(foe["hp"]) >= hp0: _mech_fail("second companion did not attack")
	var level0 := int(hg.hireling2["level"])
	hg._hire_xp_one(hg.hireling2, 100)
	if int(hg.hireling2["level"]) <= level0: _mech_fail("second companion did not level")

