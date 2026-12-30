extends RefCounted
class_name Game
## Turn-based roguelike run state + rules. No nodes; main.gd drives the view.

signal changed
signal fx(pos:Vector2i, text:String, color:Color)
signal lunge(from:Vector2i, to:Vector2i)   # a melee blow: the view lunges the attacker

const MAX_DEPTH := 15

var depth := 1
var seed_base := 0
var dungeon := {}
var w := 0
var h := 0
var type_arr := []
var atlas_arr := []
var explored := []
var visible := []
var biome := {}

var player := {}
var enemies := []
var items := []
var traps := []       # {pos:Vector2i, hidden:bool, armed:bool}
var shrines := []     # {pos:Vector2i, used:bool}
var merchant := {}    # {pos:Vector2i, stock:Array} or {} when none this floor
var hireling := {}   # first companion; kept for legacy saves and views
var hireling2 := {}  # second companion, unlocked at DB.HIRELING_SECOND_LEVEL
var relics: Array = []   # boss-drop passive items, active for the whole run
var relic_stone := 0     # HP the Stone Heart has added (cap 20)
var floor_mod := ""      # this floor's modifier id ("" = plain floor)
var events: Array = []   # floor events: {kind, pos, t}; kinds live in DB.EVENT_KINDS
var lore_tablets: Array = [] # {pos:Vector2i, id:String} — readable fragments this floor
var lore_found: Array = []   # lore ids read this run (fold into meta at the end)
var fairy_blessings := 0 # run counter: fairy blessings received (achievement)
var caravan_trades := 0  # run counter: purchases from a wandering merchant
var insured := false     # purse insurance bought from a merchant: one theft is refunded
var insured_paid := 0    # run counter: thefts the guild writ paid back (achievement)
var guild_disc := 0      # percent off shop prices, from the guild's memory of past hunts
var hire_quip_turn := -99  # last turn a hireling spoke (throttles chatter)
var meta_bounty_base := 0  # bounties_done folded into meta already (no double-count)
var bounties_taken: Array = [] # active/completed-this-run bounties {id,need,done,reward}
var bounties_done := 0    # run counter: bounties completed (achievement)
var projectiles := [] # {pos:Vector2i, dir:Vector2i, dmg:int, color:Color, burn:bool}
var ground_log := []
var turn := 0
var alive := true
var death_by := ""      # what landed the killing blow (shown on the end screen)
var won := false
var ng_plus := 0        # New Game+ cycles; foes scale, rewards scale, no end
var daily := false      # daily-challenge run: fixed date-derived seed
var weekly := false     # weekly-challenge run: fixed week-derived seed
var kills := 0
var targeting := false   # mage fireball aim mode
var doors_opened := []   # vault doors opened on this floor: [[x,y], ...]
var seen_foes := {}      # enemy ids spotted this run (for the bestiary)
var kill_counts := {}    # enemy id -> kills this run
var vid_ctr := 0         # stable visual id per foe, for the view's animations
var meta_baseline := {}  # enemy id -> kills already folded into meta.json
var torches_lit := 0     # run stats, for achievements
var vaults_opened := 0
var elite_kills := 0
var boss_kills := 0
var perk_offers := []    # perk ids offered for the pending choice
var perk_queue := 0      # level-ups waiting for a perk pick; blocks actions
var talent_queue := 0    # level-ups waiting for a talent pick (levels 5, 10, 15)
var talent_offers := []  # talent ids offered for the pending choice
var undying_used := false # the Undying Heart has already spent itself this floor

func _idx(x:int,y:int)->int: return y*w + x
func inb(x:int,y:int)->bool: return x>=0 and y>=0 and x<w and y<h
func tile_at(p:Vector2i)->int:
	if not inb(p.x,p.y): return DB.T.WALL
	return type_arr[_idx(p.x,p.y)]
func walkable(p:Vector2i)->bool:
	var t := tile_at(p)
	return t==DB.T.FLOOR or t==DB.T.LAVA or t==DB.T.ICE   # lava bites; ice slides
func is_stairs(p:Vector2i)->bool: return p==dungeon["stairs"]

# ---------------- run setup ----------------
var diff := "normal"   # key into DB.DIFFS; scales foes and rewards

func new_run(class_id:String, seed_val:int, difficulty:String = "normal"):
	seed_base = seed_val
	depth = 1
	turn = 0
	alive = true
	death_by = ""
	won = false
	ng_plus = 0
	daily = false
	weekly = false
	kills = 0
	hireling = {}
	hireling2 = {}
	relics = []
	relic_stone = 0
	floor_mod = ""
	events = []
	lore_found = []
	fairy_blessings = 0
	caravan_trades = 0
	insured = false
	insured_paid = 0
	guild_disc = 0
	meta_bounty_base = 0
	bounties_taken = []
	bounties_done = 0
	vid_ctr = 0
	diff = difficulty if DB.DIFFS.has(difficulty) else "normal"
	perk_offers.clear()
	perk_queue = 0
	talent_offers.clear()
	talent_queue = 0
	undying_used = false
	ground_log.clear()
	seen_foes.clear()
	kill_counts.clear()
	meta_baseline.clear()
	torches_lit = 0
	vaults_opened = 0
	elite_kills = 0
	boss_kills = 0
	var c:Dictionary = DB.CLASSES[class_id]
	player = {
		"class": class_id, "name": c["name"], "sprite": c["sprite"],
		"pos": Vector2i.ZERO,
		"hp": c["hp"], "maxhp": c["hp"], "mp": c["mp"], "maxmp": c["mp"],
		"base_atk": c["atk"], "base_def": c["def"], "fov": c["fov"],
		"level": 1, "xp": 0, "xp_next": 20, "gold": 0,
		"train_n": 0,
		"inv": [], "weapon": "", "armor": "", "ring": "", "cursed": "",
		"helm": "", "gloves": "", "pants": "", "boots": "", "amulet": "",
		"st": {}, "perks": {}, "talents": {},
		"power_strike": false, "cd": {},
	}
	# starting kit
	if class_id=="warrior": _give("wpn_sword"); _give("arm_shield")
	elif class_id=="mage": _give("wpn_staff")
	elif class_id=="rogue": _give("wpn_dagger")
	elif class_id=="cleric": _give("wpn_dagger")
	elif class_id=="ranger": _give("wpn_spear")
	elif class_id=="monk": _give("arm_shield")
	_give("pot_red"); _give("pot_red")
	_give("torch")
	_gen_depth()
	say("You enter the %s. Depth 1." % biome["name"])
	say("You carry a torch — light it before the dark closes in.")

func _give(id:String):
	player["inv"].append(id)

func _gen_depth():
	undying_used = false   # the Undying Heart beats once per floor
	dungeon = DungeonGen.generate(depth, seed_base + depth*7919)
	w = dungeon["w"]; h = dungeon["h"]
	type_arr = dungeon["type"]; atlas_arr = dungeon["atlas"]
	biome = dungeon["biome"]
	explored.resize(w*h); visible.resize(w*h)
	for i in range(w*h): explored[i]=false; visible[i]=false
	player["pos"] = dungeon["start"]
	enemies.clear(); items.clear(); traps.clear(); shrines.clear(); projectiles.clear()
	events.clear()
	lore_tablets.clear()
	merchant = {}
	doors_opened.clear()
	# a floor modifier is rolled for every floor (a quarter stay plain;
	# boss floors are always plain so the fight itself stays predictable)
	if depth % DB.BOSS_DEPTH == 0 or randf() < 0.25:
		floor_mod = ""
	else:
		floor_mod = str(DB.FLOOR_MOD_IDS.pick_random())
	_spawn_things()
	_place_hireling_near()
	_refresh_visible()
	say("--- Depth %d — %s ---" % [depth, biome["name"]])
	if floor_mod != "":
		say("This floor bears the %s: %s" % [DB.FLOOR_MODS[floor_mod]["name"], DB.FLOOR_MODS[floor_mod]["desc"]])

## The gold multiplier the current floor modifier grants (1.0 when plain).
func _gold_mult() -> float:
	if floor_mod == "blood_moon": return 1.5
	if floor_mod == "midas_touched": return 2.0
	return 1.0

# ---------------- floor events ----------------
## Floor events may appear mid-floor. One event at a time; the merchant only
## when the floor has no shop of its own. Caches and runes join the same list.
func _spawn_event():
	var kind := "fairy"
	if merchant.is_empty() and randf() < 0.4: kind = "merchant"
	if kind == "fairy" and depth >= 5 and randf() < 0.35: kind = "king"
	# New arrivals use the same event list as the old fairy/merchant events.
	if kind == "fairy" and depth >= 3 and randf() < 0.12: kind = "cache"
	if kind == "fairy" and depth >= 4 and randf() < 0.12: kind = "rune"
	if kind == "king":
		var ke := _make_enemy("slime_king", _free_cell(5, []))
		enemies.append(_promote_king(ke))
		say("A vast gelatinous crown wobbles into view — the Slime King!")
		Audio.play("curse", -4.0)
		_refresh_visible()
		return
	var c := _free_cell(5, [])
	var fairy_m := kind == "merchant" and randf() < 0.3
	var dealer_m := kind == "merchant" and not fairy_m and randf() < 0.25
	var cursed_m := dealer_m and randf() < 0.4
	var ttl := 0
	if kind == "merchant": ttl = 25
	elif kind == "cache": ttl = 30
	elif kind == "rune": ttl = 20
	events.append({"kind": kind, "pos": c, "t": ttl,
		"fairy": fairy_m, "dealer": dealer_m, "cursed": cursed_m})
	if kind == "merchant":
		if fairy_m:
			say("A fairy merchant's stall shimmers into being, heavy with small wonders...")
		elif dealer_m:
			if cursed_m:
				say("A hooded pack reeks of old curses — someone sells ill gear here...")
			else:
				say("An arms dealer's pack clinks with good steel somewhere in the dark...")
		else:
			say("A wandering merchant's cart glints somewhere in the dark...")
	elif kind == "cache":
		say("A sealed cache glints somewhere in the dark...")
	elif kind == "rune":
		say("A watch rune pulses somewhere nearby...")
	else:
		say("A glimmer of fairy-light drifts somewhere nearby...")
	Audio.play("curse", -6.0)

## The event the hero stands beside, or null.
func event_near() -> Variant:
	for ev in events:
		if float(player["pos"].distance_to(ev["pos"])) <= 1.5: return ev
	return null

## F near an event: the fairy blesses and vanishes; the merchant sets up camp.
## Returns true when something happened (so the caller can refresh the UI).
func _event_interact() -> bool:
	var ev = event_near()
	if ev == null: return false
	var kind := str(ev["kind"])
	if kind == "fairy":
		_fairy_blessing()
	elif kind == "merchant":
		if bool(ev.get("fairy", false)):
			merchant = {"pos": ev["pos"], "stock": _make_fairy_stock(), "hire": [],
				"bounties": [], "wander": true, "fairy": true}
			say("The fairy merchant flutters her hands — small wonders, small prices!")
		elif bool(ev.get("dealer", false)):
			if bool(ev.get("cursed", false)):
				merchant = {"pos": ev["pos"], "stock": _make_cursed_stock(), "hire": [],
					"bounties": [], "wander": true, "dealer": true, "cursed": true}
				say("The hooded dealer lays out gear that hums faintly. \"Everything has a price,\" they whisper.")
			else:
				merchant = {"pos": ev["pos"], "stock": _make_dealer_stock(), "hire": [],
					"bounties": [], "wander": true, "dealer": true}
				say("The arms dealer spreads a rack of gleaming steel. No small talk — only edges.")
		else:
			merchant = {"pos": ev["pos"], "stock": _make_shop_stock(), "hire": _hire_options(),
				"bounties": _make_bounties(), "wander": true}
			say("The wandering merchant unfolds a wobbly counter. Trade while it lasts!")
		Audio.play("open")
	elif kind == "cache":
		var gold := 10 + depth*3
		player["gold"] = int(player["gold"]) + gold
		var supply := "pot_red" if randf() < 0.5 else "pot_blue"
		_give(supply)
		say("The sealed cache yields %d gold and a %s." % [gold, DB.ITEMS[supply]["name"]])
		Audio.play("gold")
	elif kind == "rune":
		for i in range(w*h):
			if type_arr[i] != DB.T.WALL: explored[i] = true
		add_status(player, "atkup", 3, 2)
		_refresh_visible()
		say("The watch rune reveals the floor and grants Empowered for 3 turns.")
		Audio.play("bless")
	else:
		return false
	events.erase(ev)
	return true

func _fairy_blessing():
	fairy_blessings += 1
	var r := randi() % 4
	if r == 0:
		var healed := maxi(1, int(int(player["maxhp"]) * 0.6))
		player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + healed))
		say("The fairy bathes you in light — %d HP restored!" % healed)
	elif r == 1:
		var g := 15 + depth*3
		player["gold"] += g
		say("The fairy drops a pouch — %d gold!" % g)
	elif r == 2:
		add_status(player, "atkup", 4, 3)
		say("The fairy sings a war-song — your strikes glow with power!")
	else:
		var cleansed := 0
		for bad in ["poison", "burn", "weak"]:
			if has_status(player, bad):
				(player["st"] as Dictionary).erase(bad); cleansed += 1
		say("The fairy washes the %s away." % ("afflictions" if cleansed != 1 else "affliction"))
	Audio.play("levelup")
	fx.emit(player["pos"], "blessed", Color(1.0,0.8,0.95))

## The tablet the hero stands beside, or null.
func tablet_near() -> Variant:
	for tb in lore_tablets:
		if float(player["pos"].distance_to(tb["pos"])) <= 1.5: return tb
	return null

## Reads the tablet beside the hero: the fragment joins the run's collection.
func read_tablet() -> bool:
	var tb = tablet_near()
	if tb == null: return false
	var lid := str(tb["id"])
	lore_tablets.erase(tb)
	if not lore_found.has(lid): lore_found.append(lid)
	var frag:Dictionary = DB.LORE[lid]
	say("Tablet — %s: %s" % [frag["title"], frag["text"]])
	Audio.play("bless")
	fx.emit(player["pos"], "lore", Color(0.6,0.9,1.0))
	return true

## Per-turn upkeep: the wandering merchant's patience, and the odd new arrival.
func _tick_events():
	var gone := []
	for ev in events:
		var ttl := int(ev.get("t", 0))
		if ttl > 0:
			ev["t"] = ttl - 1
			if int(ev["t"]) <= 0: gone.append(ev)
	for ev in gone:
		var kind := str(ev["kind"])
		events.erase(ev)
		if kind == "merchant":
			say("The wandering merchant's cart rolls off into the dark.")
		elif kind == "cache":
			say("The sealed cache crumbles and disappears.")
		elif kind == "rune":
			say("The watch rune fades into the stone.")
	if events.is_empty() and alive and depth >= 2 and randf() < 0.05:
		_spawn_event()

func _floor_cells() -> Array:
	var out := []
	for y in range(h):
		for x in range(w):
			if type_arr[_idx(x,y)]==DB.T.FLOOR:
				out.append(Vector2i(x,y))
	return out

func _free_cell(min_dist:int, avoid:Array) -> Vector2i:
	var cells := _floor_cells()
	cells.shuffle()
	for c in cells:
		if c==dungeon["stairs"]: continue
		if c==player["pos"]: continue
		if c.distance_to(player["pos"]) < min_dist: continue
		var clash := false
		for a in avoid: if a==c: clash=true; break
		if not clash: avoid.append(c); return c
	return player["pos"]

func _spawn_things():
	var avoid:Array = []
	var vault:Dictionary = dungeon.get("vault", {})
	for vc in vault.get("cells", []):
		avoid.append(vc)
	if not vault.is_empty():
		avoid.append(vault["door"])
	# enemies
	var is_boss := depth % DB.BOSS_DEPTH == 0
	var n := 4 + int(depth*1.4)
	if is_boss: n = max(2, n/2)
	if floor_mod == "swarm": n = int(n*1.5)
	var pool := DB.enemy_pool(depth)
	for i in range(n):
		var pos := _free_cell(8, avoid)
		var eid:String = pool.pick_random()
		enemies.append(_make_enemy(eid, pos))
	# a treasure goblin slips in on some floors (from depth 2, never on bosses)
	if not is_boss and depth >= 2 and randf() < 0.30:
		enemies.append(_make_enemy("goblin", _free_cell(8, avoid)))
	# a Void Herald slips in on some deeper floors (from depth 4), escorted by
	# wraiths once the wraiths themselves are deep enough
	if not is_boss and depth >= 4 and randf() < 0.20:
		var hpos := _free_cell(8, avoid)
		var he := _make_enemy("herald", hpos)
		enemies.append(he)
		if depth >= 9:
			for w in range(2):
				enemies.append(_make_enemy("wraith", _free_cell(6, avoid)))
	if is_boss:
		var cycle := int(depth / DB.BOSS_DEPTH)
		var bid := DB.boss_for(cycle)
		var b:Dictionary = DB.BOSSES[bid].duplicate(true)
		var pos := _free_cell(10, avoid)
		var dfc:Dictionary = DB.DIFFS[diff]
		var scale := 1.0 + (depth-1)*0.05
		var ngm := 1.0 + 0.4*float(ng_plus)
		var boss_enemy:Dictionary = {
			"id": bid, "name": b["name"], "sprite": b["sprite"], "pos": pos,
			"hp": int(b["hp"]*scale*float(dfc["foe_hp"])*ngm), "maxhp": int(b["hp"]*scale*float(dfc["foe_hp"])*ngm),
			"atk": int(b["atk"]*scale*float(dfc["foe_atk"])*ngm), "def": b["def"],
			"res": int(b.get("res", 0)),
			"xp": int(b["xp"]*(1.0+0.25*float(ng_plus))),
			"tint": b.get("tint", Color.WHITE), "scale": b["scale"],
			"ranged": bool(b.get("ranged", false)),
			"ranged_dmg": int(b.get("ranged_dmg", 0)),
			"range": int(b.get("range", 0)),
			"burn": bool(b.get("burn", false)),
			"onhit": b.get("onhit", {}),
			"drain": bool(b.get("drain", false)),
			"enraged": false, "phase_index": 0, "phase_name": "", "intent": "", "multi_phase": true,
			"elite": false, "boss": true, "final": depth % MAX_DEPTH == 0,
			"st": {}, "alive": true,
		}
		_plan_intent(boss_enemy)
		enemies.append(boss_enemy)
		say("A terrible presence stirs... %s awaits!" % b["name"])
		# two elite guards stand watch over the throne
		for g in range(2):
			var gpos := _free_cell(6, avoid)
			var ge := _make_enemy(pool.pick_random(), gpos)
			_promote_elite(ge)
			enemies.append(ge)
		say("Elite guards bar the way to the %s!" % b["name"])
	# items
	var max_tier := clampi(1 + int(depth/3), 1, 5)
	var tier := DB.item_by_tier(max_tier)
	_place_item(_free_cell(4, avoid), tier["weapon"]) if tier["weapon"]!="" else null
	_place_item(_free_cell(4, avoid), tier["armor"]) if tier["armor"]!="" else null
	for i in range(2 + rng_count()):
		_place_item(_free_cell(3, avoid), "pot_%s" % ["red","blue","green","clear"].pick_random())
	for i in range(2 + int(depth/4.0)):
		_place_item(_free_cell(3, avoid), "torch")
	if depth >= 2:
		_place_item(_free_cell(3, avoid), "wand")
	if depth >= 4:
		_place_item(_free_cell(3, avoid), "wpn_gloomblade" if randf()<0.5 else "arm_dreadmail")
	if depth >= 3:
		_place_item(_free_cell(3, avoid), ["ring_power","ring_sight","ring_greed","ring_keen","ring_void"].pick_random())
	if depth >= 2 and randf() < 0.6:
		var st3 := clampi(1 + int(depth/3), 1, 5)
		var sp2 := []
		for t in DB.SLOT_TIERS:
			if t <= st3: sp2.append_array(DB.SLOT_TIERS[t])
		if not sp2.is_empty(): _place_item(_free_cell(3, avoid), sp2.pick_random())
	for i in range(3 + depth/2):
		_place_item(_free_cell(2, avoid), "gold", rng_amount())
	# chests (from depth 3 some are locked fast and want a key)
	for i in range(1 + int(rng_count()*0.6)):
		_place_item(_free_cell(4, avoid), "chest")
		if depth >= 3 and randf() < 0.35:
			items[items.size()-1]["locked"] = true
	# traps (never on boss floors, to keep boss fights fair)
	if not is_boss:
		var nt := 2 + int(depth*0.5)
		for i in range(nt):
			traps.append({"pos": _free_cell(3, avoid),
				"hidden": randf() < float(DB.TRAP["hidden"]), "armed": true})
	# shrines (from depth 2; a second one sometimes on deep floors)
	var ns := 1 if depth >= 2 else 0
	if depth >= 8 and randf() < 0.5: ns += 1
	for i in range(ns):
		shrines.append({"pos": _free_cell(6, avoid), "used": false})
	# lore tablets (a fragment of the Hollow King's story; never on boss floors)
	if not is_boss:
		var lore_ids := DB.LORE.keys()
		var ntl := 2 if (depth >= 5 or randf() < 0.35) else 1
		for i in range(ntl):
			lore_tablets.append({"pos": _free_cell(5, avoid), "id": str(lore_ids[randi() % lore_ids.size()])})
	# merchant (every 3rd floor, never on a boss floor)
	if depth >= 2 and depth % 3 == 0 and not is_boss:
		merchant = {"pos": _free_cell(6, avoid), "stock": _make_shop_stock(),
			"hire": _hire_options(), "bounties": _make_bounties()}
	# the vault's hoard: rich loot sealed behind the door
	if not vault.is_empty():
		var vcells:Array = vault["cells"]
		_place_item(vcells[0], "gold", 40 + depth*6)
		_place_item(vcells[1], "pot_red")
		_place_item(vcells[2], "pot_%s" % ["blue","green","clear"].pick_random())
		if tier["weapon"] != "" and (seed_base + depth) % 2 == 0:
			_place_item(vcells[4], tier["weapon"])
		say("You sense a hidden vault somewhere on this floor.")

## Choose the action the foe will carry out on its next turn. The string is
## saved with the enemy so a loaded run keeps the same telegraph.
func _plan_intent(e:Dictionary):
	if bool(e.get("alive", true)) == false: return
	var ep:Vector2i = e["pos"]
	var pp:Vector2i = player["pos"]
	var dist := ep.distance_to(pp)
	var planned := "wander"
	if str(e.get("id", "")) == "herald":
		planned = "buff"
	elif DB.FLEE_ALWAYS.has(str(e.get("id", ""))) and _flee_step(e) != ep:
		planned = "flee"
	elif dist <= 1.5:
		planned = "attack"
	elif bool(e.get("ranged", false)) and dist <= float(e.get("range", 6)):
		planned = "ranged"
	elif sees(ep) or dist < 10.0:
		planned = "chase"
	e["intent"] = planned

## Text intended for a foe tooltip or an intent readout.
func intent_text(e:Dictionary) -> String:
	match str(e.get("intent", "")):
		"attack": return "Intent: melee attack"
		"ranged": return "Intent: ranged attack"
		"flee": return "Intent: flee"
		"buff": return "Intent: empower nearby foes"
		"chase": return "Intent: pursue"
		"wander": return "Intent: wander"
		_: return "Intent: unknown"

## A boss crossing one of its thresholds changes form instead of dying. Each
## form gets a fresh HP pool, so no loot or win can happen before the last form.
func _check_boss_phase(e:Dictionary) -> bool:
	if not bool(e.get("boss", false)) or not bool(e.get("multi_phase", false)) \
			or bool(e.get("alive", true)) == false: return false
	var phases:Array = DB.BOSS_PHASES.get(str(e.get("id", "")), [])
	var idx := int(e.get("phase_index", 0))
	if idx >= phases.size(): return false
	var phase:Dictionary = phases[idx]
	if float(e["hp"]) > float(e["maxhp"]) * float(phase.get("at", 0.0)): return false
	idx += 1
	e["phase_index"] = idx
	e["phase_name"] = str(phase.get("name", e["name"]))
	e["hp"] = int(e["maxhp"])
	e["atk"] = maxi(1, int(int(e["atk"]) * float(phase.get("atk_mult", 1.0))))
	e["def"] = int(e.get("def", 0)) + int(phase.get("def_add", 0))
	say("%s shifts into %s!" % [e["name"], e["phase_name"]])
	fx.emit(e["pos"], str(e["phase_name"]), Color(1.0,0.35,0.25))
	Audio.play("curse")
	return true

## The single damage path used by every source that can hurt a foe. It returns
## true only when the foe is actually ready to die; callers then award loot.
func _damage_enemy(e:Dictionary, dmg:int) -> bool:
	if bool(e.get("alive", true)) == false: return false
	e["hp"] = int(e["hp"]) - dmg
	if _check_boss_phase(e): return false
	if int(e["hp"]) <= 0: return true
	_check_enrage(e)
	return false

## Damage after the foe's resistance (a flat % cut; never below 1). A weapon's
## res_shred dulls the cut for the hero's own strikes, not a hireling's.
func _res_dmg(e, dmg:int, by_player:=false) -> int:
	var r := int(e.get("res", 0))
	if by_player and r > 0 and str(player["weapon"]) != "":
		r = maxi(0, r - int(DB.ITEMS[player["weapon"]].get("res_shred", 0)))
	if r <= 0: return dmg
	return maxi(1, int(dmg) * (100 - r) / 100)

## Promotes a built enemy dict to elite: the standard multipliers, gold tint,
## larger scale and the "Elite" name prefix.
## The Slime King: a one-off mini-boss, tougher than an elite and gold-tinted.
func _promote_king(en:Dictionary) -> Dictionary:
	if bool(en.get("king", false)): return en
	en["hp"] = int(int(en["hp"])*2.6)
	en["maxhp"] = en["hp"]
	en["atk"] = int(int(en["atk"])*1.4)
	en["def"] = int(int(en["def"])+2)
	en["xp"] = int(int(en["xp"])*3)
	en["scale"] = 1.45
	en["king"] = true
	return en

func _promote_elite(en:Dictionary) -> Dictionary:
	if bool(en.get("elite", false)): return en   # already elite: never doubled
	en["hp"] = int(int(en["hp"])*float(DB.ELITE["hp"]))
	en["maxhp"] = en["hp"]
	en["atk"] = int(int(en["atk"])*float(DB.ELITE["atk"]))
	en["xp"] = int(int(en["xp"])*float(DB.ELITE["xp"]))
	en["tint"] = DB.ELITE["tint"]; en["scale"] = 1.3
	if not str(en["name"]).begins_with(str(DB.ELITE["prefix"])):
		en["name"] = "%s %s" % [DB.ELITE["prefix"], en["name"]]
	en["elite"] = true
	return en

func _make_enemy(eid:String, pos:Vector2i) -> Dictionary:
	var e:Dictionary = DB.ENEMIES[eid]
	var dfc:Dictionary = DB.DIFFS[diff]
	var scale := 1.0 + (depth-1)*0.06
	var ngm := 1.0 + 0.4*float(ng_plus)
	var elite := randf() < float(DB.ELITE["chance"])
	var hp := int(e["hp"]*scale*float(dfc["foe_hp"])*ngm)
	var atk := int(e["atk"]*scale*float(dfc["foe_atk"])*ngm)
	if floor_mod == "blood_moon":
		hp = int(hp*1.3); atk = int(atk*1.3)
	elif floor_mod == "swarm":
		hp = maxi(1, int(hp*0.7))
	var xp := int(e["xp"]*scale*(1.0+0.25*float(ng_plus)))
	var tint:Color = e.get("tint", Color.WHITE)
	var ename := str(e["name"])
	var en := {
		"id": eid, "name": ename, "sprite": e["sprite"], "pos": pos,
		"hp": hp, "maxhp": hp, "atk": atk,
		"def": int(e["def"] + (depth-1)*0.3), "xp": xp,
		"res": int(e.get("res", 0)),
		"tint": tint, "scale": 1.0,
		"ranged": bool(e.get("ranged", false)),
		"ranged_dmg": int(e.get("ranged_dmg", 0)),
		"range": int(e.get("range", 0)),
		"burn": bool(e.get("burn", false)),
		"onhit": e.get("onhit", {}),
		"drain": bool(e.get("drain", false)),
		"enraged": false, "phase_index": 0, "phase_name": "", "intent": "",
		"elite": false, "boss": false, "final": false,
		"st": {}, "alive": true, "vid": vid_ctr,
	}
	vid_ctr += 1
	if elite: _promote_elite(en)
	_plan_intent(en)
	return en

func _make_shop_stock() -> Array:
	var stock := []
	var max_tier := clampi(1 + int(depth/3), 1, 5)
	for id in DB.SHOP_POTIONS:
		stock.append({"id": id, "price": _potion_price(id)})
	stock.append({"id": "torch", "price": 15})
	stock.append({"id": "wand", "price": 35})
	stock.append({"id": "scroll", "price": 60})
	stock.append({"id": "scroll_map", "price": 50})
	stock.append({"id": "scroll_blink", "price": 45})
	stock.append({"id": "shard_echo", "price": 70})
	if depth >= 6:
		var cg := "wpn_gloomblade" if randf()<0.5 else "arm_dreadmail"
		stock.append({"id": cg, "price": _gear_price(cg)})
	if depth >= 4:
		var rpool := ["ring_power","ring_sight","ring_greed","ring_keen","ring_void"]
		if depth >= 6: rpool.append("ring_ember")   # the ward rings appear where lava does
		var rg := str(rpool.pick_random())
		stock.append({"id": rg, "price": int(DB.ITEMS[rg]["price"])})
	var spool := []
	for t in DB.SLOT_TIERS:
		if t <= max_tier: spool.append_array(DB.SLOT_TIERS[t])
	if not spool.is_empty():
		var sid := str(spool.pick_random())
		stock.append({"id": sid, "price": _gear_price(sid)})
	var tier := DB.item_by_tier(max_tier)
	if tier["weapon"] != "": stock.append({"id": tier["weapon"], "price": _gear_price(tier["weapon"])})
	if tier["armor"] != "": stock.append({"id": tier["armor"], "price": _gear_price(tier["armor"])})
	return stock
func _potion_price(id:String)->int:
	var d:Dictionary = DB.ITEMS[id]
	return 35 if d.has("buff") else 20
func _gear_price(id:String)->int:
	return 40 + int(DB.ITEMS[id].get("tier",1))*30

## The fairy merchant's stall: consumables at three-quarters price, and a blessing.
func _make_fairy_stock() -> Array:
	var stock := []
	for id in DB.SHOP_POTIONS:
		stock.append({"id": id, "price": maxi(5, int(_potion_price(id)*0.75))})
	stock.append({"id": "torch", "price": 11})
	stock.append({"id": "scroll", "price": 45})
	stock.append({"id": "scroll_map", "price": 37})
	stock.append({"id": "scroll_blink", "price": 33})
	stock.append({"id": "shard_echo", "price": 52})
	# one rare ring, hoarded from the deep and marked up
	var rings := ["ring_sight", "ring_greed", "ring_keen", "ring_void"]
	var rid:String = rings[randi() % rings.size()]
	stock.append({"id": rid, "price": int(float(DB.ITEMS[rid]["price"]) * 1.5)})
	stock.append({"id": "fairy_bless", "price": 40 + depth*3})
	return stock

## The cursed dealer: ill gear cheap, and the cure dearer than ever.
func _make_cursed_stock() -> Array:
	var stock := []
	for gid in ["wpn_gloomblade", "arm_dreadmail"]:
		stock.append({"id": gid, "price": maxi(5, int(float(_gear_price(gid)) * 0.6))})
	stock.append({"id": "scroll", "price": 75})   # the cure, marked up (shops ask 60)
	stock.append({"id": "shard_echo", "price": 60})
	return stock

## The arms dealer's rack: this floor's best gear at a premium, never trinkets.
func _make_dealer_stock() -> Array:
	var stock := []
	var max_tier := clampi(1 + int(depth/3), 1, 5)
	var t := DB.item_by_tier(max_tier)
	for key in ["weapon", "armor"]:
		var gid := str(t[key])
		if gid == "": continue
		stock.append({"id": gid, "price": int(float(_gear_price(gid)) * 1.5)})
	if depth >= 4:
		var rg := str(["ring_power","ring_keen","ring_void","ring_ember"].pick_random())
		stock.append({"id": rg, "price": int(float(DB.ITEMS[rg]["price"]) * 1.5)})
	return stock

func shop_buy(index:int) -> bool:
	if merchant.is_empty(): return false
	if index < 0 or index >= merchant["stock"].size(): return false
	var entry:Dictionary = merchant["stock"][index]
	var price := int(entry["price"])
	if guild_disc > 0: price = maxi(1, int(float(price) * (100.0 - float(guild_disc)) / 100.0))
	if int(player["gold"]) < price:
		say("You can't afford that."); Audio.play("bump", -6.0); return false
	var id:String = entry["id"]
	player["gold"] = int(player["gold"]) - price
	if id == "fairy_bless":
		_fairy_blessing()
		merchant["stock"].erase(entry)
		if bool(merchant.get("wander", false)): caravan_trades += 1
		Audio.play("buy")
		say("A blessing, bought and paid — the fairy merchant giggles.")
		return true
	_give(id)
	merchant["stock"].erase(entry)
	if bool(merchant.get("wander", false)): caravan_trades += 1
	Audio.play("buy")
	say("Bought %s for %d gold." % [DB.ITEMS[id]["name"], price])
	return true

## Restock: pay gold for a fresh roll of the merchant's stock. Fairs keep their
## own wares; the cost climbs with depth. Does not consume a turn.
func restock_cost() -> int: return 25 + depth*5
func insurance_cost() -> int: return 20 + depth*3

## Buy purse insurance: the next goblin theft is paid back in full, once.
func buy_insurance() -> bool:
	if insured: return false
	var c := insurance_cost()
	if int(player["gold"]) < c: return false
	player["gold"] = int(player["gold"]) - c
	insured = true
	Audio.play("gold")
	say("The merchant stamps a writ on your purse — insured against thieves.")
	return true

func shop_restock() -> bool:
	if merchant.is_empty(): return false
	if bool(merchant.get("fairy", false)):
		say("The fairy merchant shrugs — her wares are what the wind brought."); return false
	var cost := restock_cost()
	if int(player["gold"]) < cost:
		say("Restocking costs %d gold — your purse is too light." % cost)
		Audio.play("bump", -6.0); return false
	player["gold"] = int(player["gold"]) - cost
	if bool(merchant.get("cursed", false)):
		merchant["stock"] = _make_cursed_stock()
		say("The hooded dealer vanishes — and returns with the same ill wares!")
	elif bool(merchant.get("dealer", false)):
		merchant["stock"] = _make_dealer_stock()
		say("The dealer disappears into the dark — and returns with a fuller rack!")
	else:
		merchant["stock"] = _make_shop_stock()
		say("The merchant rummages in a satchel that should not fit — fresh wares!")
	Audio.play("buy")
	return true

func merchant_near() -> Variant:
	if merchant.is_empty(): return null
	if float(player["pos"].distance_to(merchant["pos"])) <= 1.5: return merchant
	return null

# ---------------- bounties ----------------
## Two bounty offers for this merchant: hunt down foes of one kind for gold.
func _make_bounties() -> Array:
	var pool: Array = DB.enemy_pool(depth)
	var out := []
	for i in range(2):
		var eid: String = pool.pick_random()
		var dupe := false
		for o in out:
			if str(o["id"]) == eid: dupe = true; break
		if dupe: continue
		var need := 4 + depth + randi() % 4
		# a proven hunter's word is worth more: +25% per bounty already completed
		var mult := 1.0 + 0.25 * float(bounties_done)
		out.append({"id": eid, "need": need,
			"reward": int(need * (8 + depth) * mult), "chain": bounties_done})
	return out

## Takes a bounty offer (no turn spent). One hunt per foe kind at a time.
func take_bounty(idx:int) -> bool:
	if merchant.is_empty(): return false
	var offers:Array = merchant.get("bounties", [])
	if idx < 0 or idx >= offers.size(): return false
	var o:Dictionary = offers[idx]
	var eid := str(o["id"])
	for b in bounties_taken:
		if str(b["id"]) == eid:
			say("That bounty is already yours."); Audio.play("bump", -6.0); return false
	bounties_taken.append({"id": eid, "need": int(o["need"]), "done": 0, "reward": int(o["reward"])})
	say("Bounty taken: slay %d %s for %d gold." % [int(o["need"]), DB.ENEMIES[eid]["name"], int(o["reward"])])
	Audio.play("buy")
	return true

# ---------------- hirelings ----------------
## Which mercenaries this merchant offers (those the depth unlocks).
func _hire_options() -> Array:
	var out := []
	for id in DB.HIRELINGS.keys():
		var d:Dictionary = DB.HIRELINGS[id]
		if depth >= int(d["min"]):
			out.append({"id": id, "price": int(d["price"])})
	return out

## Both slots remain dictionaries so old saves and the existing first-slot view
## stay valid. The second slot is simply empty until it is unlocked.
func _party() -> Array:
	return [hireling, hireling2]

func _second_slot_unlocked() -> bool:
	return int(player.get("level", 1)) >= int(DB.HIRELING_SECOND_LEVEL)

## A free tile next to the hero for a new hireling to stand on.
func _hire_cell(avoid:Array = []) -> Vector2i:
	var pp:Vector2i = player["pos"]
	var opts:Array = []
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
			Vector2i(1,1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1)]:
		var t:Vector2i = pp + d
		if avoid.has(t) or t == pp: continue
		if walkable(t) and enemy_at(t) == null: opts.append(t)
	if not opts.is_empty(): return opts.pick_random()
	return pp

func _make_hireling(entry:Dictionary) -> Dictionary:
	var d:Dictionary = DB.HIRELINGS[str(entry["id"])]
	var avoid:Array = []
	for h in _party():
		if not h.is_empty(): avoid.append(h["pos"])
	return {
		"id": str(entry["id"]), "name": d["name"], "sprite": d["sprite"], "tint": d.get("tint", Color.WHITE),
		"pos": _hire_cell(avoid), "hp": int(d["hp"]), "maxhp": int(d["hp"]),
		"atk": int(d["atk"]), "def": int(d["def"]), "xp": 0, "level": 1,
		"ranged": bool(d.get("ranged", false)),
		"ranged_dmg": int(d.get("ranged_dmg", 0)), "range": int(d.get("range", 0)),
	}

## Keeps both companions beside the hero across a descent without stacking them.
func _place_hireling_near():
	var avoid:Array = []
	for h in _party():
		if h.is_empty(): continue
		h["pos"] = _hire_cell(avoid)
		avoid.append(h["pos"])

## Buys a contract into the first free slot. The second slot opens at level 6.
func hire_from_merchant(index:int) -> bool:
	if merchant.is_empty(): return false
	var opts:Array = merchant.get("hire", [])
	if index < 0 or index >= opts.size(): return false
	var entry:Dictionary = opts[index]
	var price := int(entry["price"])
	var slot := 0
	if not hireling.is_empty():
		if not hireling2.is_empty():
			say("Both companion slots are already filled."); return false
		if not _second_slot_unlocked():
			say("A second companion can join at hero level %d." % int(DB.HIRELING_SECOND_LEVEL)); return false
		slot = 1
	if int(player["gold"]) < price:
		say("You can't afford that."); Audio.play("bump", -6.0); return false
	player["gold"] = int(player["gold"]) - price
	var h := _make_hireling(entry)
	if slot == 0:
		hireling = h
		say("%s joins your party!" % h["name"])
	else:
		hireling2 = h
		say("%s joins the second companion slot!" % h["name"])
	opts.erase(entry)
	Audio.play("buy")
	_hire_quip(true)
	return true

## Each companion acts after the foes: fight what is near, otherwise follow.
func _hire_act():
	for h in _party():
		if not h.is_empty(): _hire_act_one(h)

func _hire_act_one(h:Dictionary):
	var fp:Vector2i = h["pos"]
	var avoid:Array = []
	for other in _party():
		if not other.is_empty() and other != h: avoid.append(other["pos"])
	var tgt = null
	var tdist := 999.0
	for e in enemies:
		if e["alive"] == false: continue
		var d := fp.distance_to(e["pos"])
		if d < tdist: tdist = d; tgt = e
	if tgt != null and sees(tgt["pos"]):
		if tdist <= 1.5:
			_hire_melee_one(h, tgt); return
		if bool(h["ranged"]) and tdist <= float(h["range"]):
			_hire_shoot_one(h, tgt); return
		if tdist <= 6.0:
			h["pos"] = _step_toward(fp, tgt["pos"], null, avoid)
			return
	# nothing to fight: follow, teleporting when far behind
	var pp:Vector2i = player["pos"]
	if fp.distance_to(pp) > 5.0:
		h["pos"] = _hire_cell(avoid)
	elif fp != pp:
		h["pos"] = _step_toward(fp, pp, null, avoid)

## A level-3+ hireling lands a Finisher: +50% damage to foes below 30% HP.
func _hire_finisher(e) -> float:
	if hireling.is_empty(): return 1.0
	return _hire_finisher_for(hireling, e)

func _hire_finisher_for(h:Dictionary, e) -> float:
	if int(h.get("level", 1)) < 3: return 1.0
	if float(e["hp"]) <= float(e["maxhp"]) * 0.3: return 1.5
	return 1.0

func _hire_melee(e):
	if not hireling.is_empty(): _hire_melee_one(hireling, e)

func _hire_melee_one(h:Dictionary, e):
	var dmg := int((int(h["atk"]) + int(h["level"]) - 1
		+ randi_range(-1,1) - _eff_def(e)) * _hire_finisher_for(h, e))
	dmg = maxi(1, dmg)
	dmg = _res_dmg(e, dmg)
	_damage_enemy(e, dmg)
	fx.emit(e["pos"], "-%d" % dmg, Color(0.6,0.9,1.0))
	Audio.play("swing", -8.0)
	if int(e["hp"]) <= 0 and bool(e.get("alive", true)):
		_kill_enemy(e, true, h)
		_hire_xp_one(h, int(e["xp"]))
		return
	# the foe strikes back
	var ret := maxi(1, int(int(e["atk"]) * 0.35))
	h["hp"] = int(h["hp"]) - ret
	fx.emit(h["pos"], "-%d" % ret, Color(1.0,0.6,0.5))
	if int(h["hp"]) <= 0:
		Audio.play("enemydie")
		say("%s falls fighting the %s..." % [h["name"], e["name"]])
		h.clear()

func _hire_shoot(e):
	if not hireling.is_empty(): _hire_shoot_one(hireling, e)

func _hire_shoot_one(h:Dictionary, e):
	var dmg := maxi(1, int((int(h["ranged_dmg"]) + randi_range(-1,1) - _eff_def(e)/2) * _hire_finisher_for(h, e)))
	dmg = _res_dmg(e, dmg)
	_damage_enemy(e, dmg)
	fx.emit(e["pos"], "-%d" % dmg, Color(0.55,0.8,1.0))
	Audio.play("shoot", -6.0, randf_range(0.9,1.1))
	if int(e["hp"]) <= 0 and bool(e.get("alive", true)):
		_kill_enemy(e, true, h)
		_hire_xp_one(h, int(e["xp"]))

## The hireling levels up on its own kills: +4 HP, +1 ATK each level.
func _hire_xp(n:int):
	if not hireling.is_empty(): _hire_xp_one(hireling, n)

func _hire_xp_one(h:Dictionary, n:int):
	h["xp"] = int(h["xp"]) + n
	var need := 15 * int(h["level"])
	while int(h["xp"]) >= need:
		h["xp"] = int(h["xp"]) - need
		h["level"] = int(h["level"]) + 1
		h["maxhp"] = int(h["maxhp"]) + 4
		h["hp"] = mini(int(h["hp"]) + 4, int(h["maxhp"]))
		h["atk"] = int(h["atk"]) + 1
		say("%s grows stronger! (level %d)" % [h["name"], int(h["level"])])
		if int(h["level"]) == 3:
			say("%s has learned Finisher — +50%% damage to wounded foes!" % h["name"])
		_hire_quip(true)
		Audio.play("levelup")
		need = 15 * int(h["level"])

## What the merchant pays for an item: half its shop price.
func sell_value(id:String) -> int:
	if not DB.ITEMS.has(id): return 0
	var d:Dictionary = DB.ITEMS[id]
	match d["kind"]:
		"potion": return int(_potion_price(id)/2.0)
		"weapon","armor": return int(_gear_price(id)/2.0)
		"ring": return int(int(DB.ITEMS[id].get("price",80))/2.0)
		"tool":
			if id=="torch": return 7
			if id=="wand": return 17
			return 0
		_: return 0

## Sells one copy of an item from the backpack. Equipped gear is not touched.
func shop_sell(id:String) -> bool:
	if merchant.is_empty(): return false
	if not player["inv"].has(id): return false
	var v := sell_value(id)
	if v <= 0:
		say("The merchant has no use for that."); return false
	player["inv"].erase(id)
	player["gold"] = int(player["gold"]) + v
	Audio.play("gold")
	say("Sold %s for %d gold." % [DB.ITEMS[id]["name"], v])
	return true

## Permanent stat training bought at the merchant; each purchase costs more.
func train_cost() -> int:
	return 50 + 25*int(player.get("train_n", 0))

func do_train(kind:String) -> bool:
	if merchant.is_empty(): return false
	var c := train_cost()
	if int(player["gold"]) < c:
		say("You can't afford the training."); Audio.play("bump", -6.0); return false
	player["gold"] = int(player["gold"]) - c
	player["train_n"] = int(player.get("train_n", 0)) + 1
	if kind == "def":
		player["base_def"] = int(player["base_def"]) + 1
		say("Drilled on defenses. +1 defense.")
	else:
		player["base_atk"] = int(player["base_atk"]) + 1
		say("Drilled on footwork. +1 attack.")
	Audio.play("bless")
	return true

func rng_count()->int: return (seed_base + depth*13) % 3
func rng_amount()->int: return 5 + (seed_base + depth*17) % 25

func _place_item(pos:Vector2i, id:String, amount:int=1):
	if id=="": return
	if id=="gold":
		amount = maxi(1, int(amount * float(DB.DIFFS[diff]["gold_mult"])))
	items.append({"pos": pos, "id": id, "amount": amount})

# ---------------- derived stats ----------------
# ---------------- relics ----------------
## True when the hero carries the named relic (a boss-drop passive).
func has_relic(id:String) -> bool:
	return relics.has(id)

## Hands out a random relic the hero does not already carry. Returns "" when
## all five are held (the caller then drops gold instead).
func _drop_relic(p:Vector2i) -> String:
	var pool:Array = []
	for rid in DB.RELIC_IDS:
		if not relics.has(rid): pool.append(rid)
	if pool.is_empty(): return ""
	var rid:String = pool.pick_random()
	relics.append(rid)
	say("A relic is yours: %s — %s" % [DB.RELICS[rid]["name"], DB.RELICS[rid]["desc"]])
	Audio.play("levelup")
	fx.emit(p, DB.RELICS[rid]["name"], Color(1.0,0.85,0.3))
	return rid

## Lays a rare find on the ground where a foe fell. Skips anything the hero
## already carries or wears; bosses weigh uniques more heavily.
func _drop_rare(p:Vector2i, who:String, boss:bool):
	var pool := []
	for id in DB.ITEMS:
		var d:Dictionary = DB.ITEMS[id]
		if str(d.get("set","")) == "" and not bool(d.get("unique", false)): continue
		if (player["inv"] as Array).has(id): continue
		var worn := false
		for sk in ["weapon","armor","ring","helm","gloves","pants","boots","amulet"]:
			if str(player[sk]) == id: worn = true
		if worn: continue
		pool.append(id)
	if pool.is_empty(): return
	var id: String = pool.pick_random()
	if boss and randf() < 0.5:
		var ups := []
		for id2 in pool:
			if bool(DB.ITEMS[id2].get("unique", false)): ups.append(id2)
		if not ups.is_empty(): id = str(ups.pick_random())
	items.append({"pos": p, "id": id, "amount": 1, "locked": false})
	say("Something rare glimmers where the %s fell: %s!" % [who, DB.ITEMS[id]["name"]])
	Audio.play("pickup")
	fx.emit(p, str(DB.ITEMS[id]["name"]), Color(1.0,0.85,0.4))

## Sum explicit statistical modifiers from every worn item. Cursed gear uses
## this for its drawback instead of changing permanent base stats.
func _gear_mod(stat:String) -> int:
	var n := 0
	for sk in ["weapon","armor","ring","helm","gloves","pants","boots","amulet"]:
		var id := str(player.get(sk, ""))
		if id == "" or not DB.ITEMS.has(id): continue
		var mods:Dictionary = DB.ITEMS[id].get("mods", {})
		n += int(mods.get(stat, 0))
	return n

func atk_total()->int:
	var a := int(player["base_atk"])
	if player["weapon"]!="": a += int(DB.ITEMS[player["weapon"]]["atk"])
	if player["ring"]!="": a += int(DB.ITEMS[player["ring"]].get("atk",0))
	if player["gloves"]!="": a += int(DB.ITEMS[player["gloves"]].get("atk",0))
	if player["amulet"]!="": a += int(DB.ITEMS[player["amulet"]].get("atk",0))
	if player["helm"]!="": a += int(DB.ITEMS[player["helm"]].get("atk",0))
	a += _gear_mod("atk")
	if set_count("hollow") >= 2: a += 1
	a += status_power(player, "atkup")
	a -= status_power(player, "weak")
	return maxi(1, a)
func def_total()->int:
	var d := int(player["base_def"])
	if player["armor"]!="": d += int(DB.ITEMS[player["armor"]]["def"])
	for sk in ["helm","pants","boots","amulet"]:
		if player[sk]!="": d += int(DB.ITEMS[player[sk]].get("def",0))
	d += _gear_mod("def")
	if set_count("jailer") >= 2: d += 2
	if tal("t_stonehide"): d += 2
	d += status_power(player, "defup")
	return d
## How many pieces of a set the hero wears right now.
func set_count(sid:String) -> int:
	var n := 0
	for sk in ["helm","gloves","pants","boots","amulet"]:
		var id := str(player[sk])
		if id != "" and str(DB.ITEMS[id].get("set","")) == sid: n += 1
	return n
func weapon_crit()->int:
	var c := 0
	if player["weapon"]!="": c = int(DB.ITEMS[player["weapon"]].get("crit",0))
	if player["ring"]!="": c += int(DB.ITEMS[player["ring"]].get("crit",0))
	c += _gear_mod("crit")
	if set_count("ember") >= 3: c += 15
	c += int((player["perks"] as Dictionary).get("keen", 0)) * 8
	if tal("t_brutal"): c += 15
	if tal("u_ghost"): c += 10
	return c
func weapon_mp()->int:
	var m := 0
	if player["weapon"]!="": m = int(DB.ITEMS[player["weapon"]].get("mp",0))
	return m + _gear_mod("mp")

# ---------------- status effects ----------------
func add_status(en:Dictionary, id:String, turns:int, power:int=0):
	if not DB.STATUS.has(id): return
	var st:Dictionary = en["st"]
	if st.has(id):
		var s:Dictionary = st[id]
		s["t"] = maxi(int(s["t"]), turns)
		s["p"] = maxi(int(s["p"]), power)
	else:
		st[id] = {"t":turns, "p":power}

func has_status(en:Dictionary, id:String)->bool:
	return (en["st"] as Dictionary).has(id)
func status_turns(en:Dictionary, id:String)->int:
	var st:Dictionary = en["st"]
	return int(st[id]["t"]) if st.has(id) else 0
func status_power(en:Dictionary, id:String)->int:
	var st:Dictionary = en.get("st", {})
	return int(st[id]["p"]) if st.has(id) else 0

## Extra power the Void Ring adds to every status the hero inflicts.
func _status_bonus() -> int:
	if str(player["ring"]) == "": return 0
	return int(DB.ITEMS[player["ring"]].get("status", 0))

## A foe's effective defense: its base plus any Shielded buff.
func _eff_def(e) -> int:
	return maxi(0, int(e.get("def", 0)) + status_power(e, "defup"))

## Damage shaved off a foe's blow by the Ring of Warding.
func _guard() -> int:
	return 1 if str(player["ring"]) == "ring_ward" or set_count("jailer") >= 3 else 0

## Applies per-turn damage/healing and ticks durations. Returns true if it died.
func tick_statuses(en:Dictionary)->bool:
	var st:Dictionary = en["st"]
	var died := false
	var expired:Array[String] = []
	for id in st.keys():
		var s:Dictionary = st[id]
		var def:Dictionary = DB.STATUS[id]
		if def.has("dot"):
			if _damage_enemy(en, int(s["p"])): died = true
			fx.emit(en["pos"], "-%d" % int(s["p"]), def["color"])
			if died:
				# the player is the only one carrying max MP: name the affliction
				if en.has("maxmp"): death_by = str(def["name"]).to_lower()
		if def.has("hot"):
			var cap := int(en.get("maxhp", en["hp"]))
			en["hp"] = mini(cap, int(en["hp"]) + int(s["p"]))
		s["t"] = int(s["t"]) - 1
		if int(s["t"]) <= 0: expired.append(id)
	for id in expired: st.erase(id)
	return died

# ---------------- visibility ----------------
## Vision radius: base FOV plus any lit torch and ring of sight.
func fov_now() -> int:
	var r := int(player["fov"])
	if player["ring"]!="": r += int(DB.ITEMS[player["ring"]].get("fov",0))
	r += _gear_mod("fov")
	r += status_power(player, "torch")
	if floor_mod == "dark_fall": r -= 2
	return maxi(2, r)

func _refresh_visible():
	visible = FOV.compute(type_arr, w, h, player["pos"].x, player["pos"].y, fov_now())
	for i in range(w*h):
		if visible[i]: explored[i]=true
	for e in enemies:
		if e["alive"] != false and visible[_idx(e["pos"].x, e["pos"].y)]:
			seen_foes[str(e["id"])] = true

func sees(p:Vector2i)->bool:
	return inb(p.x,p.y) and visible[_idx(p.x,p.y)]
func explored_at(p:Vector2i)->bool:
	return inb(p.x,p.y) and explored[_idx(p.x,p.y)]

# ---------------- queries ----------------
func enemy_at(p:Vector2i) -> Variant:
	for e in enemies:
		if e["alive"]!=false and e["pos"]==p: return e
	return null
func item_at(p:Vector2i) -> Variant:
	for it in items:
		if it["pos"]==p: return it
	return null

# ---------------- player actions ----------------
func player_move(dx:int, dy:int):
	if not alive or won or perk_queue > 0 or talent_queue > 0: return
	var target:Vector2i = Vector2i(player["pos"]) + Vector2i(dx,dy)
	targeting = false
	var e = enemy_at(target)
	if e != null:
		_melee_attack(e)
		_end_turn()
		return
	if walkable(target):
		player["pos"] = target
		_pickup_at(target)
		if is_stairs(target):
			_descend()
			return
		_trap_at(target)
		if not alive: return
		_lava_at(target)
		if not alive: return
		_shrine_at(target)
		if not alive: return
		# ice slides you one step onward in the same direction — unless boots grip
		if tile_at(target) == DB.T.ICE and str(player["boots"]) == "":
			var sl:Vector2i = target + Vector2i(dx,dy)
			if walkable(sl) and enemy_at(sl) == null:
				player["pos"] = sl
				fx.emit(sl, "slide!", Color(0.65,0.85,1.0))
				Audio.play("bump", -10.0)
				_trap_at(sl)
				if not alive: return
				_lava_at(sl)
		_end_turn()
	elif tile_at(target) == DB.T.DOOR:
		_open_door(target)
	else:
		say("You bump into the wall.")
		Audio.play("bump", -8.0)

## A* path from the player to a target tile (8-way, no corner cutting).
## Returns the list of tiles to step onto (excluding the start), empty if unreachable.
## Enemy-occupied tiles block the way, except the target itself (so tapping a foe
## paths up to it and the last bump attacks).
func find_path(to:Vector2i) -> Array:
	var start:Vector2i = player["pos"]
	if to == start or not inb(to.x, to.y): return []
	var goal_enemy = enemy_at(to)
	if goal_enemy == null and not walkable(to) and tile_at(to) != DB.T.DOOR: return []
	var open:Array = [start]
	var came := {}
	var g := {start: 0}
	var f := {start: _h(start, to)}
	var guard := 0
	while not open.is_empty() and guard < 20000:
		guard += 1
		var bi := 0
		for i in range(open.size()):
			if int(f[open[i]]) < int(f[open[bi]]): bi = i
		var cur:Vector2i = open[bi]
		open.remove_at(bi)
		if cur == to:
			var path:Array = []
			var n:Vector2i = cur
			while n != start:
				path.push_front(n)
				n = came[n]
			return path
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
				Vector2i(1,1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1)]:
			var nxt:Vector2i = cur + d
			if not inb(nxt.x, nxt.y): continue
			var blocked = enemy_at(nxt) != null and nxt != to
			var passable := walkable(nxt) or nxt == to
			if not passable or blocked: continue
			if d.x != 0 and d.y != 0:
				if not walkable(Vector2i(cur.x + d.x, cur.y)) or not walkable(Vector2i(cur.x, cur.y + d.y)):
					continue
			var tentative := int(g[cur]) + (1 if d.x == 0 or d.y == 0 else 1)
			if not g.has(nxt) or tentative < int(g[nxt]):
				g[nxt] = tentative
				came[nxt] = cur
				f[nxt] = tentative + _h(nxt, to)
				if not open.has(nxt): open.push_back(nxt)
	return []

func _h(a:Vector2i, b:Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

## Unlocking a vault door costs the key and the turn; without one, nothing happens.
func _open_door(p:Vector2i):
	if not player["inv"].has("key"):
		say("A vault door, locked tight. You need a key.")
		Audio.play("bump", -6.0)
		return
	player["inv"].erase("key")
	type_arr[_idx(p.x,p.y)] = DB.T.FLOOR
	doors_opened.append([p.x, p.y])
	vaults_opened += 1
	say("The key turns — the vault swings open!")
	Audio.play("equip")
	_end_turn()

func player_wait():
	if not alive or won or perk_queue > 0 or talent_queue > 0: return
	targeting=false
	say("You wait.")
	_end_turn()

func _pickup_at(p:Vector2i):
	var it = item_at(p)
	if it == null: return
	var id:String = it["id"]
	if id=="chest":
		_open_chest(it)
		return
	if id=="gold":
		var amt := int(it["amount"])
		if player["ring"]!="":
			var gm := int(DB.ITEMS[player["ring"]].get("gold",0))
			amt = int(amt * (100.0 + float(gm)) / 100.0)
		if has_relic("coin_of_greed"):
			amt = int(amt * 1.25)
		if tal("t_avarice"): amt = int(amt * 1.3)
		amt = int(amt * _gold_mult())
		amt = maxi(1, amt)
		player["gold"] += amt
		say("You pick up %d gold." % amt)
		Audio.play("gold")
		items.erase(it)
		# on a Midas floor the gold calls to something: a golden guardian may rise
		if floor_mod == "midas_touched" and randf() < 0.15:
			var gpos:Vector2i = player["pos"]
			for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
					Vector2i(1,1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(-1,-1)]:
				var t:Vector2i = player["pos"] + d
				if walkable(t) and enemy_at(t) == null: gpos = t; break
			var golem := _make_enemy("golem", gpos)
			golem["tint"] = Color(1.0,0.85,0.3)
			golem["name"] = "Golden " + str(golem["name"])
			enemies.append(golem)
			_refresh_visible()
			Audio.play("curse")
			say("The heaped gold glows — a Golden Stone Golem claws out of it!")
		return
	if id=="key":
		_give("key")
		say("You pick up a Vault Key — a sealed hoard lies somewhere on this floor.")
		Audio.play("pickup")
		items.erase(it)
		return
	# an empty slot takes the gear on the spot — cursed pieces stay in the pack
	var kind := str(DB.ITEMS[id].get("kind",""))
	if (kind in ["weapon","armor","ring","helm","gloves","pants","boots","amulet"]) \
			and str(player[kind]) == "" and not bool(DB.ITEMS[id].get("cursed", false)):
		player[kind] = id
		say("You pick up %s — and slip it on." % DB.ITEMS[id]["name"])
		Audio.play("equip")
		items.erase(it)
		return
	_give(id)
	say("You pick up %s." % DB.ITEMS[id]["name"])
	Audio.play("pickup")
	items.erase(it)

func _open_chest(it):
	if bool(it.get("locked", false)):
		if not (player["inv"] as Array).has("key"):
			say("The chest is locked fast — a key would open it.")
			Audio.play("bump", -6.0)
			return
		(player["inv"] as Array).erase("key")
		it["locked"] = false
		say("The key turns with a crack — the lock springs open!")
	items.erase(it)
	# one chest in six is a mimic: it lunges out instead of paying out
	if depth >= 2 and randf() < 0.17:
		var mpos:Vector2i = it["pos"]
		if mpos == player["pos"]:
			for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
					Vector2i(1,1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1)]:
				var t:Vector2i = it["pos"] + d
				if walkable(t) and enemy_at(t) == null: mpos = t; break
		var mim := _make_enemy("mimic", mpos)
		enemies.append(mim)
		Audio.play("curse")
		say("The chest snaps open — teeth! A Mimic lunges out!")
		fx.emit(it["pos"], "mimic!", Color(0.9,0.7,0.4))
		_refresh_visible()
		return
	Audio.play("open")
	var r := (seed_base + turn*31 + int(it["pos"].x)) % 10
	var max_tier := clampi(1 + int(depth/3),1,5)
	if r < 4:
		var t := DB.item_by_tier(max_tier)
		var wid:String = t["weapon"] if t["weapon"]!="" else t["armor"]
		if wid!="": _give(wid); say("The chest holds %s!" % DB.ITEMS[wid]["name"])
		else: _give("pot_red"); say("The chest holds a Healing Potion!")
	elif r < 7:
		var g := maxi(1, int((10 + (seed_base+turn) % 40) * float(DB.DIFFS[diff]["gold_mult"]) * _gold_mult()))
		player["gold"] += g; say("The chest holds %d gold!" % g)
	else:
		_give("pot_%s" % ["red","blue","green","clear"].pick_random()); say("The chest holds a potion!")

func _trap_at(p:Vector2i):
	for tr in traps:
		if not tr["armed"]: continue
		if tr["pos"] != p: continue
		tr["armed"] = false
		tr["hidden"] = false
		var dmg := maxi(1, int(DB.TRAP["dmg"] + (depth-1)*float(DB.TRAP["dmg_per_depth"]))
			- def_total()/2 + randi_range(-1,2))
		player["hp"] = int(player["hp"]) - dmg
		fx.emit(p, "-%d" % dmg, Color(0.95,0.55,0.2))
		Audio.play("trap")
		death_by = "a hidden trap"
		say("A hidden trap springs from the floor! %d damage." % dmg)
		_check_player_death()
		return

func _lava_at(p:Vector2i):
	if tile_at(p) != DB.T.LAVA: return
	if str(player["ring"]) == "ring_ember" or set_count("ember") >= 3:
		say("The Ring of the Ember Ward drinks the heat — your soles stay cool.")
		Audio.play("bless", -4.0)
		fx.emit(p, "ward", Color(1.0,0.55,0.15))
		return
	var dmg := 2 + int(depth/2)
	player["hp"] = int(player["hp"]) - dmg
	fx.emit(p, "-%d" % dmg, Color(1.0,0.5,0.12))
	Audio.play("playerhit")
	death_by = "the lava flows"
	say("The tile glows white-hot — %d damage from the lava!" % dmg)
	_check_player_death()

func _shrine_at(p:Vector2i):
	for sh in shrines:
		if sh["used"]: continue
		if sh["pos"] != p: continue
		sh["used"] = true
		_trigger_shrine()
		return

func _trigger_shrine():
	var s:Dictionary = DB.SHRINES.pick_random()
	var kind:String = s["kind"]
	var txt:String = s["text"]
	say("An inscription: \"%s\"" % str(s.get("epi", "")))
	if kind.begins_with("curse"):
		Audio.play("curse")
	else:
		Audio.play("bless")
	match kind:
		"bless_heal":
			var healed := mini(int(player["maxhp"]), int(player["hp"]+int(player["maxhp"]*0.5))) - int(player["hp"])
			player["hp"] = int(player["hp"]) + healed
			fx.emit(player["pos"], "+%d" % healed, Color(0.4,1.0,0.5))
			say("The shrine %s. +%d HP." % [txt, healed])
		"bless_atk":
			add_status(player, "atkup", 60, 4)
			say("The shrine %s. You are empowered!" % txt)
		"bless_def":
			add_status(player, "defup", 60, 4)
			say("The shrine %s. You are shielded!" % txt)
		"bless_regen":
			add_status(player, "regen", 40, 2)
			say("The shrine %s. Your wounds will close." % txt)
		"bless_mp":
			player["mp"] = int(player["maxmp"])
			say("The shrine %s. Mana restored!" % txt)
		"bless_cleanse":
			if str(player.get("cursed","")) != "":
				player["cursed"] = ""
				say("The shrine %s. The curse is gone!" % txt)
			else:
				say("The shrine %s. Your gear was never bound." % txt)
		"curse_gambit":
			var cost := maxi(1, int(player["hp"]*0.3))
			player["hp"] = int(player["hp"]) - cost
			add_status(player, "atkup", 80, 6)
			fx.emit(player["pos"], "-%d" % cost, Color(0.8,0.3,0.9))
			death_by = "a cursed shrine"
			say("The shrine %s! -%d HP, but power courses through you." % [txt, cost])
			_check_player_death()
		"shrine_gamble":
			_gamble_well()
		"curse_swarm":
			say("The shrine %s" % txt)
			var avoid:Array = [player["pos"]]
			var pool := DB.enemy_pool(depth)
			for i in range(3 + int(depth/4)):
				enemies.append(_make_enemy(pool.pick_random(), _free_cell(4, avoid)))

## A hireling's idle line, throttled to one every 15 turns.
func _hire_quip(force:bool = false):
	if hireling.is_empty(): return
	var quips:Array = DB.HIRELINGS.get(str(hireling["id"]), {}).get("quips", [])
	if quips.is_empty(): return
	if not force and turn - hire_quip_turn < 15: return
	hire_quip_turn = turn
	say("%s %s" % [hireling["name"], str(quips[randi() % quips.size()])])

## Foes the minimap shows even through fog: living bosses (the arena is known
## once the floor is) — a quest compass, not sight.
func pinned_foes() -> Array:
	var out := []
	for e in enemies:
		if e["alive"] == false: continue
		if bool(e.get("boss", false)): out.append(e["pos"])
	return out

## The wishing well: pay 25 gold, a coin-flip wins 60 back.
func _gamble_well():
	var stake := 25
	if int(player["gold"]) < stake:
		Audio.play("bump", -6.0)
		say("The well asks 25 gold — your purse is too light. It keeps its secret.")
		return
	player["gold"] = int(player["gold"]) - stake
	if randf() < 0.5:
		player["gold"] = int(player["gold"]) + 60
		Audio.play("gold")
		fx.emit(player["pos"], "+60", Color(0.95,0.85,0.3))
		say("The well gives back 60 gold — fortune smiles!")
	else:
		Audio.play("bump", -4.0)
		fx.emit(player["pos"], "-25", Color(0.6,0.6,0.7))
		say("The well swallows your 25 gold without a ripple.")

func _fire_projectile(e):
	var p:Vector2i = player["pos"]
	var ep:Vector2i = e["pos"]
	var dir := Vector2i(signi(p.x-ep.x), signi(p.y-ep.y))
	if dir == Vector2i.ZERO: dir = Vector2i(1,0)
	var burn := bool(e.get("burn", false))
	projectiles.append({
		"pos": ep, "dir": dir, "dmg": int(e.get("ranged_dmg", 4)),
		"color": Color(1.0,0.5,0.2) if burn else Color(0.95,0.85,0.4),
		"burn": burn, "src": str(e["name"]),
	})
	Audio.play("shoot", -4.0, randf_range(0.95,1.1))
	say("%s looses a projectile!" % e["name"])

func _tick_projectiles():
	var keep := []
	for pr in projectiles:
		var np:Vector2i = Vector2i(pr["pos"]) + Vector2i(pr["dir"])
		if not inb(np.x, np.y) or not walkable(np):
			continue
		pr["pos"] = np
		if np == player["pos"]:
			if tal("t_evasive") and randf() < 0.2:
				fx.emit(np, "miss", Color(0.7,0.8,0.9))
				say("The bolt goes whistling past your ear!")
				continue
			if has_status(player, "evade"):
				(player["st"] as Dictionary).erase("evade")
				fx.emit(np, "miss", Color(0.6,0.62,0.85))
				say("The bolt passes through shadow where you stood!")
				continue
			var dmg := maxi(1, int(pr["dmg"]) - def_total()/2 - _guard() + randi_range(-1,1))
			if tal("t_double_edge"): dmg = maxi(1, int(dmg*1.35))
			player["hp"] = int(player["hp"]) - dmg
			fx.emit(np, "-%d" % dmg, pr["color"])
			Audio.play("playerhit", -4.0)
			death_by = str(pr.get("src", "a stray bolt"))
			say("A projectile hits you for %d!" % dmg)
			if bool(pr["burn"]):
				add_status(player, "burn", 3, 2)
				say("You are burning!")
			continue
		keep.append(pr)
	projectiles = keep

func _check_player_death():
	if alive and int(player["hp"]) <= 0:
		if tal("t_undying") and not undying_used:
			undying_used = true
			player["hp"] = 1
			Audio.play("bless")
			fx.emit(player["pos"], "UNDYING", Color(0.9,0.3,0.3))
			say("The Undying Heart sears your chest — death spits you back at 1 HP!")
			return
		alive = false
		player["hp"] = 0
		Audio.play("death")
		if death_by != "":
			say("You have died — slain by %s. The darkness takes you..." % death_by)
		else:
			say("You have died. The darkness takes you...")

func _melee_attack(e):
	var dmg := atk_total() - _eff_def(e)
	dmg = maxi(1, dmg + randi_range(-1,2))
	if tal("t_slayer") and (bool(e.get("elite", false)) or bool(e.get("boss", false))): dmg = int(dmg*1.35)
	if tal("u_warlord"): dmg = int(dmg*1.25)
	if tal("u_hawkeye") and (has_status(e, "freeze") or has_status(e, "stun")): dmg = int(dmg*1.3)
	if tal("t_double_edge"): dmg = int(dmg*1.35)
	var crit := false
	if randf()*100.0 < weapon_crit():
		dmg = int(dmg*1.8); crit=true
	if player["power_strike"]:
		dmg = int(dmg*2.5); player["power_strike"]=false; crit=true
	dmg = _res_dmg(e, dmg, true)
	_damage_enemy(e, dmg)
	lunge.emit(player["pos"], e["pos"])
	fx.emit(e["pos"], "-%d" % dmg, Color(1.0,0.9,0.3) if crit else Color.WHITE)
	Audio.play("swing", -6.0, randf_range(0.92, 1.1))
	Audio.play("hit", 0.0, randf_range(0.9,1.15))
	say("You %s%s for %d.%s" % ["critically strike" if crit else "hit", " "+e["name"] if crit else " "+e["name"], dmg, "" ])
	# Ember Idol: every strike leaves the foe alight
	if has_relic("ember_idol") and e["alive"] != false:
		add_status(e, "burn", 2, 2 + _status_bonus())
	# Vampirism talent: a fifth of every melee blow comes back as HP
	if tal("t_vampiric") and alive and int(dmg) > 0:
		var vt := maxi(1, int(dmg*0.2))
		player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + vt))
		fx.emit(player["pos"], "+%d" % vt, Color(0.85,0.3,0.4))
	# Vampiric Fang: 1 HP back for every 3 damage dealt
	if has_relic("vampiric_fang") and alive and int(dmg) >= 3:
		var vh := int(dmg / 3)
		player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + vh))
		fx.emit(player["pos"], "+%d" % vh, Color(0.85,0.2,0.3))
	if e["hp"]<=0:
		_kill_enemy(e)
	else:
		_check_enrage(e)

## A wounded boss (below 30% HP) flies into a rage: +40% attack, once per fight.
func _check_enrage(e):
	if not bool(e.get("boss", false)): return
	if bool(e.get("enraged", false)): return
	if int(e["hp"]) <= 0: return
	if float(e["hp"]) / float(e["maxhp"]) >= 0.3: return
	e["enraged"] = true
	e["atk"] = int(int(e["atk"]) * 1.4)
	Audio.play("curse")
	fx.emit(e["pos"], "ENRAGED!", Color(1.0,0.3,0.2))
	say("%s is ENRAGED! Its blows burn with fury!" % e["name"])

func _kill_enemy(e, by_hire:bool = false, h:Dictionary = {}):
	# A direct death call cannot bypass a remaining boss form either.
	if _check_boss_phase(e): return
	e["alive"]=false
	fx.emit(e["pos"], "slain", Color(0.85,0.85,0.95))
	kills += 1
	var eid := str(e["id"])
	kill_counts[eid] = int(kill_counts.get(eid, 0)) + 1
	for b in bounties_taken:
		if str(b["id"]) != eid or int(b["done"]) >= int(b["need"]): continue
		b["done"] = int(b["done"]) + 1
		if int(b["done"]) >= int(b["need"]):
			player["gold"] = int(player["gold"]) + int(b["reward"])
			bounties_done += 1
			say("Bounty complete! %d gold for the %s hunt." % [int(b["reward"]), DB.ENEMIES[eid]["name"]])
			if bounties_done >= 1:
				say("Word of your hunts spreads — future bounties pay +25%% (chain %d)." % bounties_done)
			Audio.play("levelup")
	if bool(e.get("boss", false)):
		boss_kills += 1
		_hire_quip(true)
	elif bool(e.get("elite", false)): elite_kills += 1
	if bool(e.get("king", false)):
		var kg := 30 + depth*3
		player["gold"] = int(player["gold"]) + kg
		_place_item(e["pos"], "shard_echo")
		say("The Slime King bursts — %d gold and an echo shard spill from its crown!" % kg)
		Audio.play("gold")
	Audio.play("enemydie")
	var speaker:Dictionary = h
	if speaker.is_empty() and by_hire: speaker = hireling
	if by_hire and not speaker.is_empty():
		say("%s finishes off the %s!" % [speaker["name"], e["name"]])
	else:
		say("You defeat the %s!" % e["name"])
	var leech := int((player["perks"] as Dictionary).get("leech", 0))
	if leech > 0 and alive:
		player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + 2*leech))
		fx.emit(player["pos"], "+%d" % (2*leech), Color(0.5,1.0,0.6))
	# Dread Ground: a dying foe may curse the hero's gear (weapon or armor only,
	# and only when nothing is bound yet)
	if floor_mod == "dread_ground" and alive and str(player.get("cursed","")) == "":
		var cslots := []
		if str(player["weapon"]) != "": cslots.append("weapon")
		if str(player["armor"]) != "": cslots.append("armor")
		if not cslots.is_empty() and randf() < 0.2:
			player["cursed"] = str(cslots.pick_random())
			Audio.play("curse")
			fx.emit(player["pos"], "cursed!", Color(0.8,0.3,0.9))
			say("The %s's death curse binds your %s!" % [e["name"], player["cursed"]])
	_gain_xp(int(e["xp"]))
	# loot drop
	var r := (seed_base + turn*17 + int(e["pos"].x)) % 10
	if eid == "mimic":
		_place_item(e["pos"], "gold", 15 + depth*2 + (turn%10))
		if randf() < 0.5: _place_item(e["pos"], "pot_red")
		say("The mimic coughs up its hoard!")
	elif eid == "goblin":
		_place_item(e["pos"], "gold", 20 + depth*2 + (turn%10))
		if randf() < 0.4:
			_place_item(e["pos"], str(["pot_red","scroll","scroll_map","scroll_blink"].pick_random()))
		say("The goblin's stolen purse scatters open!")
	elif eid == "herald":
		_place_item(e["pos"], "scroll_map")
		_place_item(e["pos"], "gold", 12 + depth)
		say("The herald's satchel spills — a map scroll and a handful of void coins!")
	elif r < 3: _place_item(e["pos"], "pot_red")
	elif r < 4: _place_item(e["pos"], "gold", 3+(turn%10))
	if e.get("elite", false):
		_place_item(e["pos"], "gold", 10 + depth*2 + (turn%15))
		if randf() < 0.5:
			_place_item(e["pos"], "pot_%s" % ["red","blue","green","clear"].pick_random())
		if randf() < 0.25:
			_place_item(e["pos"], str(["scroll","scroll_map","scroll_blink","shard_echo"].pick_random()))
		if randf() < 0.10: _drop_rare(e["pos"], str(e["name"]), false)
		# elites carry the keys to the floor's vault
		if not dungeon.get("vault", {}).is_empty() and randf() < 0.75:
			_place_item(e["pos"], "key")
			say("The %s drops a vault key!" % e["name"])
	if e.get("boss", false) and randf() < 0.5: _drop_rare(e["pos"], str(e["name"]), true)
	if e.get("boss", false) and not bool(e.get("final", false)):
		# every lesser boss spills a purse, a draught and a scroll
		_place_item(e["pos"], "gold", 25 + depth*3)
		_place_item(e["pos"], "pot_red")
		_place_item(e["pos"], str(["scroll","scroll_map","scroll_blink"].pick_random()))
		say("The %s's hoard spills across the floor!" % e["name"])
	if e.get("boss",false) and e.get("final",false):
		won = true
		say("The %s falls! The Hollow King's realm crumbles. YOU WIN!" % e["name"])
		var frid := _drop_relic(e["pos"])
		if frid == "":
			_place_item(e["pos"], "gold", 40 + depth*5)
	# Stone Heart: each kill hardens the hero a little (up to +20)
	if has_relic("stone_heart") and alive and relic_stone < 20:
		relic_stone += 2
		player["maxhp"] = int(player["maxhp"]) + 2
		player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + 2))
		fx.emit(player["pos"], "+2 HP", Color(0.7,0.7,0.8))
	# every other boss leaves a relic behind
	if e.get("boss", false) and not e.get("final", false):
		var rid := _drop_relic(e["pos"])
		if rid == "":
			_place_item(e["pos"], "gold", 40 + depth*5)
			say("The %s leaves a pile of gold." % e["name"])

func _gain_xp(n:int):
	var scholar := int((player["perks"] as Dictionary).get("scholar", 0))
	if scholar > 0: n = int(n * (1.0 + 0.2*scholar))
	if str(player["ring"]) == "ring_lore" or set_count("hollow") >= 3: n = int(n * 1.25)
	n = int(n * float(DB.DIFFS[diff]["xp_mult"]))
	player["xp"] = int(player["xp"]) + n
	say("You gain %d XP." % n)
	while int(player["xp"]) >= int(player["xp_next"]) and int(player["level"]) < 20:
		player["xp"] = int(player["xp"]) - int(player["xp_next"])
		player["level"] = int(player["level"]) + 1
		player["xp_next"] = int(int(player["xp_next"])*1.45)+5
		player["maxhp"] = int(player["maxhp"]) + 6
		player["maxmp"] = int(player["maxmp"]) + 2
		if int(player["level"])%2==0: player["base_atk"] = int(player["base_atk"]) + 1
		if int(player["level"])%3==0: player["base_def"] = int(player["base_def"]) + 1
		player["hp"] = mini(int(int(player["maxhp"])*0.9), int(int(player["hp"])+player["maxhp"]*0.5))
		player["mp"] = mini(int(player["maxmp"]), int(int(player["mp"])+player["maxmp"]*0.5))
		perk_queue += 1
		var lv := int(player["level"])
		if DB.TALENT_TIERS.has(lv): talent_queue += 1
		if lv == 20: _grant_ultimate()
		Audio.play("levelup")
		say("LEVEL UP! You are now level %d — choose a perk." % int(player["level"]))
	if int(player["level"]) >= 20:
		player["xp"] = mini(int(player["xp"]), int(player["xp_next"]))
	if talent_queue > 0 and talent_offers.is_empty():
		_offer_talents()
	if perk_queue > 0 and perk_offers.is_empty():
		_offer_perks()

## Offers the three talents of the tier just reached.
func _offer_talents():
	var lv := int(player["level"])
	for t in DB.TALENT_TIERS:
		if int(t) >= lv:
			lv = int(t)
			break
	talent_offers.clear()
	for tid in DB.TALENT_TIERS.get(lv, []):
		talent_offers.append(str(tid))

## Applies the chosen talent and consumes one queued tier.
func apply_talent(tid:String):
	if not DB.TALENTS.has(tid): return
	if talent_queue <= 0: return
	(player["talents"] as Dictionary)[tid] = 1
	talent_queue = maxi(0, int(talent_queue) - 1)
	talent_offers.clear()
	var def:Dictionary = DB.TALENTS[tid]
	say("Talent learned: %s — %s" % [def["name"], def["desc"]])
	if tid == "t_stonehide":
		player["maxhp"] = int(player["maxhp"]) + 20
		player["hp"] = mini(int(player["maxhp"]), int(player["hp"]) + 20)
	Audio.play("levelup")

## Level 20: the class's ultimate awakens, granted rather than chosen.
func _grant_ultimate():
	var cid := str(DB.ULTIMATES.get(str(player["class"]), ""))
	if cid == "" or tal(cid): return
	(player["talents"] as Dictionary)[cid] = 1
	var def:Dictionary = DB.TALENTS[cid]
	if cid == "u_archon":
		player["maxmp"] = int(player["maxmp"]) + 20
		player["mp"] = mini(int(player["maxmp"]), int(player["mp"]) + 20)
	if cid == "u_hawkeye":
		player["fov"] = int(player["fov"]) + 1
	say("LEVEL 20 — your ultimate awakens: %s! %s" % [def["name"], def["desc"]])
	Audio.play("levelup")

func _offer_perks():
	var pool := DB.PERKS.keys()
	pool.shuffle()
	perk_offers.clear()
	for i in range(mini(3, pool.size())):
		perk_offers.append(str(pool[i]))

## Applies the chosen perk and consumes one queued level-up.
func apply_perk(pid:String):
	if not DB.PERKS.has(pid): return
	if perk_queue <= 0: return
	var pk:Dictionary = player["perks"]
	pk[pid] = int(pk.get(pid, 0)) + 1
	match pid:
		"vigor":
			player["maxhp"] = int(player["maxhp"]) + 8
			player["hp"] = mini(int(player["maxhp"]), int(int(player["hp"]) + 8))
		"might":
			player["base_atk"] = int(player["base_atk"]) + 2
		"guard":
			player["base_def"] = int(player["base_def"]) + 1
		"focus":
			player["maxmp"] = int(player["maxmp"]) + 6
			player["mp"] = mini(int(player["maxmp"]), int(int(player["mp"]) + 6))
		"swift":
			player["fov"] = int(player["fov"]) + 1
			_refresh_visible()
		# keen / leech / thorns / scholar are read where they apply
		_:
			pass
	perk_offers.clear()
	perk_queue = maxi(0, int(perk_queue) - 1)
	say("Perk chosen: %s — %s" % [DB.PERKS[pid]["name"], DB.PERKS[pid]["desc"]])
	if perk_queue > 0:
		_offer_perks()

# ---------------- items / equipment ----------------
func use_item(id:String):
	if perk_queue > 0: return
	if not player["inv"].has(id): return
	var def:Dictionary = DB.ITEMS[id]
	match def["kind"]:
		"potion":
			if def.has("heal"):
				var healed := mini(int(player["maxhp"]), int(player["hp"]+int(player["maxhp"]*def["heal"]))) - int(player["hp"])
				player["hp"] += healed
				fx.emit(player["pos"], "+%d" % healed, Color(0.4,1.0,0.4))
				say("You drink the %s. +%d HP." % [def["name"], healed])
			if def.has("mana"):
				player["mp"] = mini(int(player["maxmp"]), int(player["mp"]+int(player["maxmp"]*def["mana"])))
				say("You drink the %s." % def["name"])
			if def.has("buff"):
				add_status(player, def["buff"], int(def["turns"]), int(def["amount"]))
				say("You feel the %s take hold..." % def["name"])
			Audio.play("potion")
			player["inv"].erase(id)
			_end_turn()
			return
		"weapon","armor","ring","helm","gloves","pants","boots","amulet":
			_equip(id)
			return
		"tool":
			if id=="torch":
				add_status(player, "torch", int(def["turns"]), int(def["light"]))
				player["inv"].erase(id)
				torches_lit += 1
				say("You strike the torch alight — the dark steps back.")
				Audio.play("bless")
				_refresh_visible()
				_end_turn()
				return
			if id=="wand":
				var e = _nearest_visible_enemy(int(def["range"]))
				if e==null:
					say("The wand fizzles — no foe in sight.")
					return
				var d := maxi(1, int(def["dmg"]) - _eff_def(e)/2)
				d = _res_dmg(e, d, true)
				_damage_enemy(e, d)
				add_status(e, "burn", 2, 2 + _status_bonus())
				fx.emit(e["pos"], "-%d" % d, Color(0.75,0.5,1.0))
				Audio.play("spell")
				say("The wand spits a bolt at %s for %d — it smoulders!" % [e["name"], d])
				if int(e["hp"])<=0: _kill_enemy(e)
				player["inv"].erase(id)
				_end_turn()
				return
			if id=="scroll":
				var cslot:String = str(player.get("cursed",""))
				if cslot=="":
					say("The scroll's light fades — nothing binds you."); return
				player["cursed"] = ""
				player["inv"].erase(id)
				say("The curse lifts from your %s. It is only gear now." % cslot)
				Audio.play("bless")
				_end_turn()
				return
			if id=="shard_echo":
				var anycd := false
				for k in player["cd"].keys():
					if int(player["cd"][k]) > 0: anycd = true
				if not anycd:
					say("The shard is silent — every ability already answers."); return
				for k in player["cd"].keys():
					player["cd"][k] = 0
				player["inv"].erase(id)
				fx.emit(player["pos"], "echo!", Color(0.5,0.95,0.9))
				Audio.play("spell")
				say("The shard shatters — every ability's wait collapses to nothing!")
				_end_turn()
				return
			if id=="scroll_map":
				for i in range(w*h):
					if type_arr[i] != DB.T.WALL: explored[i] = true
				player["inv"].erase(id)
				say("Ink crawls across the parchment — the whole floor lies before you.")
				Audio.play("bless")
				_refresh_visible()
				_end_turn()
				return
			if id=="scroll_blink":
				var cells := _floor_cells()
				cells.shuffle()
				var dest:Vector2i = player["pos"]
				for c in cells:
					if c == player["pos"]: continue
					var far := true
					for e in enemies:
						if bool(e["alive"]) and float(c.distance_to(e["pos"])) < 8.0:
							far = false; break
					if far: dest = c; break
				if dest == player["pos"]:
					say("The scroll fizzles — the depths are too crowded to blink."); return
				var from:Vector2i = player["pos"]
				player["pos"] = dest
				player["inv"].erase(id)
				fx.emit(from, "blink", Color(0.5,0.7,1.0))
				say("The world folds — you stand elsewhere in the dark.")
				Audio.play("spell")
				_refresh_visible()
				_end_turn()
				return
			say("You can't use that.")
			return
		_:
			say("You can't use that.")
			return
	player["inv"].erase(id)

func _equip(id:String):
	var kind := str(DB.ITEMS[id]["kind"])
	var slot := kind
	if slot != "ring" and str(player.get("cursed","")) == slot:
		say("The %s binds you — it cannot be replaced." % DB.ITEMS[player[slot]]["name"])
		Audio.play("bump", -4.0)
		return
	var old:String = player[slot]
	player[slot] = id
	player["inv"].erase(id)
	if old!="": player["inv"].append(old)
	Audio.play("equip")
	if DB.ITEMS[id].get("cursed", false):
		player["cursed"] = slot
		Audio.play("curse", -4.0)
		say("You equip %s — but it binds to you, cold and tight!" % DB.ITEMS[id]["name"])
	else:
		say("You equip %s." % DB.ITEMS[id]["name"])

func drop_item(id:String):
	if not player["inv"].has(id): return
	player["inv"].erase(id)
	_place_item(player["pos"], id)
	say("You drop %s." % DB.ITEMS[id]["name"])

# ---------------- abilities ----------------
func ability_key()->String: return DB.CLASSES[player["class"]]["ability"]
func ability2_key()->String: return str(DB.CLASSES[player["class"]].get("ability2",""))
func ability3_key()->String: return str(DB.CLASSES[player["class"]].get("ability3",""))
## Whether the hero has chosen (or been granted) a talent.
func tal(id:String) -> bool:
	return (player["talents"] as Dictionary).has(id)

## Sets an ability's cooldown, shortened by the Tempo perk (never below 1).
func _set_cd(ab:String, base:int):
	var cut := int((player["perks"] as Dictionary).get("tempo", 0))
	if tal("t_swift"): cut += 1
	if ab == "power_strike" and tal("u_warlord"): cut += 2
	player["cd"][ab] = maxi(1, base - cut)

## The class's second ability (key R / shoulder button). Costs a turn like the first.
## The class's third ability (key T). Costs a turn like the others.
func use_ability3():
	if perk_queue > 0 or talent_queue > 0: return
	var ab := ability3_key()
	if ab == "": return
	var cd:int = int(player["cd"].get(ab,0))
	if cd>0:
		say("Ability not ready (%d turns)." % cd); return
	match ab:
		"grit":
			var healed := mini(int(player["maxhp"]), int(player["hp"]+int(player["maxhp"]*0.3))) - int(player["hp"])
			if tal("u_sanctified"): healed = int(healed*1.5)
			player["hp"] = mini(int(player["maxhp"]), int(player["hp"]) + healed)
			_set_cd(ab, 8)
			fx.emit(player["pos"], "+%d" % healed, Color(0.9,0.5,0.3))
			say("You grit your teeth — the ache fades and your grip firms. +%d HP." % healed)
			Audio.play("potion")
			_end_turn()
		"frost":
			if int(player["mp"])<8: say("Not enough mana."); return
			player["mp"] -= 8
			var n := 0
			for e in enemies.duplicate():
				if e["alive"] != true: continue
				if float(e["pos"].distance_to(player["pos"])) > 3.5: continue
				if not sees(e["pos"]): continue
				add_status(e, "freeze", 2, 0)
				fx.emit(e["pos"], "frozen", Color(0.6,0.85,1.0))
				n += 1
			_set_cd(ab, 8)
			say("Frost cracks the air — %d %s stand still in ice." % [n, "foes" if n != 1 else "foe"])
			Audio.play("spell", 0.0, 0.8)
			_end_turn()
		"vanish":
			add_status(player, "evade", 4 if tal("u_ghost") else 3, 1)
			_set_cd(ab, 9)
			say("You step into your own shadow — blows will find no purchase.")
			Audio.play("spell", 0.0, 1.2)
			if not tal("u_ghost"): _end_turn()
		"hymn":
			var cleansed := 0
			for sid in ["poison","burn","weak","stun"]:
				if has_status(player, sid):
					(player["st"] as Dictionary).erase(sid)
					cleansed += 1
			var healed := mini(int(player["maxhp"]), int(player["hp"]+int(player["maxhp"]*0.4))) - int(player["hp"])
			if tal("u_sanctified"): healed = int(healed*1.5)
			player["hp"] = mini(int(player["maxhp"]), int(player["hp"]) + healed)
			_set_cd(ab, 7 if tal("u_sanctified") else 10)
			fx.emit(player["pos"], "+%d" % healed, Color(0.9,0.95,0.6))
			say("A hymn rises in your chest — %d afflictions washed away, +%d HP." % [cleansed, healed])
			Audio.play("bless")
			_end_turn()
		"cripple":
			if int(player["mp"])<5: say("Not enough mana."); return
			var e = _nearest_visible_enemy(8)
			if e==null: say("No foe within shot."); return
			player["mp"] -= 5
			var dmg := maxi(1, atk_total() - _eff_def(e)/2 + randi_range(0,2))
			if tal("u_hawkeye") and (has_status(e, "freeze") or has_status(e, "stun")): dmg = int(dmg*1.3)
			if tal("t_double_edge"): dmg = int(dmg*1.35)
			_damage_enemy(e, dmg)
			lunge.emit(player["pos"], e["pos"])
			add_status(e, "weak", 3, 2)
			_set_cd(ab, 6)
			fx.emit(e["pos"], "-%d" % dmg, Color(0.7,0.9,0.6))
			say("Your shot bites deep — the %s is Weakened!" % e["name"])
			Audio.play("shoot")
			if int(e["hp"])<=0: _kill_enemy(e)
			_end_turn()
		"still":
			add_status(player, "defup", 4 if tal("u_stillwater") else 2, 3)
			add_status(player, "regen", 4 if tal("u_stillwater") else 2, 1)
			_set_cd(ab, 8)
			fx.emit(player["pos"], "still", Color(0.5,0.8,0.9))
			say("Still water settles over you — breathing slow, wounds closing.")
			Audio.play("bless", -3.0)
			if not tal("u_stillwater"): _end_turn()

func use_ability2():
	if perk_queue > 0 or talent_queue > 0: return
	var ab := ability2_key()
	if ab == "": return
	var cd:int = int(player["cd"].get(ab,0))
	if cd>0:
		say("Ability not ready (%d turns)." % cd); return
	# Amplify perk: each stack sharpens the second ability's own numbers
	var amp := int((player["perks"] as Dictionary).get("amplify", 0))
	match ab:
		"bulwark":
			add_status(player, "defup", 3, 3 + amp)
			if tal("u_warlord"): add_status(player, "atkup", 3, 2)
			_set_cd(ab, 5)
			say("You plant your shield — the air hardens around you.")
			Audio.play("equip")
			fx.emit(player["pos"], "ward", Color(0.5,0.7,1.0))
			_end_turn()
		"spark":
			if int(player["mp"])<6: say("Not enough mana."); return
			var any_hit := false
			for e in enemies.duplicate():
				if e["alive"] != true: continue
				if float(e["pos"].distance_to(player["pos"])) > 5.0: continue
				if not sees(e["pos"]): continue
				var d := maxi(1, 8 + int(player["level"]) + 2*amp - _eff_def(e)/2)
				if tal("u_archon"): d = int(d*1.5)
				d = _res_dmg(e, d, true)
				_damage_enemy(e, d)
				fx.emit(e["pos"], "-%d" % d, Color(0.6,0.8,1.0))
				say("Chain Spark leaps through %s for %d!" % [e["name"], d])
				if int(e["hp"])<=0: _kill_enemy(e)
				any_hit = true
			if not any_hit:
				say("No foe close enough for the spark to leap to."); return
			player["mp"] -= 6
			_set_cd(ab, 4)
			Audio.play("fireball")
			_end_turn()
		"smoke":
			var wcount := 0
			for e in enemies.duplicate():
				if e["alive"] != true: continue
				if float(e["pos"].distance_to(player["pos"])) > 2.5: continue
				if not sees(e["pos"]): continue
				add_status(e, "weak", 3, 2 + amp + _status_bonus())
				wcount += 1
			if wcount == 0:
				say("No foe within the smoke's reach."); return
			_set_cd(ab, 4)
			say("You burst a smoke pellet — %d foe(s) stagger, weakened!" % wcount)
			Audio.play("spell", 0.0, 0.8)
			_end_turn()
		"purge":
			var cleansed := 0
			for sid in ["poison","burn","weak","freeze","stun"]:
				if has_status(player, sid):
					(player["st"] as Dictionary).erase(sid)
					cleansed += 1
			if cleansed == 0:
				say("There is nothing to purge."); return
			_set_cd(ab, 5)
			say("Holy light washes over you — %d affliction(s) cleansed." % cleansed)
			Audio.play("bless")
			_end_turn()
		"triple":
			var e2 = _nearest_visible_enemy(7)
			if e2==null: say("No foe in sight."); return
			_melee_attack(e2)
			if e2["alive"] == true: _melee_attack(e2)
			if e2["alive"] == true: _melee_attack(e2)
			say("Three arrows, one breath — loosed in a heartbeat!")
			_set_cd(ab, 4)
			Audio.play("shoot")
			_end_turn()
		"palm":
			var e3 = _nearest_visible_enemy(2)
			if e3==null: say("No foe within arm's reach."); return
			add_status(e3, "stun", 2 + amp, 0)
			_set_cd(ab, 5)
			say("A quiet palm to the chest — %s stands frozen, stunned!" % e3["name"])
			Audio.play("swing", 0.0, 0.7)
			fx.emit(e3["pos"], "stun", Color(0.95,0.95,0.3))
			_end_turn()

func use_ability():
	if perk_queue > 0 or talent_queue > 0: return
	var ab := ability_key()
	var cd:int = int(player["cd"].get(ab,0))
	if cd>0:
		say("Ability not ready (%d turns)." % cd); return
	match ab:
		"power_strike":
			player["power_strike"]=true
			_set_cd(ab, 4)
			say("You raise your weapon for a Power Strike!")
			Audio.play("equip")
			_end_turn()
		"fireball":
			if int(player["mp"])<5: say("Not enough mana."); return
			targeting = true
			say("Choose a direction for the Fireball...")
		"poison":
			var e = _nearest_visible_enemy(7)
			if e==null: say("No foe in sight."); return
			add_status(e, "poison", 5, 2+int(player["level"]/3.0)+_status_bonus())
			_set_cd(ab, 4)
			say("You coat your blade in venom — %s is poisoned!" % e["name"])
			Audio.play("spell")
			_end_turn()
		"mend":
			if int(player["mp"])<6: say("Not enough mana."); return
			player["mp"] -= 6
			var healed := mini(int(player["maxhp"]), int(player["hp"]+int(player["maxhp"]*0.4))) - int(player["hp"])
			if tal("u_sanctified"): healed = int(healed*1.5)
			player["hp"] += healed
			fx.emit(player["pos"], "+%d" % healed, Color(0.4,1.0,0.5))
			say("Light mends your wounds.")
			Audio.play("potion")
			_end_turn()
		"volley":
			var hit_any := false
			for e in enemies.duplicate():
				if e["alive"] != true: continue
				if float(e["pos"].distance_to(player["pos"])) > 2.5: continue
				if not sees(e["pos"]): continue
				_melee_attack(e)
				hit_any = true
			if not hit_any:
				say("No foe within bow's reach."); return
			_set_cd(ab, 3)
			say("You loose a volley of arrows!")
			Audio.play("shoot")
			_end_turn()
		"flurry":
			var e = _nearest_visible_enemy(2)
			if e==null: say("No foe within arm's reach."); return
			_melee_attack(e)
			if e["alive"] == true:
				_melee_attack(e)
				say("...and a second blow before they can blink!")
			_set_cd(ab, 3)
			Audio.play("swing", 0.0, randf_range(0.92, 1.1))
			_end_turn()

func cast_fireball(dir:Vector2i):
	if perk_queue > 0: return
	targeting=false
	if int(player["mp"])<5: return
	player["mp"] -= 5
	Audio.play("fireball")
	var p:Vector2i = player["pos"]
	var dmg := 8 + int(player["level"]*2)
	if tal("u_archon"): dmg = int(dmg*1.5)
	for step in range(1,9):
		var t:Vector2i = p + Vector2i(dir.x*step, dir.y*step)
		if not inb(t.x,t.y) or not walkable(t): break
		var e = enemy_at(t)
		if e!=null:
			var d := maxi(1, dmg - _eff_def(e)/2)
			d = _res_dmg(e, d, true)
			_damage_enemy(e, d)
			add_status(e, "burn", 3, maxi(1, int(player["level"]/2.0)) + _status_bonus())
			fx.emit(e["pos"], "-%d" % d, Color(1.0,0.6,0.2))
			say("Fireball scorches %s for %d — it burns!" % [e["name"], d])
			if int(e["hp"])<=0: _kill_enemy(e)
			break
	_end_turn()

func _nearest_visible_enemy(r:int) -> Variant:
	var best=null; var bd=1e9
	for e in enemies:
		if e["alive"]==false: continue
		if not sees(e["pos"]): continue
		var d := float(e["pos"].distance_to(player["pos"]))
		if d<=r and d<bd: bd=d; best=e
	return best

# ---------------- enemy turn ----------------
func _end_turn():
	turn += 1
	# tick player cooldowns
	for k in player["cd"].keys():
		player["cd"][k] = maxi(0, int(player["cd"][k])-1)
	# tick player status effects (poison/burn damage, regen healing)
	var had_torch := has_status(player, "torch")
	tick_statuses(player)
	if had_torch and not has_status(player, "torch") and alive:
		say("Your torch burns out — the dark presses in.")
		Audio.play("curse", -4.0)
		_refresh_visible()
	# move enemy projectiles
	_tick_projectiles()
	_check_player_death()
	# enemy actions
	if alive:
		for e in enemies:
			if e["alive"]==false: continue
			if tick_statuses(e):
				_kill_enemy(e); continue
			_enemy_act(e)
	# the hireling acts after the foes
	if alive:
		_hire_act()
	# death from enemy attacks
	_check_player_death()
	_tick_events()
	_refresh_visible()
	changed.emit()

## Hunter's Pack: a foe with a living foe beside it strikes +1 harder.
func _pack_bonus(e) -> int:
	if floor_mod != "pack": return 0
	for o in enemies:
		if o == e or o["alive"] != true: continue
		if float(o["pos"].distance_to(e["pos"])) <= 1.5: return 1
	return 0

func _enemy_act(e:Dictionary):
	if str(e.get("intent", "")) == "": _plan_intent(e)
	var planned := str(e.get("intent", ""))
	# Callers may promote or demote a foe after construction; never execute
	# a stale flee/attack choice for a goblin.
	if DB.FLEE_ALWAYS.has(str(e.get("id", ""))):
		var can_flee:bool = _flee_step(e) != e["pos"]
		if (can_flee and planned != "flee") or (not can_flee and planned == "flee"):
			_plan_intent(e)
			planned = str(e.get("intent", ""))
	var dist_now:float = e["pos"].distance_to(player["pos"])
	if dist_now <= 1.5 and planned != "attack" and planned != "flee" and planned != "buff":
		_plan_intent(e)
		planned = str(e.get("intent", ""))
	_enemy_act_legacy(e, planned)
	if bool(e.get("alive", true)): _plan_intent(e)

func _enemy_act_legacy(e:Dictionary, planned:String):
	# stunned / frozen enemies lose their turn
	if has_status(e, "stun") or has_status(e, "freeze"):
		return
	_check_enrage(e)
	# Only a planned flee moves a goblin; a cornered goblin can still fight.
	var fs:Vector2i = e["pos"]
	if planned == "flee": fs = _flee_step(e)
	if fs != e["pos"]:
		# a fleeing treasure goblin makes off with a purse of the hero's gold
		if DB.FLEE_ALWAYS.has(str(e.get("id",""))) and not bool(e.get("stole", false)) \
				and int(player["gold"]) >= 10:
			e["stole"] = true
			var sn := mini(int(player["gold"]), 5 + depth)
			player["gold"] = int(player["gold"]) - sn
			fx.emit(player["pos"], "-%d" % sn, Color(1.0,0.85,0.3))
			Audio.play("curse", -3.0)
			say("The goblin snatches %d gold from your purse!" % sn)
			if insured:
				insured = false
				insured_paid += 1
				player["gold"] = int(player["gold"]) + sn
				fx.emit(player["pos"], "+%d" % sn, Color(0.6,0.95,0.6))
				Audio.play("gold")
				say("But your writ holds — the guild pays back all %d gold!" % sn)
		e["pos"] = fs
		fx.emit(fs, "!", Color(0.9,0.9,0.5))
		if randf() < 0.3: say("The %s squeaks and scurries away!" % e["name"])
		return
	var p:Vector2i = player["pos"]
	var ep:Vector2i = e["pos"]
	# the Void Herald never strikes: it chants, empowering nearby foes
	if str(e.get("id","")) == "herald" and planned == "buff":
		var buffed := 0
		for o in enemies:
			if o == e or o["alive"] != true: continue
			if float(o["pos"].distance_to(e["pos"])) > 2.5: continue
			add_status(o, "atkup", 2, 2)
			add_status(o, "defup", 2, 2)
			fx.emit(o["pos"], "^", Color(0.7,0.4,0.95))
			buffed += 1
		if buffed > 0 and randf() < 0.4:
			say("The Void Herald chants — %d nearby %s surge with power!" % [buffed, "foes" if buffed != 1 else "foe"])
		return
	var dist := ep.distance_to(p)
	if dist <= 1.5 and (planned == "attack" or planned == "flee"):
		# Hollow Crown: some blows pass right through the hero
		if has_relic("hollow_crown") and randf() < 0.15:
			fx.emit(p, "miss", Color(0.8,0.8,0.9))
			say("The %s's blow finds no purchase — the Hollow Crown turns it aside!" % e["name"])
			return
		# melee attack
		if tal("t_evasive") and randf() < 0.2:
			fx.emit(p, "miss", Color(0.7,0.8,0.9))
			say("You slip aside — the %s's blow finds only air!" % e["name"])
			return
		if has_status(player, "evade"):
			(player["st"] as Dictionary).erase("evade")
			fx.emit(p, "miss", Color(0.6,0.62,0.85))
			say("You melt into shadow — the %s's blow hits nothing!" % e["name"])
			return
		var dmg := maxi(1, int(e["atk"]) + _pack_bonus(e) + status_power(e, "atkup") - status_power(e, "weak") - def_total() - _guard() + randi_range(-1,1))
		if tal("t_double_edge"): dmg = maxi(1, int(dmg*1.35))
		lunge.emit(ep, p)
		player["hp"] = int(player["hp"]) - dmg
		fx.emit(p, "-%d" % dmg, Color(1.0,0.35,0.3))
		Audio.play("playerhit", -4.0, randf_range(0.9,1.1))
		death_by = str(e["name"])
		say("%s hits you for %d!" % [e["name"], dmg])
		var oh:Dictionary = e.get("onhit", {})
		if not oh.is_empty() and int(player["hp"]) > 0:
			add_status(player, str(oh["id"]), int(oh["t"]), int(oh["p"]))
			say("%s's blow leaves you %s!" % [e["name"], str(DB.STATUS[str(oh["id"])]["name"]).to_lower()])
		if bool(e.get("drain", false)) and e["alive"] == true:
			var healed := maxi(1, int(dmg/2))
			e["hp"] = mini(int(e["maxhp"]), int(int(e["hp"]) + healed))
			fx.emit(e["pos"], "+%d" % healed, Color(0.72,0.5,0.92))
			say("%s drinks your life!" % e["name"])
		var thorns := int((player["perks"] as Dictionary).get("thorns", 0))
		if thorns > 0:
			var ref := 2*thorns
			_damage_enemy(e, ref)
			fx.emit(e["pos"], "-%d" % ref, Color(0.75,0.75,0.95))
			say("Thorns bite %s for %d!" % [e["name"], ref])
			if int(e["hp"]) <= 0: _kill_enemy(e)
			else: _check_enrage(e)
		return
	# ranged attack if it has one and can see the player
	if planned == "ranged" and bool(e.get("ranged", false)) and dist <= float(e.get("range", 6)) and sees(ep):
		_fire_projectile(e)
		return
	# chase if it can see the player (or was aggrod)
	if sees(ep) or dist < 10:
		var step := _step_toward(ep, p, e)
		if step != ep:
			e["pos"] = step
			return
	# wander
	var dirs:Array[Vector2i] = [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1)]
	dirs.shuffle()
	for d in dirs:
		var t := ep + d
		if walkable(t) and enemy_at(t)==null and t!=p:
			e["pos"]=t; return

## A flier below 30% HP runs from the hero: the walkable neighbour furthest
## away. Returns the foe's own pos when it cannot or need not flee.
func _flee_step(e) -> Vector2i:
	# Only goblins break and run (and pick a pocket when they do). Wounded
	# vermin used to flee below 30% HP; players found it strange, so rats
	# and bats now stand and fight to the death.
	var is_goblin := DB.FLEE_ALWAYS.has(str(e.get("id","")))
	if not is_goblin: return e["pos"]
	if bool(e.get("elite", false)) or bool(e.get("boss", false)) or bool(e.get("final", false)):
		return e["pos"]
	var ep:Vector2i = e["pos"]
	var best := ep
	var bd := -1.0
	for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
			Vector2i(1,1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(-1,-1)]:
		var t:Vector2i = ep + d
		if not walkable(t) or t == player["pos"]: continue
		if enemy_at(t) != null: continue
		var dd := float(t.distance_to(player["pos"]))
		if dd > bd: bd = dd; best = t
	return best

func _step_toward(from:Vector2i, to:Vector2i, e, avoid:Array = []) -> Vector2i:
	var dx := signi(to.x-from.x)
	var dy := signi(to.y-from.y)
	var options:Array[Vector2i] = []
	if dx!=0: options.append(Vector2i(dx,0))
	if dy!=0: options.append(Vector2i(0,dy))
	if dx!=0 and dy!=0: options.append(Vector2i(dx,dy))
	options.shuffle()
	for d in options:
		var t := from + d
		if avoid.has(t): continue
		if walkable(t) and enemy_at(t)==null and t!=player["pos"]:
			return t
	return from

# ---------------- descend ----------------
func _descend():
	if depth >= MAX_DEPTH and ng_plus == 0:
		say("There is no deeper. The Hollow King waits above...")
		return
	depth += 1
	Audio.play("stairs")
	_gen_depth()

## New Game+: the run continues past the final depth. Foes and rewards scale
## with the cycle count; a "final" boss marks every multiple of MAX_DEPTH.
func continue_ng_plus():
	won = false
	ng_plus += 1
	depth += 1
	Audio.play("stairs")
	_gen_depth()
	say("NEW GAME+%d — the descent never ends. Foes grow mightier; so does your glory." % ng_plus)

func say(msg:String):
	ground_log.append(msg)
	if ground_log.size()>300: ground_log.pop_front()

# ---------------- save / load ----------------
const SAVE_PATH := "user://save.json"

## Serializes the run to a JSON-safe dictionary. The floor itself is not
## stored — it is regenerated deterministically from (seed_base, depth).
func to_save() -> Dictionary:
	var es := []
	for e in enemies:
		var d:Dictionary = (e as Dictionary).duplicate()
		d["pos"] = [e["pos"].x, e["pos"].y]
		d["tint"] = [e["tint"].r, e["tint"].g, e["tint"].b, e["tint"].a]
		es.append(d)
	var its := []
	for it in items:
		its.append({"pos": [it["pos"].x, it["pos"].y], "id": it["id"], "amount": it["amount"], "locked": bool(it.get("locked", false))})
	var trs := []
	for tr in traps:
		trs.append({"pos": [tr["pos"].x, tr["pos"].y], "hidden": tr["hidden"], "armed": tr["armed"]})
	var shs := []
	for sh in shrines:
		shs.append({"pos": [sh["pos"].x, sh["pos"].y], "used": sh["used"]})
	var prs := []
	for pr in projectiles:
		prs.append({"pos": [pr["pos"].x, pr["pos"].y], "dir": [pr["dir"].x, pr["dir"].y],
			"dmg": pr["dmg"], "burn": pr["burn"], "src": str(pr.get("src", "")),
			"color": [pr["color"].r, pr["color"].g, pr["color"].b, pr["color"].a]})
	var evs := []
	for ev in events:
		evs.append({"kind": str(ev["kind"]), "pos": [ev["pos"].x, ev["pos"].y], "t": int(ev["t"]),
			"fairy": bool(ev.get("fairy", false)), "dealer": bool(ev.get("dealer", false)),
			"cursed": bool(ev.get("cursed", false))})
	var lts := []
	for tb in lore_tablets:
		lts.append({"pos": [tb["pos"].x, tb["pos"].y], "id": str(tb["id"])})
	var mer := {}
	if not merchant.is_empty():
		mer = {"pos": [merchant["pos"].x, merchant["pos"].y],
			"stock": merchant["stock"].duplicate(true),
			"hire": merchant.get("hire", []).duplicate(true),
			"bounties": merchant.get("bounties", []).duplicate(true),
			"wander": bool(merchant.get("wander", false)),
			"fairy": bool(merchant.get("fairy", false)),
			"dealer": bool(merchant.get("dealer", false)),
			"cursed": bool(merchant.get("cursed", false))}
	var hlr := {}
	if not hireling.is_empty():
		hlr = hireling.duplicate(true)
		hlr["pos"] = [hireling["pos"].x, hireling["pos"].y]
		hlr["tint"] = [hireling["tint"].r, hireling["tint"].g, hireling["tint"].b, hireling["tint"].a]
	var hlr2 := {}
	if not hireling2.is_empty():
		hlr2 = hireling2.duplicate(true)
		hlr2["pos"] = [hireling2["pos"].x, hireling2["pos"].y]
		hlr2["tint"] = [hireling2["tint"].r, hireling2["tint"].g, hireling2["tint"].b, hireling2["tint"].a]
	var p := player.duplicate(true)
	p["pos"] = [player["pos"].x, player["pos"].y]
	return {
		"v": 1, "depth": depth, "seed_base": seed_base, "turn": turn,
		"alive": alive, "won": won, "kills": kills, "diff": diff,
		"ng_plus": ng_plus, "daily": daily, "weekly": weekly,
		"hireling": hlr, "hireling2": hlr2,
		"relics": relics.duplicate(), "relic_stone": relic_stone,
		"floor_mod": floor_mod,
		"events": evs,
		"lore_found": lore_found.duplicate(),
		"lore_tablets": lts,
		"bounties_taken": bounties_taken.duplicate(true),
		"bounties_done": bounties_done,
		"fairy_blessings": fairy_blessings,
		"caravan_trades": caravan_trades,
		"insured": insured,
		"insured_paid": insured_paid,
		"meta_bounty_base": meta_bounty_base,
		"perk_queue": perk_queue, "perk_offers": perk_offers.duplicate(),
		"ground_log": ground_log.duplicate(),
		"explored": explored.duplicate(),
		"player": p, "enemies": es, "items": its, "traps": trs,
		"shrines": shs, "merchant": mer, "projectiles": prs,
		"doors": doors_opened.duplicate(),
		"seen_foes": seen_foes.duplicate(),
		"kill_counts": kill_counts.duplicate(),
		"mbase": meta_baseline.duplicate(),
	}

## Restores a save made by to_save(). Returns false on bad or old data.
func load_save(data:Dictionary) -> bool:
	if int(data.get("v", 0)) != 1: return false
	if not data.has("player"): return false
	depth = int(data["depth"])
	seed_base = int(data["seed_base"])
	turn = int(data["turn"])
	alive = bool(data["alive"])
	won = bool(data["won"])
	kills = int(data["kills"])
	diff = str(data.get("diff", "normal"))
	if not DB.DIFFS.has(diff): diff = "normal"
	ng_plus = int(data.get("ng_plus", 0))
	daily = bool(data.get("daily", false))
	weekly = bool(data.get("weekly", false))
	relics.clear()
	for rid in data.get("relics", []):
		if DB.RELICS.has(str(rid)): relics.append(str(rid))
	relic_stone = int(data.get("relic_stone", 0))
	floor_mod = str(data.get("floor_mod", ""))
	if not DB.FLOOR_MODS.has(floor_mod): floor_mod = ""
	events.clear()
	for ev in data.get("events", []):
		var kind := str(ev.get("kind", ""))
		if not DB.EVENT_KINDS.has(kind): continue
		events.append({"kind": kind, "pos": _v2i(ev["pos"]), "t": int(ev.get("t", 0)),
			"fairy": bool(ev.get("fairy", false)), "dealer": bool(ev.get("dealer", false)),
			"cursed": bool(ev.get("cursed", false))})
	bounties_taken = []
	for bt in data.get("bounties_taken", []):
		if not DB.ENEMIES.has(str(bt.get("id", ""))): continue
		bounties_taken.append({"id": str(bt["id"]), "need": int(bt.get("need", 1)),
			"done": int(bt.get("done", 0)), "reward": int(bt.get("reward", 0))})
	bounties_done = int(data.get("bounties_done", 0))
	fairy_blessings = int(data.get("fairy_blessings", 0))
	caravan_trades = int(data.get("caravan_trades", 0))
	insured = bool(data.get("insured", false))
	insured_paid = int(data.get("insured_paid", 0))
	meta_bounty_base = int(data.get("meta_bounty_base", 0))
	ground_log.assign(data["ground_log"])
	perk_queue = int(data.get("perk_queue", 0))
	perk_offers.clear()
	for pid in data.get("perk_offers", []):
		perk_offers.append(str(pid))
	if perk_queue > 0 and perk_offers.is_empty():
		_offer_perks()
	# regenerate the floor from the seed (identical to the saved one)
	dungeon = DungeonGen.generate(depth, seed_base + depth*7919)
	w = dungeon["w"]; h = dungeon["h"]
	type_arr = dungeon["type"]; atlas_arr = dungeon["atlas"]
	biome = dungeon["biome"]
	explored.assign(data["explored"])
	visible.resize(w*h)
	for i in range(w*h): visible[i]=false
	player = _deser_player(data["player"])
	enemies.clear()
	for e in data["enemies"]: enemies.append(_deser_enemy(e))
	vid_ctr = 0
	for e in enemies:
		e["vid"] = vid_ctr
		vid_ctr += 1
	items.clear()
	for it in data["items"]:
		items.append({"pos": _v2i(it["pos"]), "id": str(it["id"]), "amount": int(it["amount"]), "locked": bool(it.get("locked", false))})
	traps.clear()
	for tr in data["traps"]:
		traps.append({"pos": _v2i(tr["pos"]), "hidden": bool(tr["hidden"]), "armed": bool(tr["armed"])})
	shrines.clear()
	for sh in data["shrines"]:
		shrines.append({"pos": _v2i(sh["pos"]), "used": bool(sh["used"])})
	lore_tablets.clear()
	for tb in data.get("lore_tablets", []):
		lore_tablets.append({"pos": _v2i(tb["pos"]), "id": str(tb["id"])})
	lore_found = []
	for lid in data.get("lore_found", []): lore_found.append(str(lid))
	projectiles.clear()
	for pr in data["projectiles"]:
		var c:Array = pr["color"]
		projectiles.append({"pos": _v2i(pr["pos"]), "dir": _v2i(pr["dir"]),
			"dmg": int(pr["dmg"]), "burn": bool(pr["burn"]), "src": str(pr.get("src", "")),
			"color": Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]))})
	merchant = {}
	var m:Dictionary = data.get("merchant", {})
	if not m.is_empty():
		var stock := []
		for s in m["stock"]:
			stock.append({"id": str(s["id"]), "price": int(s["price"])})
		var hires := []
		for hd in m.get("hire", []):
			hires.append({"id": str(hd["id"]), "price": int(hd["price"])})
		if hires.is_empty() and not bool(m.get("fairy", false)) and not bool(m.get("dealer", false)):
			hires = _hire_options()   # legacy save: offer what this depth unlocks
		var bcts := []
		for bt in m.get("bounties", []):
			if not DB.ENEMIES.has(str(bt["id"])): continue
			bcts.append({"id": str(bt["id"]), "need": int(bt["need"]), "reward": int(bt["reward"])})
		merchant = {"pos": _v2i(m["pos"]), "stock": stock, "hire": hires, "bounties": bcts,
			"wander": bool(m.get("wander", false)), "fairy": bool(m.get("fairy", false)),
			"dealer": bool(m.get("dealer", false)), "cursed": bool(m.get("cursed", false))}
	hireling = _deser_hireling(data.get("hireling", {}))
	hireling2 = _deser_hireling(data.get("hireling2", {}))
	doors_opened.clear()
	for dcell in data.get("doors", []):
		var dc:Vector2i = _v2i(dcell)
		doors_opened.append([dc.x, dc.y])
		type_arr[_idx(dc.x, dc.y)] = DB.T.FLOOR
	seen_foes.clear()
	for sf in data.get("seen_foes", []): seen_foes[str(sf)] = true
	kill_counts.clear()
	for kc in data.get("kill_counts", {}):
		kill_counts[str(kc)] = int(data["kill_counts"][kc])
	meta_baseline.clear()
	for mb in data.get("mbase", {}):
		meta_baseline[str(mb)] = int(data["mbase"][mb])
	_refresh_visible()
	return true

func _deser_hireling(hl:Dictionary) -> Dictionary:
	if hl.is_empty(): return {}
	var h:Dictionary = hl.duplicate(true)
	h["pos"] = _v2i(hl["pos"])
	if hl.has("tint"):
		var hc:Array = hl["tint"]
		h["tint"] = Color(float(hc[0]), float(hc[1]), float(hc[2]), float(hc[3]))
	else:
		h["tint"] = Color.WHITE
	for k in ["hp","maxhp","atk","def","xp","level","ranged_dmg","range"]:
		h[k] = int(h.get(k, 0))
	h["ranged"] = bool(h.get("ranged", false))
	return h

func _v2i(a:Array) -> Vector2i: return Vector2i(int(a[0]), int(a[1]))

func _deser_player(d:Dictionary) -> Dictionary:
	var p:Dictionary = d.duplicate(true)
	p["pos"] = _v2i(d["pos"])
	for k in ["hp","maxhp","mp","maxmp","base_atk","base_def","fov","level","xp","xp_next","gold","train_n"]:
		p[k] = int(p.get(k, 0))
	if not p.has("perks"): p["perks"] = {}
	if not p.has("talents"): p["talents"] = {}
	if not p.has("cursed"): p["cursed"] = ""
	if not p.has("ring"): p["ring"] = ""
	for sk in ["helm","gloves","pants","boots","amulet"]:
		if not p.has(sk): p[sk] = ""
	var pk:Dictionary = p["perks"]
	for k in pk.keys():
		pk[k] = int(pk[k])
	var st:Dictionary = p["st"]
	for id in st.keys():
		st[id] = {"t": int(st[id]["t"]), "p": int(st[id]["p"])}
	var cd:Dictionary = p["cd"]
	for k in cd.keys():
		cd[k] = int(cd[k])
	return p

func _deser_enemy(d:Dictionary) -> Dictionary:
	var e:Dictionary = d.duplicate(true)
	e["pos"] = _v2i(d["pos"])
	var c:Array = d["tint"]
	e["tint"] = Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]))
	for k in ["hp","maxhp","atk","def","xp"]:
		e[k] = int(e[k])
	e["res"] = int(e.get("res", 0))   # older saves have no resistance field
	var eid := str(e.get("id", ""))
	var base:Dictionary = DB.ENEMIES.get(eid, DB.BOSSES.get(eid, {}))
	if not e.has("ranged_dmg"):
		e["ranged_dmg"] = int(base.get("ranged_dmg", 0))
	for k in ["ranged_dmg","range"]:
		e[k] = maxi(0, int(e.get(k, 0)))
	e["phase_index"] = maxi(0, int(e.get("phase_index", 0)))
	e["ranged"] = bool(e.get("ranged", false))
	e["burn"] = bool(e.get("burn", false))
	e["phase_name"] = str(e.get("phase_name", ""))
	var default_multi:bool = bool(e.get("boss", false)) and DB.BOSS_PHASES.has(eid)
	e["multi_phase"] = bool(e.get("multi_phase", default_multi))
	e["intent"] = str(e.get("intent", ""))
	if not e.has("alive"): e["alive"] = true
	var st:Dictionary = e["st"]
	for id in st.keys():
		st[id] = {"t": int(st[id]["t"]), "p": int(st[id]["p"])}
	if e["intent"] == "": _plan_intent(e)
	return e