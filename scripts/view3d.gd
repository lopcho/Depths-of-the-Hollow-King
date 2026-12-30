extends Node3D
## Optional 3D view (toggled with F3 in main.gd): the same dungeon drawn with
## the low-poly kit in assets/models3d. It adds screen picking, route markers,
## and camera-aware wall occlusion. A pure mirror of the game state — it reads
## the Game every sync() and changes nothing. Tile (x,y) maps to world
## (x, 0, y).
##
## Orientation: the kit's models face the camera as built (south), which after
## the glTF import means +Z; _face_rot() turns a wanted direction into a Y
## rotation. The hero faces the way it last walked, foes and hirelings face
## the hero, everything else stands at the default.
##
## Camera: trails the hero from the south. Right-drag orbits, the wheel zooms,
## and the view glides between turns instead of snapping.
##
## Animation: the things that move (hero, foes, hireling, fairy) are kept as
## actors keyed to their identity, so a unit keeps its node between turns and
## eases toward its new tile without ever restarting mid-move. Idle motion
## follows the model (flyers
## hover and roll, slimes squash and stretch, humanoids breathe and bob,
## bosses breathe slowly); melee blows lunge the attacker along the game's
## lunge signal, wounds punch the struck unit, and a slain foe flattens and
## sinks before its node is freed. Every visible foe carries a health bar
## overhead: a dark plate with a green/amber/red fill that resizes each turn
## and always faces the camera. Every actor casts its real shadow; the hero
## turns to face the step it just took and keeps that face until the next. The
## carried torch stays behind the hero, so the shadow points along its facing.

const M3D := "res://assets/models3d/"

## main.gd can connect this signal, or install one callback, to commit a picked
## tile to its existing path queue. The view itself never changes game state.
signal tile_selected(tile: Vector2i)
var tile_selected_callback: Callable = Callable()

var game = null
var reduced_motion := false
var high_contrast := false
var scenes := {}            # model name -> PackedScene, loaded on first use
var tile_meshes := {}       # tile/prop name -> ArrayMesh, for the MultiMeshes
var floor_mat: StandardMaterial3D
var wall_mat: StandardMaterial3D
var floor_dim_mat: StandardMaterial3D
var wall_dim_mat: StandardMaterial3D
var lava_mat: StandardMaterial3D
var ice_mat: StandardMaterial3D
var mm_floor: MultiMeshInstance3D
var mm_wall: MultiMeshInstance3D
var mm_floor_dim: MultiMeshInstance3D
var mm_wall_dim: MultiMeshInstance3D
var mm_wall_fade: MultiMeshInstance3D
var wall_fade_mat: StandardMaterial3D
var mm_route: MultiMeshInstance3D
var route_mat: StandardMaterial3D
var cam: Camera3D
var torch_light: OmniLight3D
var used := {}              # model name -> Array of nodes on the field now
var free := {}              # model name -> Array of parked nodes to reuse
var _pface := 0.0            # the hero's facing: the last step's direction
var _last_pp := Vector2i(-999, -999)
var _last_game = null        # the run this facing state belongs to
var _last_depth := -1        # the floor this facing state belongs to
var _actors := {}           # anim key -> actor dict (hero, foes, hireling, fairy)
var _lunges := {}           # anim key -> world offset that decays (melee blows)
var _hits := {}             # anim key -> msec of the last wound (hit punch)
var _lunge_src = null
var _fx_src = null
var _bars := {}             # anim key -> {bg, fg, fmat, y, w, ratio} health bars
var _wall_entries: Array = [] # explored wall cells, with their base visibility
var _wall_fade: Dictionary = {} # tile -> smoothed occlusion amount (0 solid, 1 clear)
var _route_preview: Array = [] # tiles currently marked by the route preview
var _route_goal: Variant = null # destination used to refresh the preview after sync

# camera state: yaw 0 puts the camera on +Z, south of the hero
var _cam_yaw := 0.0
var _cam_dist := 9.0
var _cam_tilt := 0.95       # height as a fraction of dist; drag changes it
var _cam_target := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _dragging := false
var _drag_pos := Vector2.ZERO
var _snapped := false

func setup(g) -> void:
	game = g
	_lights()
	_materials()
	_mkes()

func sync(g) -> void:
	if game == null: setup(g)
	game = g
	_wire(g)
	# biome tint on the two shared tile materials
	var tint:Color = g.biome.get("tint", Color.WHITE)
	var wtint:Color = g.biome.get("wall_tint", Color.WHITE)
	floor_mat.albedo_color = tint * 0.5
	wall_mat.albedo_color = wtint * 0.8
	floor_dim_mat.albedo_color = tint * Color(0.38, 0.38, 0.46)
	wall_dim_mat.albedo_color = wtint * Color(0.38, 0.38, 0.46)
	# Per-instance colours carry the animated alpha; the material supplies the biome tint.
	wall_fade_mat.albedo_color = Color(wtint.r * 0.9, wtint.g * 0.9, wtint.b * 0.9, 1.0)

	# park everything from the last sync
	for k in used.keys():
		var arr:Array = free.get(k, [])
		for n in used[k]:
			n.visible = false
			arr.append(n)
		free[k] = arr
	used.clear()

	var gw:int = g.w
	var gh:int = g.h
	var stairs:Vector2i = g.dungeon["stairs"]
	var pp:Vector2i = g.player["pos"]
	var pp3 := _p3(pp)
	# the hero turns to face the step it just took and keeps that face
	# until the next step. Only a real step (one tile, or two on ice) may
	# set it: a new run resets the facing to the camera, and a floor change
	# (stairs, tracked by depth) or a blink teleport keeps the current face
	# instead of deriving one from unrelated coordinates — that used to
	# swing the hero toward south for a moment before real steps corrected it.
	var dep := int(g.depth)
	if g != _last_game:
		_last_game = g
		_last_depth = dep
		_pface = 0.0
		_wall_fade.clear()
	elif dep < _last_depth:
		# a new run resets depth to 1: fresh facing toward the camera
		_last_depth = dep
		_pface = 0.0
		_wall_fade.clear()
	elif dep != _last_depth:
		# stairs: keep the current face, never derive one from old tiles
		_last_depth = dep
		_wall_fade.clear()
	elif pp != _last_pp and _last_pp.x > -900:
		var d := Vector3(pp.x - _last_pp.x, 0.0, pp.y - _last_pp.y)
		if d.length() <= 2.5 and d.length_squared() > 0.0:
			_pface = _face_rot(d)
	_last_pp = pp

	var f_vis:Array = []; var f_exp:Array = []
	var wall_entries:Array = []
	for y in range(gh):
		for x in range(gw):
			var p := Vector2i(x, y)
			var t:int = g.type_arr[y*gw + x]
			if not g.explored_at(p): continue
			var p3 := Vector3(x, 0.0, y)
			var xf := Transform3D(Basis(), p3)
			if t == DB.T.WALL:
				wall_entries.append({"p": p, "xf": xf, "visible": g.sees(p)})
				continue
			# floor-like cells: the floor slab, plus specials on top
			if g.sees(p): f_vis.append(xf)
			else: f_exp.append(xf)
			if t == DB.T.LAVA: _place("tile_floor", p3, 1.0, lava_mat)
			elif t == DB.T.ICE: _place("tile_floor", p3, 1.0, ice_mat)
			elif t == DB.T.DOOR: _place("tile_door", p3)
			if p == stairs: _place("tile_stairs", p3)
			# biome scatter: a deterministic handful of cells get a prop
			if t == DB.T.FLOOR and g.sees(p) and _scatter_hash(x, y) % 11 == 0:
				var h := _scatter_hash(x, y)
				var off := Vector3(float((h >> 3) % 7 - 3) * 0.09, 0.0, float((h >> 7) % 7 - 3) * 0.09)
				_place(_biome_prop(g), p3 + off, 0.6 + float((h >> 5) % 3) * 0.15, null, float(h % 628) / 100.0)
	_wall_entries = wall_entries
	_fill(mm_floor, f_vis)
	_fill(mm_floor_dim, f_exp)

	# --- the things that move: actors keyed to their identity, so a unit
	# keeps its node between turns and animates instead of teleporting ---
	var keep := {}
	_actor("hero", "char_" + str(g.player.get("class", "warrior")), pp3, 1.0, _pface)
	keep["hero"] = true
	var to_player := Vector3.ZERO
	for e in g.enemies:
		var key := "e%d" % int(e.get("vid", -1))
		if not bool(e.get("alive", true)):
			if _actors.has(key) and not bool(_actors[key]["dying"]): _die(key)
			continue
		if not g.sees(e["pos"]): continue
		var m := _foe_model(str(e["id"]))
		to_player = (pp3 - _p3(e["pos"])).normalized()
		_actor(key, m, _p3(e["pos"]),
			1.6 if m.begins_with("boss_") else (1.25 if bool(e.get("elite", false)) else 1.0),
			_face_rot(to_player), true)
		_set_bar(key, clampf(float(e["hp"]) / maxf(1.0, float(e["maxhp"])), 0.0, 1.0))
		_readout(key, _foe_readout(e))
		keep[key] = true
	if not g.hireling.is_empty():
		to_player = (pp3 - _p3(g.hireling["pos"])).normalized()
		_actor("hire", "hire_" + str(g.hireling["id"]), _p3(g.hireling["pos"]), 1.0, _face_rot(to_player))
		keep["hire"] = true
	if not g.hireling2.is_empty():
		to_player = (pp3 - _p3(g.hireling2["pos"])).normalized()
		_actor("hire2", "hire_" + str(g.hireling2["id"]), _p3(g.hireling2["pos"]), 1.0, _face_rot(to_player))
		keep["hire2"] = true
	for ev in g.events:
		if not g.explored_at(ev["pos"]): continue
		if str(ev["kind"]) == "merchant": _place("npc_merchant", _p3(ev["pos"]))
		elif str(ev["kind"]) == "cache": _place("prop_chest", _p3(ev["pos"]), 0.9)
		elif str(ev["kind"]) == "rune": _place("prop_shrine", _p3(ev["pos"]), 0.8)
		elif str(ev["kind"]) == "fairy":
			var fk := "fairy_%d_%d" % [int(ev["pos"].x), int(ev["pos"].y)]
			_actor(fk, "npc_fairy", _p3(ev["pos"]), 1.0, 0.0)
			keep[fk] = true
	for key in _actors.keys():
		if not keep.has(key) and not bool(_actors[key]["dying"]): _release(key)
	for sh in g.shrines:
		if not bool(sh["used"]) and g.explored_at(sh["pos"]):
			_place("prop_shrine", _p3(sh["pos"]))
	for lt in g.lore_tablets:
		if g.explored_at(lt["pos"]): _place("prop_tablet", _p3(lt["pos"]))
	for it in g.items:
		if not g.sees(it["pos"]): continue
		_place(_item_model(str(it["id"])), _p3(it["pos"]), 0.9)


	_cam_target = pp3 + Vector3(0.0, 0.5, 0.0)
	var camera_snap := not _snapped or (_cam_target - cam.position).length() > 6.0
	if camera_snap:
		_snapped = true
		_cam_look = _cam_target
		_update_cam()
	if _route_goal != null:
		var goal:Vector2i = _route_goal
		if g.inb(goal.x, goal.y) and g.explored_at(goal):
			set_route_preview(g.find_path(goal), goal)
		else:
			clear_route_preview()
	_update_wall_occlusion(0.0, camera_snap)

## Y rotation that points a model (forward +Z as imported) along dir (XZ).
func _face_rot(dir: Vector3) -> float:
	if dir.length_squared() < 0.001: return PI
	return atan2(dir.x, dir.z)

## True when the segment a-b passes through the box centred at ctr.
func _seg_hits_box(a: Vector3, b: Vector3, ctr: Vector3, h: Vector3) -> bool:
	return _segment_box_entry(a, b, ctr, h) >= 0.0

## Slab intersection in segment parameter space. Returns the first entry in
## [0, 1], or -1 when the segment misses. This is analytic: no physics queries.
func _segment_box_entry(a: Vector3, b: Vector3, ctr: Vector3, h: Vector3) -> float:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for i in range(3):
		var lo := ctr[i] - h[i]
		var hi := ctr[i] + h[i]
		if absf(d[i]) < 0.000001:
			if a[i] < lo or a[i] > hi: return -1.0
		else:
			var inv := 1.0 / d[i]
			var tn := (lo - a[i]) * inv
			var tf := (hi - a[i]) * inv
			if tn > tf:
				var tmp := tn; tn = tf; tf = tmp
			t0 = maxf(t0, tn)
			t1 = minf(t1, tf)
			if t0 > t1: return -1.0
	if t1 < 0.0 or t0 > 1.0: return -1.0
	return maxf(0.0, t0)

## A stable per-cell number so the scatter never shimmers between turns.
func _scatter_hash(x:int, y:int) -> int:
	return (x * 73856093) ^ (y * 19349663)

## The biome's litter: pebbles, bones, crystals, moss or embers.
func _biome_prop(g) -> String:
	match str(g.biome.get("prop", "")):
		"bones": return "prop_bones"
		"crystals": return "prop_crystals"
		"moss": return "prop_moss"
		"embers": return "prop_embers"
	return "prop_pebbles"

func _p3(p:Vector2i) -> Vector3: return Vector3(p.x, 0.0, p.y)

## Project a viewport pixel onto the logical tile plane (y = 0). Tiles are
## centred on integer world coordinates, so the hit is rounded to its cell.
## Returns null for a parallel/behind ray or a point outside the dungeon grid.
func pick_tile(screen_pos: Vector2) -> Variant:
	if cam == null or game == null: return null
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.000001: return null
	var t := -origin.y / dir.y
	if t < 0.0: return null
	var hit := origin + dir * t
	var tile := Vector2i(roundi(hit.x), roundi(hit.z))
	if not game.inb(tile.x, tile.y): return null
	return tile

## Install an alternative to connecting tile_selected. Pass Callable() to clear it.
func set_tile_selected_callback(callback: Callable) -> void:
	tile_selected_callback = callback

## Select a grid tile, refresh its route markers, then notify both APIs.
func select_tile(tile: Vector2i) -> void:
	if game == null or not game.inb(tile.x, tile.y): return
	preview_tile(tile)
	tile_selected.emit(tile)
	if tile_selected_callback.is_valid(): tile_selected_callback.call(tile)

## Show a route without changing the game. main.gd can pass game.find_path(tile).
func set_route_preview(path: Array, goal: Variant = null) -> void:
	_route_preview.clear()
	for p in path:
		if p is Vector2i and game != null and game.inb(p.x, p.y):
			_route_preview.append(p)
	_route_goal = goal
	if _route_goal == null and not _route_preview.is_empty():
		_route_goal = _route_preview.back()
	_fill_route_markers()

func clear_route_preview() -> void:
	_route_preview.clear()
	_route_goal = null
	_fill_route_markers()

## Preview the path to a hovered or selected tile. Unexplored and unreachable
## tiles simply produce no markers.
func preview_tile(tile: Vector2i) -> void:
	if game == null or not game.inb(tile.x, tile.y) or not game.explored_at(tile):
		clear_route_preview()
		return
	set_route_preview(game.find_path(tile), tile)

func _fill_route_markers() -> void:
	if mm_route == null or mm_route.multimesh == null: return
	var transforms:Array = []
	for p in _route_preview:
		transforms.append(Transform3D(Basis(), _p3(p) + Vector3(0.0, 0.12, 0.0)))
	_fill(mm_route, transforms)

## One model on the field; reuses a parked instance when there is one.
func _place(name: String, p3: Vector3, scl := 1.0, mat:Material = null, rot := 0.0) -> void:
	var sc = _scene(name)
	if sc == null: return
	var n:Node3D
	var arr:Array = free.get(name, [])
	if not arr.is_empty(): n = arr.pop_back()
	else:
		n = sc.instantiate()
		_shadow(n)
		add_child(n)
	var uarr:Array = used.get(name, [])
	uarr.append(n); used[name] = uarr
	n.visible = true
	n.position = p3
	n.scale = Vector3.ONE * scl
	n.rotation = Vector3.ZERO
	n.rotate_y(rot)
	if mat != null:
		for c in n.find_children("*", "MeshInstance3D", false, false):
			(c as MeshInstance3D).material_override = mat

## Shadows on (or off) everything in the tree; the compatibility renderer
## honours these.
func _shadow(n: Node, on := true) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children(): _shadow(c, on)

func _scene(name: String):
	if scenes.has(name): return scenes[name]
	var path := M3D + name + ".glb"
	if not ResourceLoader.exists(path):
		scenes[name] = null
		return null
	var sc = load(path)
	scenes[name] = sc
	return sc

## The foe's model: mon_<id>, else boss_<id> (slime_king and friends).
func _foe_model(id:String) -> String:
	for cand in ["mon_" + id, "boss_" + id]:
		if ResourceLoader.exists(M3D + cand + ".glb"): return cand
	return "mon_rat"

## Compact telegraph text for the 3D view. The full phrase lives in the 2D
## tooltip; these labels remain legible without a hover in either view.
func _foe_readout(e:Dictionary) -> String:
	var tag := "WAIT"
	match str(e.get("intent", "")):
		"attack": tag = "MELEE"
		"ranged": tag = "RANGED"
		"flee": tag = "FLEE"
		"buff": tag = "BUFF"
		"chase": tag = "CHASE"
		"wander": tag = "WANDER"
	var form := int(e.get("phase_index", 0))
	if form > 0: tag += " · FORM %d" % (form + 1)
	return tag

func _item_model(id:String) -> String:
	if id.find("chest") >= 0: return "prop_chest"
	if id.find("gold") >= 0: return "item_gold"
	if id.find("potion") >= 0 or id.find("elixir") >= 0: return "item_potion"
	if id.find("ring") >= 0 or id.find("amulet") >= 0 or id.find("idol") >= 0: return "item_ring"
	if id.find("scroll") >= 0 or id.find("tome") >= 0: return "item_scroll"
	if id.find("sword") >= 0 or id.find("blade") >= 0 or id.find("axe") >= 0: return "item_sword"
	if id.find("shield") >= 0: return "item_shield"
	if id.find("torch") >= 0: return "prop_torch"
	return "item_gold"

func _mesh(name: String) -> ArrayMesh:
	if tile_meshes.has(name): return tile_meshes[name]
	var sc = _scene(name)
	var mi = _first_mesh(sc.instantiate()) if sc != null else null
	var m:ArrayMesh = mi.mesh if mi != null else null
	tile_meshes[name] = m
	return m

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D: return n
	for c in n.get_children():
		var r := _first_mesh(c)
		if r != null: return r
	return null

func _mkes() -> void:
	mm_floor = _mmki(_mesh("tile_floor"), floor_mat)
	mm_wall = _mmki(_mesh("tile_wall"), wall_mat)
	mm_floor_dim = _mmki(_mesh("tile_floor"), floor_dim_mat)
	mm_wall_dim = _mmki(_mesh("tile_wall"), wall_dim_mat)
	mm_wall_fade = _mmki(_mesh("tile_wall"), wall_fade_mat)
	mm_wall_fade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var route_mesh := SphereMesh.new()
	route_mesh.radius = 0.10
	route_mesh.height = 0.20
	route_mesh.radial_segments = 8
	route_mesh.rings = 4
	mm_route = _mmki(route_mesh, route_mat)
	mm_route.name = "RoutePreview"
	mm_route.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _mmki(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var m := MultiMeshInstance3D.new()
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if mesh != null:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 0
		m.multimesh = mm
	add_child(m)
	return m

func _fill(mmi: MultiMeshInstance3D, list: Array) -> void:
	if mmi.multimesh == null or mmi.multimesh.mesh == null: return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mmi.multimesh.mesh
	mm.instance_count = list.size()
	for i in range(list.size()):
		mm.set_instance_transform(i, list[i])
	mmi.multimesh = mm

func _fill_colored(mmi: MultiMeshInstance3D, transforms: Array, colors: Array) -> void:
	if mmi.multimesh == null or mmi.multimesh.mesh == null: return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mmi.multimesh.mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	mmi.multimesh = mm

## Reclassify walls from the current camera, not from a fixed grid direction.
## Occlusion amount is eased over frames so orbiting does not pop walls in/out.
func _update_wall_occlusion(delta: float, force := false) -> void:
	if cam == null or mm_wall == null or mm_wall_dim == null or mm_wall_fade == null: return
	var cam_pos := cam.global_position
	var look := _cam_look if _cam_look != Vector3.ZERO else _cam_target
	var hero := Vector2i(-999, -999)
	var south_wall := false
	if game != null:
		hero = game.player["pos"]
		var south := hero + Vector2i(0, 1)
		for entry in _wall_entries:
			if entry["p"] == south:
				south_wall = true
				break
	var vis:Array = []; var dim:Array = []
	var faded:Array = []; var colors:Array = []
	var k := 1.0 - exp(-10.0 * delta)
	for entry in _wall_entries:
		var p:Vector2i = entry["p"]
		var target := maxf(_wall_occlusion_strength(cam_pos, look, p),
			_hero_wall_strength(p, hero, south_wall))
		var old := float(_wall_fade.get(p, 0.0))
		var fade := target if force else lerpf(old, target, k)
		if fade <= 0.001:
			_wall_fade.erase(p)
			if bool(entry["visible"]): vis.append(entry["xf"])
			else: dim.append(entry["xf"])
		else:
			_wall_fade[p] = fade
			var alpha := _fade_alpha(fade)
			var rgb:Color = Color(1.0, 1.0, 1.0) if bool(entry["visible"]) else Color(0.42, 0.42, 0.50)
			faded.append(entry["xf"])
			colors.append(Color(rgb.r, rgb.g, rgb.b, alpha))
	_fill(mm_wall, vis)
	_fill(mm_wall_dim, dim)
	_fill_colored(mm_wall_fade, faded, colors)

func _fade_alpha(fade: float) -> float:
	# Keep nearby walls readable rather than nearly invisible, while still
	# letting the player see through them.
	return lerpf(1.0, 0.30, smoothstep(0.0, 1.0, fade))

## Walls touching the hero stay transparent. If the hero is against a south
## wall, its two horizontal neighbours fade too, so the whole three-block
## opening remains visible without moving the camera.
func _hero_wall_strength(p: Vector2i, hero: Vector2i, south_wall: bool) -> float:
	var d := p - hero
	if absi(d.x) + absi(d.y) == 1: return 1.0
	if south_wall:
		var south := hero + Vector2i(0, 1)
		if p == south or (p.y == south.y and absi(p.x - south.x) == 1): return 1.0
	return 0.0

## Exact box hits are fully occluding. A soft band around the sight line gives
## nearby walls a partial fade instead of a hard binary cutoff.
func _wall_occlusion_strength(a: Vector3, b: Vector3, p: Vector2i) -> float:
	var ctr := _p3(p) + Vector3(0.0, 0.5, 0.0)
	var h := Vector3(0.52, 0.6, 0.52)
	if _segment_box_entry(a, b, ctr, h) >= 0.0: return 1.0
	var d := b - a
	if d.length_squared() < 0.000001: return 0.0
	var u := clampf((ctr - a).dot(d) / d.length_squared(), 0.0, 1.0)
	var dist := ctr.distance_to(a.lerp(b, u))
	if dist >= 0.90: return 0.0
	return clampf((0.90 - dist) / 0.38, 0.0, 1.0) * 0.45

func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.86
	m.metallic_specular = 0.30
	return m

func _materials() -> void:
	floor_mat = _mat(Color.WHITE)
	wall_mat = _mat(Color.WHITE)
	floor_dim_mat = _mat(Color.WHITE)
	wall_dim_mat = _mat(Color.WHITE)
	wall_fade_mat = _mat(Color.WHITE)
	wall_fade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wall_fade_mat.vertex_color_use_as_albedo = true
	route_mat = _mat(Color(1.0, 0.78, 0.30, 0.78))
	route_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	route_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	route_mat.no_depth_test = true
	lava_mat = _mat(Color(0.95, 0.25, 0.06))
	lava_mat.roughness = 0.48
	lava_mat.emission_enabled = true
	lava_mat.emission = Color(1.0, 0.30, 0.06)
	lava_mat.emission_energy_multiplier = 1.25
	ice_mat = _mat(Color(0.62, 0.82, 1.0))
	ice_mat.roughness = 0.22
	ice_mat.metallic_specular = 0.65
	ice_mat.emission_enabled = true
	ice_mat.emission = Color(0.20, 0.35, 0.55)
	ice_mat.emission_energy_multiplier = 0.18

func _lights() -> void:
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-55, -35, 0)
	l.light_color = Color(0.82, 0.88, 1.0)
	l.light_energy = 0.45
	l.shadow_enabled = true
	add_child(l)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, 145, 0)
	fill.light_color = Color(0.45, 0.55, 0.85)
	fill.light_energy = 0.15
	fill.shadow_enabled = false
	add_child(fill)
	torch_light = OmniLight3D.new()
	torch_light.light_color = Color(1.0, 0.68, 0.36)
	torch_light.light_energy = 2.0
	torch_light.omni_range = 7.0
	torch_light.shadow_enabled = true
	add_child(torch_light)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.30, 0.34, 0.46)
	env.ambient_light_energy = 0.35
	env.fog_enabled = true
	env.fog_light_color = Color(0.07, 0.06, 0.11)
	env.fog_density = 0.012
	env.glow_enabled = true
	env.glow_intensity = 0.65
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_sky()
	cam = Camera3D.new()
	cam.fov = 60
	add_child(cam)

## A gradient dome far outside the dungeon: abyss below, a warm plum horizon
## and a near-black zenith above, so the void around the map reads as depth
## instead of flat black. Vertex colours, unshaded, unfogged.
func _sky() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 28
	var rings := 14
	var R := 130.0
	var cols := []
	for j in range(rings + 1):
		for i in range(seg):
			cols.append(_sky_col(float(j) / rings))
	for j in range(rings):
		for i in range(seg):
			var i2 := (i + 1) % seg
			var a := _sky_pt(i, j, seg, rings, R)
			var b := _sky_pt(i2, j, seg, rings, R)
			var c := _sky_pt(i2, j + 1, seg, rings, R)
			var d := _sky_pt(i, j + 1, seg, rings, R)
			var ca:Color = cols[j * seg + i]
			var cb:Color = cols[j * seg + i2]
			var cc:Color = cols[(j + 1) * seg + i2]
			var cd:Color = cols[(j + 1) * seg + i]
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cb); st.add_vertex(b)
			st.set_color(cc); st.add_vertex(c)
			st.set_color(ca); st.add_vertex(a)
			st.set_color(cc); st.add_vertex(c)
			st.set_color(cd); st.add_vertex(d)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _sky_pt(i: int, j: int, seg: int, rings: int, R: float) -> Vector3:
	var ang := TAU * float(i) / float(seg)
	var pol := PI * float(j) / float(rings)
	return Vector3(sin(pol) * sin(ang), cos(pol), sin(pol) * cos(ang)) * R

## t = 0 at the nadir, 1 at the zenith: dark abyss, plum horizon, black sky.
func _sky_col(t: float) -> Color:
	var bot := Color(0.015, 0.014, 0.035)
	var hor := Color(0.24, 0.16, 0.30)
	var top := Color(0.03, 0.03, 0.08)
	if t < 0.5: return bot.lerp(hor, t * 2.0)
	return hor.lerp(top, (t - 0.5) * 2.0)

# ------------------------------------------------------------- animation

## The lunge and fx signals live on the Game; keep them wired to this view
## even when a new run brings a new Game object.
func _wire(g) -> void:
	if _lunge_src != g:
		if is_instance_valid(_lunge_src) and _lunge_src.lunge.is_connected(_on_lunge):
			_lunge_src.lunge.disconnect(_on_lunge)
		_lunge_src = g
		g.lunge.connect(_on_lunge)
	if _fx_src != g:
		if is_instance_valid(_fx_src) and _fx_src.fx.is_connected(_on_fx):
			_fx_src.fx.disconnect(_on_fx)
		_fx_src = g
		g.fx.connect(_on_fx)

## A melee blow from `from` to `to`: the actor standing on `from` lunges.
func _on_lunge(from:Vector2i, to:Vector2i) -> void:
	var d := Vector3(float(to.x - from.x), 0.0, float(to.y - from.y))
	if d.length_squared() < 0.001: return
	for key in _actors.keys():
		if _actors[key]["gpos"] == from:
			_lunges[key] = d.normalized() * 0.18

## A wound ("-N" text) on an actor's cell: punch it.
func _on_fx(pos:Vector2i, text:String, color:Color) -> void:
	if not text.begins_with("-"): return
	for key in _actors.keys():
		if _actors[key]["gpos"] == pos:
			_hits[key] = float(Time.get_ticks_msec())

## One animated unit. Reuses the node while the key lives; a moved target
## starts a glide, a different model under the same key replaces the node.
func _actor(key:String, model:String, p3:Vector3, scl:float, rot:float, bar:=false) -> void:
	var now := float(Time.get_ticks_msec())
	if _actors.has(key) and str(_actors[key]["model"]) == model:
		var a:Dictionary = _actors[key]
		a["scl"] = scl
		a["dying"] = false
		a["gpos"] = Vector2i(int(p3.x), int(p3.z))
		if a["target"] != p3:
			if (a["target"] - p3).length() > 6.0:
				# a floor change or respawn: cut, don't glide across the map
				a["pos"] = p3; a["target"] = p3
				a["yaw"] = rot; a["ytarget"] = rot
			else:
				# just retarget: the per-frame smoothing carries on from
				# wherever the unit actually is, with no ease restart
				a["target"] = p3
		a["ytarget"] = rot
		return
	if _actors.has(key): _release(key)
	var sc = _scene(model)
	if sc == null: return
	var n:Node3D = sc.instantiate()
	_shadow(n)
	add_child(n)
	_actors[key] = {"node": n, "model": model, "scl": scl,
		"gpos": Vector2i(int(p3.x), int(p3.z)),
		"pos": p3, "target": p3, "yaw": rot, "ytarget": rot,
		"born": now, "phase": randf() * TAU,
		"dying": false, "die_t0": 0.0}
	if not bar: return
	# the overhead health bar (foes only): one mesh holding the dark plate and
	# the coloured fill, so the fill always draws over the plate no matter how
	# the transparent pass sorts separate objects; _set_bar rebuilds it,
	# _place_bar aims it each frame
	var mi := MeshInstance3D.new()
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.vertex_color_use_as_albedo = true
	bmat.no_depth_test = true
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = bmat
	mi.visible = false
	add_child(mi)
	_bars[key] = {"mi": mi, "y": _model_top(n) + 0.18, "w": 0.55, "ratio": 1.0}

## A camera-facing Label3D is parented to the actor, so it follows every glide
## and idle animation without a separate bookkeeping pass.
func _readout(key:String, text:String) -> void:
	if not _actors.has(key): return
	var a:Dictionary = _actors[key]
	var label:Label3D = a.get("readout", null)
	if label == null:
		if text == "": return
		var n:Node3D = a["node"]
		label = Label3D.new()
		label.font_size = 24
		label.pixel_size = 0.002
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.modulate = Color(1.0,0.85,0.35)
		label.position = Vector3(0.0, _model_top(n) + 0.35, 0.0)
		n.add_child(label)
		a["readout"] = label
	label.text = text
	label.visible = not bool(a.get("dying", false))

func _die(key:String) -> void:
	var a:Dictionary = _actors[key]
	a["dying"] = true
	a["die_t0"] = float(Time.get_ticks_msec())
	var label:Label3D = a.get("readout", null)
	if label != null: label.visible = false
	if _bars.has(key):
		(_bars[key]["mi"] as MeshInstance3D).visible = false

func _release(key:String) -> void:
	if _actors.has(key):
		(_actors[key]["node"] as Node3D).queue_free()
		_actors.erase(key)
	if _bars.has(key):
		(_bars[key]["mi"] as Node).queue_free()
		_bars.erase(key)
	_lunges.erase(key)
	_hits.erase(key)

## Recolour existing bars when the accessibility palette changes.
func refresh_accessibility() -> void:
	for key in _bars.keys():
		var b:Dictionary = _bars[key]
		var ratio := float(b["ratio"])
		b["ratio"] = -1.0
		_set_bar(key, ratio)

## Colour and fill a foe's bar; called from sync() with its hp fraction.
func _set_bar(key:String, ratio:float) -> void:
	if not _bars.has(key): return
	var b:Dictionary = _bars[key]
	ratio = clampf(ratio, 0.0, 1.0)
	if is_equal_approx(float(b["ratio"]), ratio): return
	b["ratio"] = ratio
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# the plate: full width, dark and slightly see-through
	_bar_quad(st, -0.5, 0.5, -0.07, 0.07, 0.0, Color(0.02, 0.02, 0.05, 0.85))
	# the fill: left-anchored, green above half, amber to a quarter, red below
	var fw := ratio
	if fw > 0.004:
		var col := Color(0.30, 0.85, 0.35)
		if ratio <= 0.5: col = Color(0.95, 0.62, 0.18)
		if ratio <= 0.25: col = Color(0.90, 0.22, 0.18)
		if high_contrast:
			col = Color(0.20, 0.60, 1.0) if ratio > 0.25 else Color(1.0, 0.65, 0.10)
		_bar_quad(st, -0.5, -0.5 + fw, -0.07, 0.07, 0.002, col)
	(b["mi"] as MeshInstance3D).mesh = st.commit()

func _bar_quad(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float,
		z: float, col: Color) -> void:
	for v in [Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y1, z),
			Vector3(x0, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z)]:
		st.set_color(col)
		st.add_vertex(v)

## Aim a foe's bar over its head, camera-aligned.
func _place_bar(key:String, pos:Vector3, scl:float) -> void:
	if not _bars.has(key): return
	var b:Dictionary = _bars[key]
	var mi := b["mi"] as MeshInstance3D
	mi.visible = true
	mi.position = pos + Vector3(0.0, float(b["y"]) * scl, 0.0)
	mi.basis = cam.global_transform.basis
	mi.scale = Vector3(float(b["w"]) * scl, scl, 1.0)

## The highest point of a freshly instantiated model, for the bar's height.
## The node sits at the origin when this runs, so world AABBs are its local
## ones; the node's own scale is applied to the bar later, per frame.
func _model_top(n: Node3D) -> float:
	var top := 0.0
	for c in n.find_children("*", "MeshInstance3D", false, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null: continue
		top = maxf(top, (mi.global_transform * mi.mesh.get_aabb()).end.y)
	return top if top > 0.1 else 1.0

## The idle style a model gets, read from its name.
func _idle_style(model:String) -> String:
	for fly in ["bat", "ghost", "wraith", "imp", "fairy", "fly", "mimic"]:
		if model.find(fly) >= 0: return "fly"
	if model.find("slime") >= 0: return "slime"
	if model.begins_with("boss_"): return "boss"
	return "walk"

func _animate_actors(delta: float) -> void:
	var now := float(Time.get_ticks_msec())
	var tsec := now / 1000.0
	# Exponential smoothing toward each unit's target: a new step or turn
	# only changes the target, never restarts an ease, so position and yaw
	# keep their velocity even when steps arrive faster than the glide.
	var k := 1.0 - exp(-12.0 * delta)
	for key in _actors.keys().duplicate():
		var a:Dictionary = _actors[key]
		var n:Node3D = a["node"]
		var scl:float = a["scl"]
		if reduced_motion:
			if bool(a["dying"]):
				_release(key)
				continue
			a["pos"] = a["target"]
			a["yaw"] = wrapf(float(a["ytarget"]), -PI, PI)
			n.position = a["pos"]
			n.rotation = Vector3(0.0, float(a["yaw"]), 0.0)
			n.scale = Vector3.ONE * scl
			if _bars.has(key): _place_bar(key, a["pos"], scl)
			continue
		# the slain flatten and sink, then go
		if bool(a["dying"]):
			var dk := clampf((now - float(a["die_t0"])) / 350.0, 0.0, 1.0)
			n.position = (a["pos"] as Vector3) + Vector3(0.0, -0.3 * dk * dk, 0.0)
			n.scale = Vector3(scl * (1.0 + 0.25 * dk), scl * (1.0 - 0.88 * dk), scl * (1.0 + 0.25 * dk))
			if dk >= 1.0: _release(key)
			continue
		var pos:Vector3 = (a["pos"] as Vector3).lerp(a["target"], k)
		a["pos"] = pos
		var ry := float(a["yaw"]) + wrapf(float(a["ytarget"]) - float(a["yaw"]), -PI, PI) * k
		a["yaw"] = wrapf(ry, -PI, PI)
		# a soft lift that fades as the step completes
		pos.y += 0.05 * clampf(pos.distance_to(a["target"]), 0.0, 1.0)
		var sv := Vector3.ONE
		var roll := 0.0
		match _idle_style(str(a["model"])):
			"fly":
				pos.y += 0.10 + sin(tsec * 3.0 + float(a["phase"])) * 0.05
				roll = sin(tsec * 2.1 + float(a["phase"])) * 0.08
			"slime":
				var sq := sin(tsec * 4.2 + float(a["phase"])) * 0.08
				sv = Vector3(1.0 + sq * 0.6, 1.0 - sq, 1.0 + sq * 0.6)
			"boss":
				sv = Vector3.ONE * (1.0 + sin(tsec * 1.8 + float(a["phase"])) * 0.02)
			_:
				pos.y += maxf(0.0, sin(tsec * 1.7 + float(a["phase"]))) * 0.02
		# a melee blow shoves the actor along its strike, then settles back
		if _lunges.has(key):
			var off:Vector3 = _lunges[key].move_toward(Vector3.ZERO, delta * 1.3)
			if off.length_squared() < 0.0001: _lunges.erase(key)
			else: _lunges[key] = off
			pos += off
		# a fresh wound punches the unit wider for a beat
		if _hits.has(key):
			var hk := 1.0 - (now - float(_hits[key])) / 160.0
			if hk <= 0.0: _hits.erase(key)
			else: sv *= 1.0 + 0.16 * hk
		n.position = pos
		n.rotation = Vector3(roll, ry, 0.0)
		n.scale = Vector3.ONE * scl * sv
		if _bars.has(key): _place_bar(key, pos, scl)

# ------------------------------------------------------------- camera + feel
func _desired_cam_pos(from: Vector3) -> Vector3:
	var off := Vector3(sin(_cam_yaw), 0.0, cos(_cam_yaw)) * (_cam_dist * 0.8)
	off.y = _cam_dist * _cam_tilt
	return from + off

func _aim_camera(pos: Vector3) -> void:
	cam.position = pos
	var look := _cam_look if _cam_look != Vector3.ZERO else _cam_target
	if pos.distance_squared_to(look) > 0.0001:
		cam.look_at(look, Vector3.UP)

func _update_cam() -> void:
	var from := _cam_look if _cam_look != Vector3.ZERO else _cam_target
	# Keep the requested orbit distance. Walls are faded instead of pulling the
	# camera closer when the hero is next to a wall.
	_aim_camera(_desired_cam_pos(from))

func _process(delta: float) -> void:
	if not visible or game == null: return
	# the torch gutters like a real flame
	var t := float(Time.get_ticks_msec()) / 1000.0
	torch_light.light_energy = 1.9 + sin(t * 11.0) * 0.18 + sin(t * 23.7) * 0.12
	_animate_actors(delta)
	# Carry the torch with the hero's animated position and facing. The light
	# stays behind the model, so its real shadow points in the direction the
	# hero is walking and turns smoothly with the model instead of staying put.
	if _actors.has("hero"):
		var ha:Dictionary = _actors["hero"]
		var hp:Vector3 = ha["pos"]
		var yaw:float = float(ha["yaw"])
		var forward := Vector3(sin(yaw), 0.0, cos(yaw))
		torch_light.position = hp + Vector3(0.0, 1.65, 0.0) - forward * 0.35
	# Glide toward the hero's tile while preserving the requested orbit distance.
	# Wall transparency handles occlusion without an automatic camera zoom.
	if _cam_look == Vector3.ZERO: _cam_look = _cam_target
	if reduced_motion:
		_cam_look = _cam_target
		_aim_camera(_desired_cam_pos(_cam_look))
	else:
		_cam_look = _cam_look.lerp(_cam_target, 1.0 - exp(-6.0 * delta))
		var want := _desired_cam_pos(_cam_look)
		var candidate := cam.position.lerp(want, 1.0 - exp(-6.0 * delta))
		_aim_camera(candidate)
	_update_wall_occlusion(delta, reduced_motion)

func _unhandled_input(event: InputEvent) -> void:
	if not visible or game == null: return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					var tile = pick_tile(event.position)
					if tile != null:
						select_tile(tile)
						get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				_cam_dist = clampf(_cam_dist - 1.0, 4.0, 18.0)
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				_cam_dist = clampf(_cam_dist + 1.0, 4.0, 18.0)
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				_dragging = event.pressed
				_drag_pos = event.position
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _dragging:
			_cam_yaw -= event.relative.x * 0.008
			_cam_tilt = clampf(_cam_tilt + event.relative.y * 0.004, 0.35, 1.6)
			get_viewport().set_input_as_handled()
			return
		var tile = pick_tile(event.position)
		if tile != null: preview_tile(tile)
		else: clear_route_preview()