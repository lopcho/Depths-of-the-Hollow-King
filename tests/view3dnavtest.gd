extends Node
## Focused headless checks for 3D picking, selection, routes, and camera geometry.
## Run: godot --headless res://tests/view3dnavtest.tscn
var fails := 0

class StubGame:
	extends RefCounted
	var w := 5
	var h := 5
	var player := {"pos": Vector2i(4, 4)}
	func inb(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h
	func explored_at(p: Vector2i) -> bool:
		return inb(p.x, p.y)
	func walkable(p: Vector2i) -> bool:
		return inb(p.x, p.y)
	func find_path(to: Vector2i) -> Array:
		if to == Vector2i(2, 2): return [Vector2i(1, 2), Vector2i(2, 2)]
		return []

func _ready() -> void:
	var g := StubGame.new()
	var v = load("res://scripts/view3d.gd").new()
	add_child(v)
	v.setup(g)
	v._cam_target = Vector3(1.0, 0.5, 1.0)
	v._cam_look = v._cam_target
	v._update_cam()
	v._actor("hero", "char_warrior", v._p3(Vector2i(1, 1)), 1.0, 0.0)
	v._readout("hero", "MELEE")
	_check(v._actors["hero"].get("readout", null) is Label3D, "3D intent readout label")
	_check(v._foe_readout({"intent":"ranged", "phase_index":1}) == "RANGED · FORM 2", "3D intent and phase text")
	await get_tree().process_frame

	var tile := Vector2i(1, 1)
	var screen:Vector2 = v.cam.unproject_position(v._p3(tile))
	var picked = v.pick_tile(screen)
	_check(picked != null and picked == tile, "screen-to-tile round trip")

	var signal_tiles:Array = []
	var callback_tiles:Array = []
	v.tile_selected.connect(func(t): signal_tiles.append(t))
	v.set_tile_selected_callback(func(t): callback_tiles.append(t))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = screen
	v._unhandled_input(click)
	_check(signal_tiles.size() == 1 and signal_tiles[0] == tile, "tile_selected signal")
	_check(callback_tiles.size() == 1 and callback_tiles[0] == tile, "tile selection callback")
	v.set_tile_selected_callback(Callable())

	var route:Array = []
	var goal := Vector2i(-999, -999)
	for y in range(g.h):
		for x in range(g.w):
			if not route.is_empty(): break
			var candidate := Vector2i(x, y)
			if not g.explored_at(candidate) or not g.walkable(candidate): continue
			var pth:Array = g.find_path(candidate)
			if not pth.is_empty():
				route = pth
				goal = candidate
		if not route.is_empty(): break
	_check(not route.is_empty(), "reachable route fixture")
	if not route.is_empty():
		v.preview_tile(goal)
		_check(v.mm_route.multimesh.instance_count == route.size(), "route marker count")
		var first:Vector2i = route[0]
		_check(v._route_preview.size() == route.size() and v._route_preview[0] == first, "route marker tile")
		v.clear_route_preview()
		_check(v.mm_route.multimesh.instance_count == 0, "route marker clearing")

	_test_camera(v)
	_test_occlusion(v)
	_test_south_wall_fade(v)
	_test_controls(v)
	_check(v._actors.has("hero"), "hero actor retained")
	_check(_shadow_count(v._actors["hero"]["node"]) > 0, "actor shadows retained")

	# Restore the camera after the synthetic geometry checks.
	v._snapped = false
	v._cam_look = v._cam_target
	v._update_cam()
	await get_tree().process_frame
	print("=== VIEW3DNAV DONE meshes=%d fails=%d ===" % [_count(v, 0), fails])
	v.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if fails == 0 else 1)

func _check(ok: bool, label: String) -> void:
	if ok: return
	fails += 1
	push_error("VIEW3DNAV: " + label)

func _test_camera(v) -> void:
	var from := Vector3(0.0, 0.5, -2.0)
	var to := Vector3(0.0, 0.5, 2.0)
	var ctr := Vector3(0.0, 0.5, 0.0)
	var h := Vector3(0.52, 0.6, 0.52)
	var entry:float = v._segment_box_entry(from, to, ctr, h)
	if absf(entry - 0.37) >= 0.0001:
		fails += 1; push_error("VIEW3DNAV: analytic box entry")
	# A wall between the hero and the camera must not pull the camera closer.
	# The separate occlusion test below checks the transparency that replaces it.
	var old_entries:Array = v._wall_entries
	var old_look:Vector3 = v._cam_look
	var old_target:Vector3 = v._cam_target
	var old_cam_pos:Vector3 = v.cam.position
	var old_yaw:float = v._cam_yaw
	var old_dist:float = v._cam_dist
	var old_tilt:float = v._cam_tilt
	v._wall_entries = [{"p":Vector2i(0, 0), "xf":Transform3D(Basis(), v._p3(Vector2i(0, 0))), "visible":true}]
	v._cam_look = from
	v._cam_target = from
	v._cam_yaw = 0.0
	v._cam_dist = 4.0
	v._cam_tilt = 0.5
	v._update_cam()
	var expected:Vector3 = v._desired_cam_pos(from)
	if v.cam.position.distance_to(expected) > 0.0001:
		fails += 1; push_error("VIEW3DNAV: south wall triggered automatic camera zoom")
	v._wall_entries = old_entries
	v._cam_look = old_look
	v._cam_target = old_target
	v.cam.position = old_cam_pos
	v._cam_yaw = old_yaw
	v._cam_dist = old_dist
	v._cam_tilt = old_tilt

func _test_occlusion(v) -> void:
	var hero := Vector3(0.0, 0.5, 0.0)
	var wall := Vector2i(0, 1)
	var old_entries:Array = v._wall_entries
	var old_fade:Dictionary = v._wall_fade.duplicate()
	var old_look:Vector3 = v._cam_look
	var old_target:Vector3 = v._cam_target
	var old_cam:Vector3 = v.cam.position
	v._wall_entries = [{"p": wall, "xf": Transform3D(Basis(), v._p3(wall)), "visible": true}]
	v._wall_fade.clear()
	v._cam_look = hero
	v._cam_target = hero
	v.cam.position = hero + Vector3(0.0, 0.0, 2.0)
	v._update_wall_occlusion(0.0, true)
	if v.mm_wall_fade.multimesh.instance_count != 1:
		fails += 1; push_error("VIEW3DNAV: occluding wall was not faded")
	if v.mm_wall.multimesh.instance_count != 0:
		fails += 1; push_error("VIEW3DNAV: occluding wall remained opaque")
	_check(is_equal_approx(float(v._fade_alpha(1.0)), 0.30), "fade alpha is numeric")
	_check(float(v._wall_fade.get(wall, 0.0)) == 1.0, "occluding wall fade amount")
	# Moving the camera away must ease the wall back to opaque, not pop it.
	v.cam.position = hero + Vector3(0.0, 0.0, -2.0)
	v._update_wall_occlusion(0.1, false)
	var mid := float(v._wall_fade.get(wall, 0.0))
	if not (mid > 0.0 and mid < 1.0):
		fails += 1; push_error("VIEW3DNAV: fade did not ease")
	v._update_wall_occlusion(1.0, false)
	if v.mm_wall.multimesh.instance_count != 1 or v.mm_wall_fade.multimesh.instance_count != 0:
		fails += 1; push_error("VIEW3DNAV: wall did not return to opaque")
	v._wall_entries = old_entries
	v._wall_fade = old_fade
	v._cam_look = old_look
	v._cam_target = old_target
	v.cam.position = old_cam
	v._update_wall_occlusion(0.0, true)

func _test_south_wall_fade(v) -> void:
	var old_player:Vector2i = v.game.player["pos"]
	var old_entries:Array = v._wall_entries
	var old_fade:Dictionary = v._wall_fade.duplicate()
	var old_look:Vector3 = v._cam_look
	var old_target:Vector3 = v._cam_target
	var old_cam:Vector3 = v.cam.position
	v.game.player["pos"] = Vector2i(0, 0)
	var cells:Array = [Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(2, 2)]
	v._wall_entries = []
	for p in cells:
		v._wall_entries.append({"p":p, "xf":Transform3D(Basis(), v._p3(p)), "visible":true})
	v._wall_fade.clear()
	var hero := Vector3(0.0, 0.5, 0.0)
	v._cam_look = hero
	v._cam_target = hero
	v.cam.position = hero + Vector3(0.0, 0.0, -2.0)
	v._update_wall_occlusion(0.0, true)
	if v.mm_wall_fade.multimesh.instance_count != 3:
		fails += 1; push_error("VIEW3DNAV: south wall and its left/right neighbours were not faded")
	for p in [Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1)]:
		_check(float(v._wall_fade.get(p, 0.0)) == 1.0, "three-wall fade amount")
	_check(float(v._wall_fade.get(Vector2i(2, 2), 0.0)) == 0.0, "unrelated wall stayed opaque")
	v.game.player["pos"] = old_player
	v._wall_entries = old_entries
	v._wall_fade = old_fade
	v._cam_look = old_look
	v._cam_target = old_target
	v.cam.position = old_cam
	v._update_wall_occlusion(0.0, true)

func _test_controls(v) -> void:
	var old_yaw:float = v._cam_yaw
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(12.0, 4.0)
	v._dragging = true
	v._unhandled_input(motion)
	v._dragging = false
	if absf(v._cam_yaw - old_yaw) < 0.001:
		fails += 1; push_error("VIEW3DNAV: right-drag orbit")
	var old_dist:float = v._cam_dist
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	v._unhandled_input(wheel)
	if not is_equal_approx(v._cam_dist, old_dist - 1.0):
		fails += 1; push_error("VIEW3DNAV: wheel zoom")

func _count(n: Node, c: int) -> int:
	var t := c
	if n is MeshInstance3D or n is MultiMeshInstance3D: t += 1
	for ch in n.get_children(): t = _count(ch, t)
	return t

func _shadow_count(n: Node) -> int:
	var c := 0
	if n is GeometryInstance3D and (n as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
		c = 1
	for ch in n.get_children(): c += _shadow_count(ch)
	return c
