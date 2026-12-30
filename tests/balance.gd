extends Node
## Automated balance report: a deterministic stair-seeking bot plays every
## class on every difficulty. It is a diagnostic, not a pass/fail game test.
## Run: godot --headless res://tests/balance.tscn

const SEEDS := [1, 99, 12345]
const MAX_TURNS := 2500

func _ready():
	var runs := []
	var totals := {}
	for cid in DB.CLASSES.keys():
		for diff in DB.DIFFS.keys():
			var key := "%s/%s" % [cid, diff]
			totals[key] = {"runs": 0, "wins": 0, "deaths": 0, "depth": 0, "turns": 0}
			for seed in SEEDS:
				var r := _bot_run(str(cid), str(diff), int(seed))
				runs.append(r)
				var t:Dictionary = totals[key]
				t["runs"] += 1
				t["depth"] += int(r["depth"])
				t["turns"] += int(r["turns"])
				if bool(r["won"]): t["wins"] += 1
				else: t["deaths"] += 1
	var report := {"generated": Time.get_datetime_string_from_system(), "runs": runs, "summary": []}
	for key in totals.keys():
		var t:Dictionary = totals[key]
		var n := maxi(1, int(t["runs"]))
		var row := {"class_difficulty": key, "runs": t["runs"], "wins": t["wins"],
			"deaths": t["deaths"], "win_rate": float(t["wins"]) / n,
			"avg_depth": float(t["depth"]) / n, "avg_turns": float(t["turns"]) / n}
		report["summary"].append(row)
		print("BALANCE %-14s runs=%d wins=%d deaths=%d win_rate=%.1f%% avg_depth=%.2f avg_turns=%.1f" % [
			key, int(t["runs"]), int(t["wins"]), int(t["deaths"]),
			float(row["win_rate"]) * 100.0, float(row["avg_depth"]), float(row["avg_turns"])])
	var path := "user://balance_report.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("BALANCE could not write %s" % path)
		get_tree().quit(1)
		return
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("=== BALANCE DONE runs=%d report=%s ===" % [runs.size(), path])
	get_tree().quit(0)

func _bot_run(cid:String, diff:String, seed_val:int) -> Dictionary:
	var g := Game.new()
	g.new_run(cid, seed_val, diff)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 991
	var guard := 0
	while g.alive and not g.won and guard < MAX_TURNS:
		guard += 1
		_resolve_choices(g)
		if not g.alive or g.won: break
		if g.targeting:
			var foe = _nearest_foe(g)
			var d := Vector2i.ZERO
			if foe != null:
				var delta:Vector2i = foe["pos"] - g.player["pos"]
				d = Vector2i(signi(delta.x), signi(delta.y))
			if d == Vector2i.ZERO: d = Vector2i(1, 0)
			g.cast_fireball(d)
			continue
		if int(g.player["hp"]) * 3 < int(g.player["maxhp"]) and g.player["inv"].has("pot_red"):
			g.use_item("pot_red")
			continue
		# Use ready abilities before walking so the report measures builds, not
		# just a bot that never presses Q/R/T.
		var before_turn := int(g.turn)
		var first := str(g.ability_key())
		if int(g.player["cd"].get(first, 0)) == 0:
			g.use_ability()
			if g.targeting: continue
			if int(g.turn) != before_turn: continue
		var second := str(g.ability2_key())
		if int(g.player["cd"].get(second, 0)) == 0:
			g.use_ability2()
			if int(g.turn) != before_turn: continue
		var third := str(g.ability3_key())
		if int(g.player["cd"].get(third, 0)) == 0:
			g.use_ability3()
			if int(g.turn) != before_turn: continue
		var path:Array = g.find_path(g.dungeon["stairs"])
		if not path.is_empty():
			var nxt:Vector2i = path[0]
			var d:Vector2i = nxt - g.player["pos"]
			g.player_move(d.x, d.y)
			continue
		var foe = _nearest_foe(g)
		if foe != null:
			var delta:Vector2i = foe["pos"] - g.player["pos"]
			if maxi(absi(delta.x), absi(delta.y)) == 1:
				g.player_move(signi(delta.x), signi(delta.y))
				continue
		var dirs := [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1),
			Vector2i(1,1), Vector2i(-1,-1), Vector2i(1,-1), Vector2i(-1,1)]
		var d:Vector2i = dirs[rng.randi_range(0, dirs.size() - 1)]
		var before:Vector2i = g.player["pos"]
		g.player_move(d.x, d.y)
		if g.player["pos"] == before and g.alive and not g.won:
			g.player_wait()
	return {"class": cid, "difficulty": diff, "seed": seed_val,
		"alive": g.alive, "won": g.won, "depth": g.depth,
		"level": int(g.player["level"]), "kills": g.kills,
		"turns": g.turn, "death_by": g.death_by}

func _resolve_choices(g) -> void:
	var guard := 0
	while not g.talent_offers.is_empty() and guard < 30:
		g.apply_talent(str(g.talent_offers[0])); guard += 1
	while not g.perk_offers.is_empty() and guard < 30:
		g.apply_perk(str(g.perk_offers[0])); guard += 1

func _nearest_foe(g):
	var best = null
	var best_d := 9999
	for e in g.enemies:
		if not bool(e.get("alive", true)) or not g.sees(e["pos"]): continue
		var d:Vector2i = e["pos"] - g.player["pos"]
		var dist := maxi(absi(d.x), absi(d.y))
		if dist < best_d:
			best_d = dist; best = e
	return best
