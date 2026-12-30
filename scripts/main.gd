extends Node2D
## View + input controller. Owns the Game (logic) and draws everything.

const SCALE := 3
const TS := 16 * SCALE          # 48 px per tile on screen
const VW := 1536                # design resolution; must match project.godot
const VH := 960

var game := Game.new()

# textures
var tile_tex: Texture2D
var stairs_tex: Texture2D
var stairs_up_tex: Texture2D
var spr := {}                   # sprite name -> Texture2D
var vignette_tex: GradientTexture2D
var vignette_red: GradientTexture2D
var vred: TextureRect         # the low-health red vignette (UI layer)
var dying := {}               # vid -> fading corpse of a just-slain foe
var hover_tile := Vector2i(-999, -999)
var view3d: Node3D            # the optional 3D mirror (F3); null until first toggle
var view3d_on := false
var path_preview: Array = []   # the faint route to the hovered tile
var hitstop := 0.0            # real-time seconds of freeze left on a crit
var ghosts := {}                # vid/"h" -> lagging hp fraction (the pale trail)
var select_title: Label
var ui_theme: Theme
var font_small: Font
var font_big: Font

# view state
var popups := []                # {pos:Vector2, text:String, color:Color, life:float}
var running := false            # a run is in progress
var inv_open := false
var help_open := false
var pause_open := false
var ended := false              # death/win overlay shown
var _meta_run_counted := false  # meta.json already tallied for this run
var shake := 0.0
# view animation state — cosmetic only; the game logic never reads these
var foe_vis := {}             # vid -> visual position, in tiles
var ply_vis := Vector2.ZERO
var hlr_vis := Vector2.ZERO
var hlr2_vis := Vector2.ZERO
var vis_ready := false
var lunges := {}              # "p" or vid -> pixel offset that decays
var parts := []               # particles: {pos, vel, life, col, size}
var cam_cur := Vector2.ZERO
var cam_ready := false
var hflash := {}             # vid -> white hurt-flash strength, decays
var banner: Label            # the big floor banner (bosses, milestones)
var tip: PanelContainer      # the hover tooltip for items and wares
var tip_label: Label
var wipe: ColorRect         # the black fade between floors
var last_depth := 1

# ui nodes
var hud: Control
var hp_bar: ProgressBar
var mp_bar: ProgressBar
var xp_bar: ProgressBar
var info_label: Label
var status_label: RichTextLabel
var log_label: RichTextLabel
var inv_panel: PanelContainer
var inv_list: VBoxContainer
var shop_panel: PanelContainer
var shop_list: VBoxContainer
var shop_gold: Label
var ability_btn: Button
var ability_icon1: Control
var ability_icon2: Control
var ability_icon3: Control
var ability2_btn: Button
var ability3_btn: Button
var touch_on := false
var _touch_ui: Control = null
# accessibility options, persisted in user://ui_settings.json
const UI_SETTINGS_PATH := "user://ui_settings.json"
var shake_on := true
var cb_palette := false
var access = null                 # validated text/contrast/motion/key bindings
var text_scale := 1.0
var high_contrast := false
var reduced_motion := false
var onboarding_open := false
const REMAP_ACTIONS := ["move_up", "move_down", "move_left", "move_right",
	"move_up_left", "move_up_right", "move_down_left", "move_down_right",
	"wait", "ability", "ability2", "ability3", "interact", "inventory",
	"help", "pause", "view3d", "fullscreen"]
var remap_action := ""
var _remap_ui: Control = null
var _remap_status: Label = null
var targeting_label: Label
var hint_label: Label
var select_panel: Control
var overlay: Control
var ui_layer: CanvasLayer
var mini: Control
var flash: ColorRect
var achv_toast: Label
var achv_toast_t := 0.0
var _achv_cache := {}    # achievement id -> true, synced from meta.json

# ui state
var shop_open := false

# minimap inner class
class MiniMap extends Control:
	var g = null
	func _draw():
		if g == null or g.dungeon.is_empty(): return
		var s := 3
		for y in range(g.h):
			for x in range(g.w):
				var p := Vector2i(x,y)
				if not g.explored_at(p): continue
				var i:int = y*g.w + x
				var c := Color(0.10,0.10,0.14)
				if g.type_arr[i] == DB.T.FLOOR: c = Color(0.42,0.44,0.52)
				elif g.type_arr[i] == DB.T.LAVA: c = Color(0.85,0.38,0.1)
				elif g.type_arr[i] == DB.T.ICE: c = Color(0.55,0.78,0.98)
				draw_rect(Rect2(x*s, y*s, s, s), c)
		var st:Vector2i = g.dungeon["stairs"]
		if g.explored_at(st):
			draw_rect(Rect2(st.x*s, st.y*s, s, s), Color(1.0,0.85,0.2))
		for e in g.enemies:
			if e["alive"] == false: continue
			var is_boss := bool(e.get("boss", false))
			if not g.sees(e["pos"]) and not is_boss: continue
			var bc := Color(1.0,0.3,0.3) if is_boss else Color(0.9,0.5,0.4)
			if is_boss and not g.sees(e["pos"]):
				var pulse := 0.45 + 0.45*sin(float(Time.get_ticks_msec())/280.0)
				bc = Color(bc.r, bc.g, bc.b, pulse)
			draw_rect(Rect2(e["pos"].x*s, e["pos"].y*s, s, s), bc)
		# a wandering merchant's voice carries: pin their stall in violet
		if not g.merchant.is_empty():
			var mp:Vector2i = g.merchant["pos"]
			draw_rect(Rect2(mp.x*s, mp.y*s, s, s), Color(0.8,0.5,1.0))
		var pp:Vector2i = g.player["pos"]
		draw_rect(Rect2(pp.x*s-1, pp.y*s-1, s+2, s+2), Color(0.3,1.0,0.4))

func _ready():
	randomize()
	access = load("res://scripts/accessibility.gd").new()
	_load_ui_settings()
	_restore_window()
	_load_textures()
	_build_ui()
	_refresh_accessibility()
	game.changed.connect(_on_game_changed)
	game.fx.connect(_on_fx)
	game.lunge.connect(_on_lunge)
	_show_select()

## Accessibility options: screen shake and a colorblind-safe palette
## (blue foe bars, orange companion bars instead of red/green).
## The window comes back where you left it, within reason.
func _restore_window():
	var wnd := get_window()
	if wnd == null: return
	var cfg := _load_ui_settings_raw()
	var pos = cfg.get("win_pos", null)
	var size = cfg.get("win_size", null)
	if pos != null and size != null and typeof(pos) == TYPE_ARRAY and typeof(size) == TYPE_ARRAY and pos.size() == 2 and size.size() == 2:
		var p := Vector2i(int(pos[0]), int(pos[1]))
		var sz := Vector2i(int(size[0]), int(size[1]))
		var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
		if sz.x >= 640 and sz.y >= 400 and p.x >= -screen.x and p.y >= 0 and p.x < screen.x and p.y < screen.y:
			# a window saved on a larger monitor must not overhang this one
			sz.x = mini(sz.x, screen.x - 40)
			sz.y = mini(sz.y, screen.y - 70)
			wnd.position = p
			wnd.size = sz
	wnd.close_requested.connect(_remember_window)
	wnd.focus_exited.connect(_on_focus_out)

## Alt-tabbing mid-run pauses: no enemy turns and no music while away.
func _on_focus_out():
	if running and not ended and not pause_open \
			and not shop_open and int(game.perk_queue) == 0:
			pause_open = true
			_set_pause_ui(true)

func _remember_window():
	var wnd := get_window()
	if wnd == null or wnd.mode != DisplayServer.WINDOW_MODE_WINDOWED: return
	var cfg := _load_ui_settings_raw()
	cfg["win_pos"] = [wnd.position.x, wnd.position.y]
	cfg["win_size"] = [wnd.size.x, wnd.size.y]
	var f := FileAccess.open(UI_SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(cfg))
		f.close()

func _load_ui_settings():
	if not FileAccess.file_exists(UI_SETTINGS_PATH): return
	var f := FileAccess.open(UI_SETTINGS_PATH, FileAccess.READ)
	if f == null: return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY: return
	shake_on = bool(data.get("shake", true))
	cb_palette = bool(data.get("cb", false))
	access.load_data(data)
	text_scale = float(access.text_scale)
	high_contrast = bool(access.high_contrast)
	reduced_motion = bool(access.reduced_motion)

func _save_ui_settings():
	var cfg := _load_ui_settings_raw()
	cfg["shake"] = shake_on
	cfg["cb"] = cb_palette
	var saved:Dictionary = access.snapshot()
	for key in saved.keys(): cfg[key] = saved[key]
	var f := FileAccess.open(UI_SETTINGS_PATH, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(cfg))
	f.close()

func _load_ui_settings_raw() -> Dictionary:
	if not FileAccess.file_exists(UI_SETTINGS_PATH): return {}
	var f := FileAccess.open(UI_SETTINGS_PATH, FileAccess.READ)
	if f == null: return {}
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	return data if typeof(data) == TYPE_DICTIONARY else {}

func _load_textures():
	tile_tex = load("res://assets/tiles/tiny_dungeon.png")
	stairs_tex = load("res://assets/tiles/stairs_down.png")
	stairs_up_tex = load("res://assets/tiles/stairs_up.png")
	font_small = load("res://assets/fonts/PressStart2P-Regular.ttf")
	font_big = load("res://assets/fonts/VT323-Regular.ttf")
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.42, 0.76, 1.0])
	gr.colors = PackedColorArray([Color(0,0,0,0), Color(0.02,0.03,0.06,0.12), Color(0,0,0,0.52)])
	vignette_tex = GradientTexture2D.new()
	vignette_tex.gradient = gr
	vignette_tex.fill = GradientTexture2D.FILL_RADIAL
	vignette_tex.fill_from = Vector2(0.5,0.5)
	vignette_tex.fill_to = Vector2(0.5,0.04)
	vignette_tex.width = 384
	vignette_tex.height = 240
	var gr2 := Gradient.new()
	gr2.offsets = PackedFloat32Array([0.45, 0.78, 1.0])
	gr2.colors = PackedColorArray([Color(0.5,0,0,0), Color(0.55,0.02,0.02,0.12), Color(0.6,0.02,0.02,0.55)])
	vignette_red = GradientTexture2D.new()
	vignette_red.gradient = gr2
	vignette_red.fill = GradientTexture2D.FILL_RADIAL
	vignette_red.fill_from = Vector2(0.5,0.5)
	vignette_red.fill_to = Vector2(0.5,0.04)
	vignette_red.width = 384
	vignette_red.height = 240
	for f in DirAccess.get_files_at("res://assets/sprites"):
		if not f.ends_with(".png"): continue
		var name := f.get_basename()
		spr[name] = load("res://assets/sprites/" + f)

## Give the outer vignette a subtle biome cast without washing out the tiles.
func _update_biome_vignette() -> void:
	if vignette_tex == null or game == null: return
	var bt:Color = game.biome.get("tint", Color.WHITE)
	var edge := Color(bt.r * 0.10, bt.g * 0.10, bt.b * 0.12, 0.50)
	vignette_tex.gradient.colors = PackedColorArray([
		Color(0,0,0,0), Color(edge.r, edge.g, edge.b, 0.10), edge])

# ---------------------------------------------------------------- UI build
func _build_ui():
	# screen flash (damage)
	flash = ColorRect.new()
	flash.color = Color(1,0,0,0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.size = Vector2(VW, VH)

	var layer := CanvasLayer.new()
	ui_layer = layer
	add_child(layer)
	ui_theme = _make_ui_theme()
	layer.add_child(flash)

	# the floor-change fade
	banner = _label("", font_small, 26, Color(0.95,0.85,0.5))
	banner.name = "Banner"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.position = Vector2(0, VH*0.30)
	banner.size = Vector2(VW, 40)
	banner.visible = false
	layer.add_child(banner)

	wipe = ColorRect.new()
	wipe.color = Color(0,0,0,0)
	wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wipe.size = Vector2(VW, VH)
	layer.add_child(wipe)

	# the low-health red vignette rides in the UI layer
	vred = TextureRect.new()
	vred.texture = vignette_red
	vred.size = Vector2(VW, VH)
	vred.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vred.stretch_mode = TextureRect.STRETCH_SCALE
	vred.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vred.visible = false
	layer.add_child(vred)

	# achievement toast
	achv_toast = _label("", font_small, 12, Color(1.0,0.85,0.4))
	achv_toast.name = "AchvToast"
	achv_toast.position = Vector2((VW - 600)/2, VH - 52)
	achv_toast.size = Vector2(600, 28)
	achv_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	achv_toast.visible = false
	achv_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(achv_toast)

	# the hover tooltip: what a thing does, beside the panel you hover in
	tip = PanelContainer.new()
	tip.visible = false
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.custom_minimum_size = Vector2(300, 0)
	tip_label = _label("", font_big, 15, Color(0.85,0.85,0.92))
	tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_label.custom_minimum_size = Vector2(276, 0)
	tip.add_child(tip_label)
	layer.add_child(tip)

	# minimap
	mini = MiniMap.new()
	mini.g = game
	mini.position = Vector2(VW - 46*3 - 12, 12)
	mini.size = Vector2(46*3, 32*3)
	mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(mini)

	# HUD top-left
	hud = PanelContainer.new()
	hud.position = Vector2(12, 12)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	hud.add_child(hv)
	info_label = _label("", font_small, 10)
	hv.add_child(info_label)
	hp_bar = _bar(Color(0.85,0.25,0.25), 220, 16)
	hv.add_child(hp_bar)
	mp_bar = _bar(Color(0.3,0.45,0.9), 220, 10)
	hv.add_child(mp_bar)
	xp_bar = _bar(Color(0.85,0.75,0.25), 220, 6)
	hv.add_child(xp_bar)
	status_label = RichTextLabel.new()
	status_label.custom_minimum_size = Vector2(240, 20)
	status_label.bbcode_enabled = true
	status_label.scroll_active = false
	status_label.add_theme_font_override("normal_font", font_small)
	status_label.add_theme_font_size_override("normal_font_size", 9)
	hv.add_child(status_label)
	layer.add_child(hud)

	# message log bottom-left
	log_label = RichTextLabel.new()
	log_label.position = Vector2(12, VH - 150)
	log_label.size = Vector2(560, 138)
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.add_theme_font_override("normal_font", font_big)
	log_label.add_theme_font_size_override("normal_font_size", 20)
	log_label.add_theme_color_override("default_color", Color(0.85,0.85,0.9))
	layer.add_child(log_label)

	# ability button bottom-right, second ability beside it
	ability_btn = Button.new()
	ability_btn.position = Vector2(VW - 250, VH - 64)
	ability_btn.size = Vector2(238, 48)
	ability_btn.add_theme_font_override("font", font_small)
	ability_btn.add_theme_font_size_override("font_size", 10)
	ability_btn.pressed.connect(_on_ability_pressed)
	layer.add_child(ability_btn)
	ability2_btn = Button.new()
	ability2_btn.position = Vector2(VW - 250 - 258, VH - 64)
	ability2_btn.size = Vector2(250, 48)
	ability2_btn.add_theme_font_override("font", font_small)
	ability2_btn.add_theme_font_size_override("font_size", 9)
	ability2_btn.pressed.connect(_on_ability2_pressed)
	layer.add_child(ability2_btn)
	ability3_btn = Button.new()
	ability3_btn.position = Vector2(VW - 252, VH - 118)
	ability3_btn.size = Vector2(240, 40)
	ability3_btn.add_theme_font_override("font", font_small)
	ability3_btn.add_theme_font_size_override("font_size", 9)
	ability3_btn.pressed.connect(_on_ability3_pressed)
	layer.add_child(ability3_btn)
	# a vector glyph at the left of each ability button, and a hover tooltip
	# that says what the ability does, what it costs and where the wait is
	ability_icon1 = _mk_ability_icon(ability_btn)
	ability_icon2 = _mk_ability_icon(ability2_btn)
	ability_icon3 = _mk_ability_icon(ability3_btn)
	ability_btn.mouse_entered.connect(func(): _show_tip_above(_ability_tip(game.ability_key(), 0), ability_btn))
	ability_btn.mouse_exited.connect(_hide_tip)
	ability2_btn.mouse_entered.connect(func(): _show_tip_above(_ability_tip(game.ability2_key(), 1), ability2_btn))
	ability2_btn.mouse_exited.connect(_hide_tip)
	ability3_btn.mouse_entered.connect(func(): _show_tip_above(_ability_tip(game.ability3_key(), 2), ability3_btn))
	ability3_btn.mouse_exited.connect(_hide_tip)

	# touch controls (shown when a touchscreen is available)
	touch_on = DisplayServer.is_touchscreen_available()
	_build_touch_ui()

	# targeting banner
	targeting_label = _label("", font_small, 12)
	targeting_label.position = Vector2((VW - 600)/2, 90)
	targeting_label.size = Vector2(600, 24)
	targeting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	targeting_label.visible = false
	layer.add_child(targeting_label)

	# inventory panel (right)
	inv_panel = PanelContainer.new()
	inv_panel.position = Vector2(VW - 348, 120)
	inv_panel.size = Vector2(336, 480)
	inv_panel.visible = false
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 6)
	inv_panel.add_child(iv)
	var inv_title := _label("INVENTORY  (I to close)", font_small, 10)
	iv.add_child(inv_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iv.add_child(scroll)
	inv_list = VBoxContainer.new()
	inv_list.add_theme_constant_override("separation", 4)
	scroll.add_child(inv_list)
	layer.add_child(inv_panel)

	# shop panel (right, mirrors inventory)
	shop_panel = PanelContainer.new()
	shop_panel.position = Vector2(VW - 432, 100)
	shop_panel.size = Vector2(420, 560)
	shop_panel.visible = false
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	shop_panel.add_child(sv)
	var shop_title := _label("MERCHANT  (F to close)", font_small, 10)
	sv.add_child(shop_title)
	shop_gold = _label("", font_small, 9)
	shop_gold.add_theme_color_override("font_color", Color(0.95,0.85,0.35))
	sv.add_child(shop_gold)
	var sscroll := ScrollContainer.new()
	sscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(sscroll)
	shop_list = VBoxContainer.new()
	shop_list.add_theme_constant_override("separation", 4)
	sscroll.add_child(shop_list)
	layer.add_child(shop_panel)

	# interaction hint (bottom-center)
	hint_label = _label("", font_small, 11)
	hint_label.position = Vector2((VW - 600)/2, VH - 96)
	hint_label.size = Vector2(600, 24)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_color_override("font_color", Color(0.95,0.85,0.4))
	hint_label.visible = false
	layer.add_child(hint_label)

	# class select
	_build_select(layer)

	# end-of-run overlay
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0,0,0,0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(dim)
	var ov := VBoxContainer.new()
	ov.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ov.position = Vector2((VW - 560)/2, 230)
	ov.custom_minimum_size = Vector2(560, 0)
	overlay.add_child(ov)
	var ov_title := _label("", font_small, 30)
	ov_title.name = "Title"
	ov_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(ov_title)
	var ov_stats := _label("", font_small, 11)
	ov_stats.name = "Stats"
	ov_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(ov_stats)
	var again := Button.new()
	again.text = "NEW RUN"
	again.add_theme_font_override("font", font_small)
	again.add_theme_font_size_override("font_size", 14)
	again.custom_minimum_size = Vector2(220, 52)
	again.pressed.connect(func(): get_tree().reload_current_scene())
	ov.add_child(again)
	var ngb := Button.new()
	ngb.name = "NgBtn"
	ngb.text = "CONTINUE — NEW GAME+"
	ngb.add_theme_font_override("font", font_small)
	ngb.add_theme_font_size_override("font_size", 14)
	ngb.custom_minimum_size = Vector2(220, 52)
	ngb.visible = false
	ngb.pressed.connect(_on_ng_continue)
	ov.add_child(ngb)
	layer.add_child(overlay)
	_apply_theme(layer)
	_apply_theme(self)

## Window.theme is not consulted for Control lookups in 4.8, so the shared
## theme is pinned onto every top-level Control; children inherit it.
func _apply_theme(node: Node):
	for c in node.get_children():
		if c is Control and (c as Control).theme == null:
			(c as Control).theme = ui_theme
		_apply_theme(c)

## One look for every button and panel: dark slate, violet trim, soft corners.
func _make_ui_theme() -> Theme:
	var t := Theme.new()
	var nb := StyleBoxFlat.new()
	nb.bg_color = Color(0.13,0.13,0.19)
	nb.border_color = Color.WHITE if high_contrast else Color(0.42,0.36,0.58)
	nb.set_border_width_all(1)
	nb.set_corner_radius_all(3)
	nb.content_margin_left = 10.0; nb.content_margin_right = 10.0
	nb.content_margin_top = 5.0; nb.content_margin_bottom = 5.0
	var hb := nb.duplicate()
	hb.bg_color = Color(0.21,0.20,00.30)
	hb.border_color = Color(0.62,0.54,0.82)
	var pb := nb.duplicate()
	pb.bg_color = Color(0.09,0.09,0.13)
	var db := nb.duplicate()
	db.bg_color = Color(0.10,0.10,0.13)
	db.border_color = Color(0.24,0.24,0.30)
	t.set_stylebox("normal", "Button", nb)
	t.set_stylebox("hover", "Button", hb)
	t.set_stylebox("pressed", "Button", pb)
	t.set_stylebox("disabled", "Button", db)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var pn := StyleBoxFlat.new()
	pn.bg_color = Color(0.07,0.07,0.11, 0.96)
	pn.border_color = Color.WHITE if high_contrast else Color(0.42,0.36,0.58)
	pn.set_border_width_all(1)
	pn.set_corner_radius_all(4)
	pn.content_margin_left = 10.0; pn.content_margin_right = 10.0
	pn.content_margin_top = 8.0; pn.content_margin_bottom = 8.0
	t.set_stylebox("panel", "PanelContainer", pn)
	t.set_stylebox("panel", "Panel", pn)
	return t

## A panel sliding into view.
func _fade_in(c: Control):
	if reduced_motion:
		c.modulate.a = 1.0
		return
	c.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(c, "modulate:a", 1.0, 0.16)

func _scaled_size(size:int) -> int:
	return maxi(1, int(round(float(size) * text_scale)))

func _label(txt:String, f:Font, size:int, col:Color=Color(0.9,0.9,0.95)) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", f)
	l.set_meta("base_font_size", size)
	l.add_theme_font_size_override("font_size", _scaled_size(size))
	l.add_theme_color_override("font_color", Color.WHITE if high_contrast else col)
	return l

func _binding_label(action:String) -> String:
	var names := []
	for key in access.bindings.get(action, []):
		names.append(OS.get_keycode_string(int(key)))
	return " / ".join(names) if not names.is_empty() else action

## Apply settings to existing controls without compounding font scaling.
func _refresh_accessibility():
	ui_theme = _make_ui_theme()
	_accessibility_tree(self)
	if view3d != null:
		view3d.reduced_motion = reduced_motion
		view3d.high_contrast = high_contrast
		view3d.refresh_accessibility()
	queue_redraw()

func _accessibility_tree(node:Node):
	if node is Control:
		var c := node as Control
		c.theme = ui_theme
		if not c.has_meta("base_font_size"):
			var base := c.get_theme_font_size("font_size")
			if base > 0: c.set_meta("base_font_size", base)
		if c.has_meta("base_font_size"):
			c.add_theme_font_size_override("font_size", _scaled_size(int(c.get_meta("base_font_size"))))
	for child in node.get_children(): _accessibility_tree(child)

func _close_help():
	help_open = false
	_set_help_ui(false)
	if onboarding_open:
		onboarding_open = false
		var mh := _load_meta()
		mh["hint_seen"] = true
		_save_meta(mh)

func _maybe_onboarding():
	if bool(_load_meta().get("hint_seen", false)): return
	# Onboarding is a non-modal hint: opening a full-screen help panel here
	# would unexpectedly freeze every new run before the player moves.
	_toast("Move with arrows/WASD · F interact · H help")
	var mh := _load_meta()
	mh["hint_seen"] = true
	_save_meta(mh)
	onboarding_open = false

func _bar(color:Color, w:int, h:int) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(w, h)
	b.show_percentage = false
	if high_contrast: color = color.lerp(Color.WHITE, 0.35)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08,0.08,0.12)
	bg.border_color = Color.WHITE if high_contrast else Color(0.3,0.3,0.38)
	bg.set_border_width_all(1)
	b.add_theme_stylebox_override("background", bg)
	var fg := StyleBoxFlat.new()
	fg.bg_color = color
	b.add_theme_stylebox_override("fill", fg)
	return b

func _build_select(layer:CanvasLayer):
	select_panel = Control.new()
	select_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05,0.05,0.09)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_panel.add_child(bg)
	# motes of dust drifting up through the dark
	var dimg := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	dimg.fill(Color.WHITE)
	var dtex := ImageTexture.create_from_image(dimg)
	var dust := CPUParticles2D.new()
	dust.texture = dtex
	dust.amount = 46
	dust.lifetime = 7.0
	dust.preprocess = 7.0
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	dust.emission_rect_extents = Vector2(VW/2.0, VH/2.0)
	dust.direction = Vector2(0, -1)
	dust.spread = 14.0
	dust.gravity = Vector2(0, -3)
	dust.initial_velocity_min = 6.0
	dust.initial_velocity_max = 18.0
	dust.scale_amount_min = 0.7
	dust.scale_amount_max = 1.6
	dust.color = Color(0.62,0.55,0.85,0.35)
	dust.position = Vector2(VW/2.0, VH/2.0)
	select_panel.add_child(dust)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.position = Vector2((VW - 800)/2, 40)
	v.custom_minimum_size = Vector2(800, 0)
	select_panel.add_child(v)
	var title := _label("DEPTHS OF THE HOLLOW KING", font_small, 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	select_title = title
	v.add_child(title)
	var sub := _label("A turn-based descent. Choose your hero.", font_big, 24)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color(0.6,0.6,0.7))
	v.add_child(sub)

	var cont := Button.new()
	cont.name = "ContinueBtn"
	cont.custom_minimum_size = Vector2(460, 42)
	cont.add_theme_font_override("font", font_small)
	cont.add_theme_font_size_override("font_size", 11)
	cont.add_theme_color_override("font_color", Color(0.95,0.9,0.6))
	cont.pressed.connect(func(): _load_run())
	cont.visible = false
	v.add_child(cont)

	# Three save slots; slot 1 is the legacy user://save.json file.
	var slot_row := HBoxContainer.new()
	slot_row.name = "SlotRow"
	slot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	slot_row.add_theme_constant_override("separation", 8)
	v.add_child(slot_row)
	var slot_lbl := _label("Save slot: %d" % active_slot, font_small, 10, Color(0.6,0.6,0.7))
	slot_lbl.name = "SlotLabel"
	slot_row.add_child(slot_lbl)
	for i in range(1, SAVE_SLOT_COUNT + 1):
		var sb := Button.new()
		sb.name = "Slot_%d" % i
		sb.text = "Slot %d" % i
		sb.toggle_mode = true
		sb.button_pressed = (i == active_slot)
		sb.add_theme_font_override("font", font_small)
		sb.add_theme_font_size_override("font_size", 10)
		sb.custom_minimum_size = Vector2(100, 30)
		var selected := i
		sb.pressed.connect(func(): _set_slot(selected))
		slot_row.add_child(sb)

	var meta_l := _label("", font_small, 11)
	meta_l.name = "MetaLabel"
	meta_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meta_l.add_theme_color_override("font_color", Color(0.55,0.55,0.7))
	v.add_child(meta_l)

	# difficulty pick (Storyteller / Adventurer / Nightmare)
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 10)
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(diff_row)
	var diff_lbl := _label("Difficulty:", font_small, 10, Color(0.6,0.6,0.7))
	diff_lbl.name = "DiffLabel"
	diff_row.add_child(diff_lbl)
	for id in DB.DIFFS.keys():
		var d:Dictionary = DB.DIFFS[id]
		var db_btn := Button.new()
		db_btn.name = "Diff_" + str(id)
		db_btn.text = str(d["name"])
		db_btn.toggle_mode = true
		db_btn.button_pressed = (id == "normal")
		db_btn.add_theme_font_override("font", font_small)
		db_btn.add_theme_font_size_override("font_size", 10)
		db_btn.custom_minimum_size = Vector2(150, 30)
		db_btn.tooltip_text = str(d["desc"])
		var did = id
		db_btn.pressed.connect(func(): _set_diff(did))
		diff_row.add_child(db_btn)
	select_panel.set_meta("diff", "normal")

	var class_ids := DB.CLASSES.keys()
	for i in range(0, class_ids.size(), 3):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_child(row)
		for j in range(i, mini(i+3, class_ids.size())):
			var id = class_ids[j]
			var c:Dictionary = DB.CLASSES[id]
			# a proper card: portrait on top, name and stats, then the blurb
			var card := PanelContainer.new()
			card.custom_minimum_size = Vector2(180, 236)
			card.mouse_filter = Control.MOUSE_FILTER_STOP
			var cv := VBoxContainer.new()
			cv.add_theme_constant_override("separation", 5)
			var ic := TextureRect.new()
			ic.texture = spr.get(c["sprite"], null)
			ic.custom_minimum_size = Vector2(48, 48)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cv.add_child(ic)
			var nm := _label(str(c["name"]), font_small, 10)
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cv.add_child(nm)
			var st := _label("HP %d  MP %d\nATK %d  DEF %d" % [c["hp"], c["mp"], c["atk"], c["def"]], font_small, 8, Color(0.75,0.75,0.85))
			st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cv.add_child(st)
			var ds := _label(str(c["desc"]), font_big, 15, Color(0.62,0.62,0.74))
			ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cv.add_child(ds)
			card.add_child(cv)
			var cid = id
			card.gui_input.connect(func(ev: InputEvent):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					_start_run(cid))
			card.mouse_entered.connect(func(): card.modulate = Color(1.2,1.2,1.25))
			card.mouse_exited.connect(func(): card.modulate = Color.WHITE)
			row.add_child(card)

	var seed_row := HBoxContainer.new()
	seed_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(seed_row)
	var seed_label := _label("Seed:", font_small, 10)
	seed_row.add_child(seed_label)
	var seed_edit := LineEdit.new()
	seed_edit.placeholder_text = "random"
	seed_edit.custom_minimum_size = Vector2(140, 30)
	seed_edit.name = "SeedEdit"
	seed_row.add_child(seed_edit)
	select_panel.set_meta("seed_edit", seed_edit)
	var best_btn := Button.new()
	best_btn.text = "BESTIARY"
	best_btn.add_theme_font_override("font", font_small)
	best_btn.add_theme_font_size_override("font_size", 10)
	best_btn.custom_minimum_size = Vector2(120, 30)
	best_btn.pressed.connect(func(): _show_bestiary())
	seed_row.add_child(best_btn)
	var daily_btn := Button.new()
	daily_btn.name = "DailyBtn"
	daily_btn.text = "DAILY CHALLENGE"
	daily_btn.toggle_mode = true
	daily_btn.add_theme_font_override("font", font_small)
	daily_btn.add_theme_font_size_override("font_size", 10)
	daily_btn.custom_minimum_size = Vector2(180, 30)
	daily_btn.pressed.connect(func(daily_btn): _set_daily(daily_btn.button_pressed))
	seed_row.add_child(daily_btn)
	var weekly_btn := Button.new()
	weekly_btn.name = "WeeklyBtn"
	weekly_btn.text = "WEEKLY CHALLENGE"
	weekly_btn.toggle_mode = true
	weekly_btn.add_theme_font_override("font", font_small)
	weekly_btn.add_theme_font_size_override("font_size", 10)
	weekly_btn.custom_minimum_size = Vector2(180, 30)
	weekly_btn.pressed.connect(func(weekly_btn): _set_weekly(weekly_btn.button_pressed))
	seed_row.add_child(weekly_btn)
	var daily_l := _label("", font_small, 9, Color(0.55,0.55,0.7))
	daily_l.name = "DailyLabel"
	daily_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(daily_l)
	var weekly_l := _label("", font_small, 9, Color(0.55,0.55,0.7))
	weekly_l.name = "WeeklyLabel"
	weekly_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(weekly_l)
	layer.add_child(select_panel)

# ---------------------------------------------------------------- daily challenge
## The daily seed is derived from today's date, so every run started with the
## toggle on gets the same dungeon. The best depth of the day goes into meta.
func _daily_seed() -> int:
	var ds := Time.get_date_string_from_system()
	var h := 0
	for i in range(ds.length()):
		h = (h*131 + ds.unicode_at(i)) & 0x7fffffff
	return h if h != 0 else 424242

func _set_daily(on:bool):
	select_panel.set_meta("daily", on)
	if on:
		var wb := select_panel.find_child("WeeklyBtn", true, false) as Button
		if wb != null: wb.button_pressed = false
		select_panel.set_meta("weekly", false)
	_update_daily_label()
	_update_weekly_label()

func _set_weekly(on:bool):
	select_panel.set_meta("weekly", on)
	if on:
		var db2 := select_panel.find_child("DailyBtn", true, false) as Button
		if db2 != null: db2.button_pressed = false
		select_panel.set_meta("daily", false)
	_update_daily_label()
	_update_weekly_label()

func _update_daily_label():
	var l := select_panel.find_child("DailyLabel", true, false) as Label
	if l == null: return
	var m := _load_meta()
	var dd:Dictionary = m.get("daily", {})
	var txt := "Daily seed %d — one dungeon for everyone today." % _daily_seed()
	if str(dd.get("date","")) == Time.get_date_string_from_system() and int(dd.get("depth",0)) > 0:
		txt += "  Today's best: depth %d." % int(dd["depth"])
	l.text = txt

func _record_daily():
	var m := _load_meta()
	var dd:Dictionary = m.get("daily", {})
	var today := Time.get_date_string_from_system()
	var best := int(dd.get("depth", 0)) if str(dd.get("date","")) == today else 0
	if game.depth > best:
		m["daily"] = {"date": today, "depth": game.depth}
		_save_meta(m)

# ---------------------------------------------------------------- weekly challenge
## The weekly seed comes from the Unix week number, so everyone gets the same
## dungeon for the whole week. The best depth of the week goes into meta.
func _weekly_seed() -> int:
	var wk := int(Time.get_unix_time_from_system() / 86400.0) / 7
	var ds := "weekly-%d" % wk
	var h := 0
	for i in range(ds.length()):
		h = (h*131 + ds.unicode_at(i)) & 0x7fffffff
	return h if h != 0 else 777777

func _weekly_num() -> int:
	return int(Time.get_unix_time_from_system() / 86400.0) / 7

func _update_weekly_label():
	var l := select_panel.find_child("WeeklyLabel", true, false) as Label
	if l == null: return
	var m := _load_meta()
	var dd:Dictionary = m.get("weekly", {})
	var txt := "Weekly seed %d — one dungeon for everyone this week." % _weekly_seed()
	if int(dd.get("week",-1)) == _weekly_num() and int(dd.get("depth",0)) > 0:
		txt += "  This week's best: depth %d." % int(dd["depth"])
	l.text = txt

func _record_weekly():
	var m := _load_meta()
	var dd:Dictionary = m.get("weekly", {})
	var wk := _weekly_num()
	var best := int(dd.get("depth", 0)) if int(dd.get("week",-1)) == wk else 0
	if game.depth > best:
		m["weekly"] = {"week": wk, "depth": game.depth}
		_save_meta(m)

func _set_diff(id:String):
	if not DB.DIFFS.has(id): return
	select_panel.set_meta("diff", id)
	for k in DB.DIFFS.keys():
		var b := select_panel.find_child("Diff_" + str(k), true, false) as Button
		if b != null: b.button_pressed = (str(k) == id)
	var dl := select_panel.find_child("DiffLabel", true, false) as Label
	if dl != null: dl.text = "Difficulty: %s — %s" % [DB.DIFFS[id]["name"], DB.DIFFS[id]["desc"]]

# ---------------------------------------------------------------- bestiary
var _bestiary_ui: Control = null

## A foe's slayer rank from its lifetime kill count (shown in the bestiary).
func _kill_rank(k:int) -> String:
	if k >= 50: return "★★★"
	if k >= 25: return "★★"
	if k >= 10: return "★"
	return ""

func _show_bestiary():
	if _bestiary_ui != null:
		_bestiary_ui.queue_free()
	var panel := Control.new()
	panel.theme = ui_theme
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.04,0.04,0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.position = Vector2((VW - 600)/2, 30)
	v.custom_minimum_size = Vector2(600, 0)
	panel.add_child(v)
	var title := _label("BESTIARY", font_small, 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var m := _load_meta()
	var bm:Dictionary = m.get("bestiary", {})
	var bm_achv := m.get("achv", []) as Array
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 520)
	v.add_child(scroll)
	var grid := VBoxContainer.new()
	grid.add_theme_constant_override("separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	var all := {}
	for k in DB.ENEMIES: all[k] = DB.ENEMIES[k]
	for k in DB.BOSSES: all[k] = DB.BOSSES[k]
	for eid in all:
		var e:Dictionary = all[eid]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		grid.add_child(row)
		var seen := bm.has(str(eid))
		var ic := TextureRect.new()
		ic.custom_minimum_size = Vector2(32, 32)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if seen and spr.has(e["sprite"]):
			ic.texture = spr[e["sprite"]]
		else:
			ic.modulate = Color(0.12,0.12,0.16)
			ic.texture = spr[all["rat"]["sprite"]] if all.has("rat") else null
		row.add_child(ic)
		var lb := _label("", font_small, 11)
		if seen:
			var kills := int((bm[eid] as Dictionary).get("k", 0))
			var medal := _kill_rank(kills)
			lb.text = "%s — slain ×%d %s" % [e["name"], kills, medal]
			if int(e.get("res", 0)) > 0:
				lb.text += "  ·  resists %d%%" % int(e["res"])
			lb.add_theme_color_override("font_color",
				Color(1.0,0.6,0.35) if medal == "★★★" else
				(Color(1.0,0.85,0.4) if medal == "★★" else
				(Color(0.8,0.8,0.85) if medal == "★" else Color(0.9,0.9,0.95))))
		else:
			lb.text = "???  —  not yet encountered"
			lb.add_theme_color_override("font_color", Color(0.4,0.4,0.5))
		row.add_child(lb)
	var sep := Label.new()
	sep.text = "— ACHIEVEMENTS —"
	sep.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep.add_theme_font_override("font", font_small)
	sep.add_theme_font_size_override("font_size", 12)
	sep.add_theme_color_override("font_color", Color(0.7,0.6,0.3))
	grid.add_child(sep)
	for aid in DB.ACHIEVEMENTS.keys():
		var a:Dictionary = DB.ACHIEVEMENTS[aid]
		var unlocked := bm_achv.has(str(aid))
		var al := _label("%s %s — %s" % ["★" if unlocked else "☆", a["name"], a["desc"]], font_small, 11)
		al.add_theme_color_override("font_color", Color(1.0,0.85,0.4) if unlocked else Color(0.4,0.4,0.5))
		grid.add_child(al)
	var sep2 := Label.new()
	sep2.text = "— LORE OF THE HOLLOW KING —"
	sep2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sep2.add_theme_font_override("font", font_small)
	sep2.add_theme_font_size_override("font_size", 12)
	sep2.add_theme_color_override("font_color", Color(0.5,0.75,1.0))
	grid.add_child(sep2)
	var lore_known: Array = m.get("lore", []) as Array
	for lid in DB.LORE.keys():
		var frag:Dictionary = DB.LORE[lid]
		if lore_known.has(str(lid)):
			var tl := _label("%s — %s" % [frag["title"], frag["text"]], font_small, 10)
			tl.add_theme_color_override("font_color", Color(0.75,0.88,1.0))
			tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			tl.custom_minimum_size = Vector2(560, 0)
			grid.add_child(tl)
		else:
			var ul := _label("???  —  an unread tablet, somewhere in the dark", font_small, 10)
			ul.add_theme_color_override("font_color", Color(0.4,0.4,0.5))
			grid.add_child(ul)
	var back := Button.new()
	back.text = "BACK"
	back.add_theme_font_override("font", font_small)
	back.add_theme_font_size_override("font_size", 12)
	back.custom_minimum_size = Vector2(160, 36)
	back.pressed.connect(func():
		if _bestiary_ui != null: _bestiary_ui.queue_free()
		_bestiary_ui = null)
	v.add_child(back)
	_bestiary_ui = panel
	ui_layer.add_child(panel)

func _show_select():
	select_panel.visible = true
	hud.visible = false
	log_label.visible = false
	ability_btn.visible = false
	ability2_btn.visible = false
	mini.visible = false
	shop_panel.visible = false
	hint_label.visible = false
	shop_open = false
	if _perk_ui != null: _perk_ui.visible = false
	_update_touch_visible()
	path_queue.clear()
	var ml := select_panel.find_child("MetaLabel", true, false) as Label
	if ml != null:
		var mm := _load_meta()
		if int(mm["runs"]) > 0:
			ml.text = "Runs %d   —   Wins %d   —   Best depth %d   —   Kills %d   —   Achievements %d/%d" % [
				int(mm["runs"]), int(mm["wins"]), int(mm["best_depth"]), int(mm["total_kills"]),
				(mm["achv"] as Array).size(), DB.ACHIEVEMENTS.size()]
		else:
			ml.text = "First descent. No record yet."
	_update_daily_label()
	_update_weekly_label()
	_refresh_slot_ui()
	var cont := select_panel.find_child("ContinueBtn", true, false) as Button
	if cont != null:
		var sv := _peek_save()
		if not sv.is_empty() and bool(sv.get("alive", false)) and not bool(sv.get("won", false)):
			var pname := "Hero"
			var pd:Dictionary = sv.get("player", {})
			if not pd.is_empty(): pname = str(pd.get("name", "Hero"))
			cont.text = "CONTINUE  —  %s, depth %d, turn %d" % [
				pname, int(sv.get("depth", 1)), int(sv.get("turn", 0))]
			cont.visible = true
		else:
			cont.visible = false

# ---------------------------------------------------------------- save / continue
const SAVE_SLOT_COUNT := 3
var save_dir := "user://"       # tests can point this at an isolated directory
var active_slot := 1
var meta_path := "user://meta.json"
var _save_depth := -1
var _save_turn := -99

func _save_root() -> String:
	var root := save_dir.strip_edges()
	if root == "": root = "user://"
	if not root.ends_with("/"): root += "/"
	return root

## Slot 1 keeps the original user://save.json path. Later slots are separate
## files, so an old single-save install continues to work without migration.
func _slot_path(slot:int) -> String:
	if slot < 1 or slot > SAVE_SLOT_COUNT: slot = active_slot
	if slot == 1: return _save_root() + "save.json"
	return _save_root() + "save_slot_%d.json" % slot

func _save_candidates(slot:int) -> Array:
	var path := _slot_path(slot)
	return [path, path + ".bak", path + ".bak2"]

func _any_save_file(slot:int) -> bool:
	for path in _save_candidates(slot):
		if FileAccess.file_exists(str(path)): return true
	for suffix in [".tmp", ".bak.tmp", ".bak2.tmp"]:
		if FileAccess.file_exists(_slot_path(slot) + suffix): return true
	return false

func _has_save(slot:int=-1) -> bool:
	if slot < 1: slot = active_slot
	return _any_save_file(slot)

func _ensure_save_dir() -> bool:
	if _save_root() == "user://": return true
	return DirAccess.make_dir_recursive_absolute(_save_root()) == OK

func _json_number(value) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

func _valid_pos(value) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() >= 2

func _valid_color(value) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() >= 4

## Reject malformed JSON shapes before Game.load_save() reads them. This is
## deliberately a compatibility check, not a new save format.
func _save_shape_valid(data:Dictionary) -> bool:
	if not _json_number(data.get("v", null)) or int(data["v"]) != 1: return false
	for key in ["depth", "seed_base", "turn", "kills"]:
		if not _json_number(data.get(key, null)): return false
	for key in ["alive", "won"]:
		if typeof(data.get(key, null)) != TYPE_BOOL: return false
	for key in ["ground_log", "explored", "enemies", "items", "traps", "shrines", "projectiles"]:
		if typeof(data.get(key, null)) != TYPE_ARRAY: return false
	if typeof(data.get("player", null)) != TYPE_DICTIONARY: return false
	var p:Dictionary = data["player"]
	if not _valid_pos(p.get("pos", null)): return false
	for key in ["st", "cd"]:
		if typeof(p.get(key, null)) != TYPE_DICTIONARY: return false
	if p.has("perks") and typeof(p["perks"]) != TYPE_DICTIONARY: return false
	if p.has("inv") and typeof(p["inv"]) != TYPE_ARRAY: return false
	for e in data["enemies"]:
		if typeof(e) != TYPE_DICTIONARY: return false
		if not _valid_pos(e.get("pos", null)) or not _valid_color(e.get("tint", null)): return false
		if typeof(e.get("st", null)) != TYPE_DICTIONARY: return false
	for it in data["items"]:
		if typeof(it) != TYPE_DICTIONARY or not _valid_pos(it.get("pos", null)): return false
	for tr in data["traps"]:
		if typeof(tr) != TYPE_DICTIONARY or not _valid_pos(tr.get("pos", null)): return false
	for sh in data["shrines"]:
		if typeof(sh) != TYPE_DICTIONARY or not _valid_pos(sh.get("pos", null)): return false
	for pr in data["projectiles"]:
		if typeof(pr) != TYPE_DICTIONARY: return false
		if not _valid_pos(pr.get("pos", null)) or not _valid_pos(pr.get("dir", null)): return false
		if not _valid_color(pr.get("color", null)): return false
	var m = data.get("merchant", {})
	if typeof(m) != TYPE_DICTIONARY: return false
	if not m.is_empty():
		if not _valid_pos(m.get("pos", null)) or typeof(m.get("stock", null)) != TYPE_ARRAY: return false
	var hl = data.get("hireling", {})
	if typeof(hl) != TYPE_DICTIONARY: return false
	if not hl.is_empty():
		if not _valid_pos(hl.get("pos", null)) or not _valid_color(hl.get("tint", null)): return false
	for key in ["relics", "events", "bounties_taken", "lore_found", "lore_tablets", "doors", "perk_offers"]:
		if data.has(key) and typeof(data[key]) != TYPE_ARRAY: return false
	for key in ["kill_counts", "mbase"]:
		if data.has(key) and typeof(data[key]) != TYPE_DICTIONARY: return false
	return true

func _read_save_file(path:String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var text := f.get_as_text()
	f.close()
	var parser := JSON.new()
	if parser.parse(text) != OK: return {}
	var data = parser.data
	if typeof(data) != TYPE_DICTIONARY or not _save_shape_valid(data): return {}
	return data

## The primary file is tried first, then the two rotated backups.
func _peek_save(slot:int=-1) -> Dictionary:
	if slot < 1: slot = active_slot
	for path in _save_candidates(slot):
		var data := _read_save_file(str(path))
		if not data.is_empty(): return data
	return {}

## Write and flush a temporary file, then rename it over the destination.
## DirAccess.rename_absolute() replaces an existing destination on Godot 4.
func _stage_text(path:String, text:String) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return false
	var stored:bool = f.store_string(text)
	f.flush()
	if f.get_error() != OK: stored = false
	f.close()
	if not stored:
		DirAccess.remove_absolute(tmp)
		return false
	return true

func _commit_staged(path:String) -> bool:
	var tmp := path + ".tmp"
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true

func _write_text_atomic(path:String, text:String) -> bool:
	if not _stage_text(path, text): return false
	return _commit_staged(path)

## Keep the previous primary as .bak and the older .bak as .bak2. The old
## primary remains in place until the new temporary file is ready to rename.
func _rotate_save_backup(path:String) -> bool:
	var backup := path + ".bak"
	var older := path + ".bak2"
	var rotated := false
	if FileAccess.file_exists(backup):
		if DirAccess.rename_absolute(backup, older) != OK: return false
		rotated = true
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		if rotated and FileAccess.file_exists(older): DirAccess.rename_absolute(older, backup)
		return false
	var text := f.get_as_text()
	f.close()
	if not _write_text_atomic(backup, text):
		if rotated and FileAccess.file_exists(older): DirAccess.rename_absolute(older, backup)
		return false
	return true

func _write_save_json(path:String, data:Dictionary, rotate_backup:bool=true) -> bool:
	if not _ensure_save_dir(): return false
	if not _stage_text(path, JSON.stringify(data)): return false
	# Do not replace a good backup with a corrupt primary during a new save.
	if rotate_backup and FileAccess.file_exists(path) and not _read_save_file(path).is_empty():
		if not _rotate_save_backup(path):
			DirAccess.remove_absolute(path + ".tmp")
			return false
	return _commit_staged(path)

func _save_run() -> bool:
	if not running or ended or not game.alive or game.won: return false
	if not _ensure_save_dir(): return false
	_merge_bestiary()   # before to_save() so the save carries the fresh baseline
	if not _write_save_json(_slot_path(active_slot), game.to_save()): return false
	_save_depth = game.depth
	_save_turn = game.turn
	return true

## A failed manual save must leave the run and pause menu untouched.
func _on_save_quit():
	if not _save_run():
		_toast("Save failed — run kept.")
		return
	_toast("Run saved.")
	pause_open = false
	_set_pause_ui(false)
	running = false
	_show_select()

func _refresh_slot_ui():
	if select_panel != null:
		var label := select_panel.find_child("SlotLabel", true, false) as Label
		if label != null: label.text = "Save slot: %d" % active_slot
		for i in range(1, SAVE_SLOT_COUNT + 1):
			var button := select_panel.find_child("Slot_%d" % i, true, false) as Button
			if button != null: button.button_pressed = (i == active_slot)
	if _pause_ui != null:
		var label := _pause_ui.find_child("PauseSlotLabel", true, false) as Label
		if label != null: label.text = "Slot %d" % active_slot
		for i in range(1, SAVE_SLOT_COUNT + 1):
			var button := _pause_ui.find_child("PauseSlot_%d" % i, true, false) as Button
			if button != null: button.button_pressed = (i == active_slot)

func _set_slot(slot:int):
	if slot < 1 or slot > SAVE_SLOT_COUNT: return
	active_slot = slot
	if not running and select_panel != null:
		_show_select()
	else:
		_refresh_slot_ui()

## Folds this run's sightings and kills into meta.json. The per-enemy kill
## delta vs. game.meta_baseline keeps repeated merges from double-counting.
## Guild discount: 1% off per five bounties ever completed, capped at 20%.
func guild_discount() -> int:
	return clampi(int(_load_meta().get("bounties_total", 0)) / 5, 0, 20)

func _merge_bestiary():
	var m := _load_meta()
	var newb := int(game.bounties_done) - int(game.meta_bounty_base)
	if newb > 0:
		m["bounties_total"] = int(m.get("bounties_total", 0)) + newb
		game.meta_bounty_base = int(game.bounties_done)
	var bm:Dictionary = m.get("bestiary", {})
	for id in game.kill_counts.keys():
		var cur := int(game.kill_counts[id])
		var base := int(game.meta_baseline.get(id, 0))
		if cur > base:
			var entry:Dictionary = bm.get(id, {"seen": true, "k": 0})
			entry["k"] = int(entry.get("k", 0)) + (cur - base)
			entry["seen"] = true
			bm[id] = entry
	for id in game.seen_foes.keys():
		if not bm.has(id):
			bm[id] = {"seen": true, "k": 0}
		else:
			(bm[id] as Dictionary)["seen"] = true
	m["bestiary"] = bm
	var lore_m: Array = m.get("lore", [])
	for lid in game.lore_found:
		if not lore_m.has(str(lid)): lore_m.append(str(lid))
	m["lore"] = lore_m
	_save_meta(m)
	game.meta_baseline = game.kill_counts.duplicate()

## Unlocks achievements from the live run state; persists them in meta.json.
func _check_achievements():
	if not running or ended: return
	var m0 := _load_meta()
	_achv_cache.clear()
	for id in (m0.get("achv", []) as Array): _achv_cache[str(id)] = true
	var got := []
	if game.kills >= 1: got.append("first_blood")
	if game.depth >= 3: got.append("delver")
	if game.depth >= 6: got.append("deep_delver")
	if int(game.player["gold"]) >= 100: got.append("hoarder")
	if not game.alive and int(game.player["gold"]) >= 200: got.append("gold_coffin")
	if game.torches_lit >= 1: got.append("torchbearer")
	if game.vaults_opened >= 1: got.append("vaultbreaker")
	if game.elite_kills >= 1: got.append("elite_slayer")
	if game.boss_kills >= 1: got.append("boss_hunter")
	if int(game.player["level"]) >= 5: got.append("veteran")
	if game.won: got.append("survivor")
	if game.won and int(game.ng_plus) >= 1: got.append("eternal_delve")
	if game.relics.size() >= 1: got.append("relic_hunter")
	if game.relics.size() >= DB.RELIC_IDS.size(): got.append("fully_reliqued")
	if game.floor_mod == "blood_moon" and game.alive \
			and int(game.player["hp"]) * 10 <= int(game.player["maxhp"]) * 3:
		got.append("storm_blessed")
	if not game.hireling.is_empty() and game.depth >= 2: got.append("company")
	if int(game.fairy_blessings) >= 1: got.append("charmed")
	if int(game.caravan_trades) >= 1: got.append("caravan")
	if int(game.bounties_done) >= 1: got.append("bounty_master")
	if int(game.bounties_done) >= 3: got.append("chain_master")
	if int(game.kill_counts.size()) >= 12: got.append("exterminator")
	if int(game.insured_paid) >= 1: got.append("insured")
	if int(game.kill_counts.get("mimic", 0)) >= 1: got.append("chest_buster")
	if game.depth >= 10: got.append("abyssal")
	if int(game.player["level"]) >= 20: got.append("master")
	if int(game.kill_counts.get("warden", 0)) >= 3: got.append("warden_bane")
	if game.lore_found.size() >= 5: got.append("lore_scholar")
	for id in got:
		if _achv_cache.has(id): continue
		_achv_cache[id] = true
		var m := _load_meta()
		var arr:Array = m.get("achv", [])
		if not arr.has(id):
			arr.append(id)
			m["achv"] = arr
			_save_meta(m)
		var a:Dictionary = DB.ACHIEVEMENTS[id]
		_toast("[Achievement] %s — %s" % [a["name"], a["desc"]])
		Audio.play("levelup")

func _toast(txt:String):
	achv_toast.text = txt
	achv_toast.visible = true
	achv_toast.modulate.a = 1.0
	achv_toast_t = 4.0

func _maybe_autosave():
	if not running or ended or not game.alive or game.won: return
	if game.depth != _save_depth or game.turn - _save_turn >= 10:
		_save_run()

func _delete_save(slot:int=-1):
	if slot < 1: slot = active_slot
	for path in _save_candidates(slot):
		if FileAccess.file_exists(str(path)): DirAccess.remove_absolute(str(path))
	for suffix in [".tmp", ".bak.tmp", ".bak2.tmp"]:
		var path: String = _slot_path(slot) + str(suffix)
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)

func _load_run() -> bool:
	var slot := active_slot
	var loaded:Game = null
	var loaded_data := {}
	var recovered := false
	for path in _save_candidates(slot):
		var sv := _read_save_file(str(path))
		if sv.is_empty(): continue
		# Load into a fresh object so a rejected candidate cannot partially
		# overwrite the run that is already in memory.
		var candidate := Game.new()
		if candidate.load_save(sv):
			loaded = candidate
			loaded_data = sv
			recovered = str(path) != _slot_path(slot)
			break
	if loaded == null:
		if _any_save_file(slot):
			_delete_save(slot)
			_toast("The saved run was corrupted — it has been cleared.")
		return false
	if recovered:
		# Restore the primary without rotating away the good backup.
		_write_save_json(_slot_path(slot), loaded_data, false)
	game = loaded
	game.changed.connect(_on_game_changed)
	game.fx.connect(_on_fx)
	game.lunge.connect(_on_lunge)
	if mini != null: mini.g = game
	game.guild_disc = guild_discount()
	running = true
	ended = false
	_meta_run_counted = false
	vis_ready = false
	cam_ready = false
	foe_vis.clear()
	hlr_vis = Vector2.ZERO
	hlr2_vis = Vector2.ZERO
	lunges.clear()
	parts.clear()
	hflash.clear()
	dying.clear()
	last_depth = int(game.depth)
	shop_open = false
	shop_panel.visible = false
	hint_label.visible = false
	select_panel.visible = false
	hud.visible = true
	log_label.visible = true
	ability_btn.visible = true
	ability2_btn.visible = true
	mini.visible = true
	_save_depth = game.depth
	_save_turn = game.turn
	_refresh_camera()
	_on_game_changed()
	_update_touch_visible()
	_maybe_onboarding()
	if recovered: _toast("Saved run recovered from a backup.")
	return true

# ---------------------------------------------------------------- perk choice
var _perk_ui: Control = null

func _show_perks():
	if _perk_ui == null:
		_perk_ui = Control.new()
		_perk_ui.theme = ui_theme
		_perk_ui.size = Vector2(VW, VH)
		var d := ColorRect.new()
		d.color = Color(0,0,0,0.65)
		d.size = Vector2(VW, VH)
		_perk_ui.add_child(d)
		var title := _label("CHOOSE A PERK", font_small, 18)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.position = Vector2((VW - 800)/2, 220)
		title.size = Vector2(800, 30)
		_perk_ui.add_child(title)
		var row := HBoxContainer.new()
		row.name = "Row"
		row.position = Vector2((VW - 852)/2, 280)
		row.add_theme_constant_override("separation", 24)
		_perk_ui.add_child(row)
		add_child(_perk_ui)
	var row := _perk_ui.get_node("Row") as HBoxContainer
	for c in row.get_children():
		c.queue_free()
	for pid in game.perk_offers:
		var def:Dictionary = DB.PERKS[pid]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(270, 160)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		var nm := _label(str(def["name"]), font_small, 12, Color(0.95,0.85,0.5))
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(nm)
		var ds := _label(str(def["desc"]), font_big, 16, Color(0.78,0.78,0.88))
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ds.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cv.add_child(ds)
		card.add_child(cv)
		var pid_s := str(pid)
		card.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_on_perk(pid_s))
		card.mouse_entered.connect(func(): card.modulate = Color(1.25,1.25,1.3))
		card.mouse_exited.connect(func(): card.modulate = Color.WHITE)
		row.add_child(card)
	_perk_ui.visible = true
	_fade_in(_perk_ui)

func _on_perk(pid:String):
	game.apply_perk(pid)
	if int(game.talent_queue) > 0:
		_show_talents()
	elif game.perk_queue > 0:
		_show_perks()
	else:
		_perk_ui.visible = false
	_on_game_changed()

## The talent cards at levels 5, 10 and 15 — three doors, one opens.
var _talent_ui: Control = null

func _show_talents():
	if _talent_ui == null:
		_talent_ui = Control.new()
		_talent_ui.theme = ui_theme
		_talent_ui.size = Vector2(VW, VH)
		var d := ColorRect.new()
		d.color = Color(0,0,0,0.65)
		d.size = Vector2(VW, VH)
		_talent_ui.add_child(d)
		var title := _label("CHOOSE A TALENT", font_small, 18)
		title.name = "Title"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.position = Vector2((VW - 800)/2, 220)
		title.size = Vector2(800, 30)
		_talent_ui.add_child(title)
		var row := HBoxContainer.new()
		row.name = "Row"
		row.position = Vector2((VW - 852)/2, 280)
		row.add_theme_constant_override("separation", 24)
		_talent_ui.add_child(row)
		add_child(_talent_ui)
	var title2 := _talent_ui.get_node("Title") as Label
	title2.text = "TALENT OF LEVEL %d" % int(game.player["level"])
	var row := _talent_ui.get_node("Row") as HBoxContainer
	for c in row.get_children():
		c.queue_free()
	for tid in game.talent_offers:
		var def:Dictionary = DB.TALENTS[str(tid)]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(270, 160)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		var nm := _label(str(def["name"]), font_small, 12, Color(0.55,0.9,1.0))
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(nm)
		var ds := _label(str(def["desc"]), font_big, 16, Color(0.78,0.78,0.88))
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ds.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cv.add_child(ds)
		card.add_child(cv)
		var tid_s := str(tid)
		card.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_on_talent(tid_s))
		card.mouse_entered.connect(func(): card.modulate = Color(1.25,1.25,1.3))
		card.mouse_exited.connect(func(): card.modulate = Color.WHITE)
		row.add_child(card)
	_talent_ui.visible = true
	_fade_in(_talent_ui)

func _on_talent(tid:String):
	game.apply_talent(tid)
	if int(game.talent_queue) > 0:
		_show_talents()
		return
	# the talent cards must never sit on top of the perk cards
	if _talent_ui != null: _talent_ui.visible = false
	if game.perk_queue > 0:
		_show_perks()
	_on_game_changed()

# ---------------------------------------------------------------- meta (legacy)
const META_PATH := "user://meta.json"

func _load_meta() -> Dictionary:
	var d := {"runs":0, "wins":0, "best_depth":0, "total_kills":0, "bounties_total":0, "hint_seen":false}
	if FileAccess.file_exists(meta_path):
		var f := FileAccess.open(meta_path, FileAccess.READ)
		if f != null:
			var data = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(data) == TYPE_DICTIONARY:
				for k in d.keys():
					if k == "hint_seen":
						d[k] = bool(data.get(k, false))
					else:
						d[k] = int(data.get(k, d[k]))
				var bm = data.get("bestiary", {})
				d["bestiary"] = bm if typeof(bm) == TYPE_DICTIONARY else {}
				var av = data.get("achv", [])
				d["achv"] = av if typeof(av) == TYPE_ARRAY else []
				var dy = data.get("daily", {})
				d["daily"] = dy if typeof(dy) == TYPE_DICTIONARY else {}
				var wk = data.get("weekly", {})
				d["weekly"] = wk if typeof(wk) == TYPE_DICTIONARY else {}
				var lv = data.get("lore", [])
				d["lore"] = lv if typeof(lv) == TYPE_ARRAY else []
	else:
		d["bestiary"] = {}
		d["achv"] = []
		d["daily"] = {}
		d["weekly"] = {}
		d["lore"] = []
	return d

func _save_meta(d:Dictionary):
	var f := FileAccess.open(meta_path, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify(d))
	f.close()

## Legacy bonuses carried between runs: 10 gold per win (max 50), and a red
## potion from the first win on. Shown on the class select screen.
func _apply_legacy():
	var wins := int(_load_meta()["wins"])
	if wins <= 0: return
	var gld := mini(50, wins*10)
	game.player["gold"] = int(game.player["gold"]) + gld
	game.say("Legacy of the fallen: +%d gold." % gld)
	game.player["inv"].append("pot_red")
	game.say("Legacy: a red potion from a past victory.")

# ---------------------------------------------------------------- run
func _start_run(class_id:String):
	wipe.color.a = 1.0
	var rfad := create_tween()
	rfad.tween_property(wipe, "color:a", 0.0, 0.7)
	var seed_val := randi()
	var daily_on := bool(select_panel.get_meta("daily")) if select_panel.has_meta("daily") else false
	var weekly_on := bool(select_panel.get_meta("weekly")) if select_panel.has_meta("weekly") else false
	if daily_on:
		seed_val = _daily_seed()
	elif weekly_on:
		seed_val = _weekly_seed()
	else:
		var se = select_panel.get_meta("seed_edit")
		if se != null and str(se.text).strip_edges() != "":
			var t := str(se.text).strip_edges()
			if t.is_valid_int(): seed_val = int(t)
			else:
				var h := 0
				for i in range(t.length()):
					h = (h*31 + t.unicode_at(i)) & 0x7fffffff
				seed_val = h if h != 0 else 12345
	select_panel.visible = false
	hud.visible = true
	log_label.visible = true
	ability_btn.visible = true
	ability2_btn.visible = true
	mini.visible = true
	running = true
	ended = false
	_meta_run_counted = false
	vis_ready = false
	cam_ready = false
	foe_vis.clear()
	hlr_vis = Vector2.ZERO
	hlr2_vis = Vector2.ZERO
	lunges.clear()
	parts.clear()
	hflash.clear()
	dying.clear()
	last_depth = int(game.depth)
	shop_open = false
	path_queue.clear()
	shop_panel.visible = false
	hint_label.visible = false
	if _perk_ui != null: _perk_ui.visible = false
	if _bestiary_ui != null: _bestiary_ui.queue_free(); _bestiary_ui = null
	_save_depth = -1
	_save_turn = -99
	var dsel := "normal"
	if select_panel.has_meta("diff") and DB.DIFFS.has(str(select_panel.get_meta("diff"))):
		dsel = str(select_panel.get_meta("diff"))
	game.new_run(class_id, seed_val, dsel)
	game.guild_disc = guild_discount()
	game.daily = daily_on
	game.weekly = weekly_on and not daily_on
	_apply_legacy()
	_refresh_camera()
	_on_game_changed()
	_update_touch_visible()
	_maybe_onboarding()

func _on_game_changed():
	_update_biome_vignette()
	_update_hud()
	_update_log()
	_update_inventory()
	_update_ability()
	_update_shop()
	_update_hint()
	_refresh_camera()
	if view3d_on and view3d != null:
		view3d.sync(game)
	if int(game.depth) != last_depth:
		wipe.color.a = 0.85
		var wtw := create_tween()
		wtw.tween_property(wipe, "color:a", 0.0, 0.5)
		_banner_floor()
	queue_redraw()
	_maybe_autosave()
	_check_achievements()
	_update_touch_visible()
	if running and not ended and int(game.talent_queue) > 0:
		_show_talents()
	elif running and not ended and game.perk_queue > 0:
		_show_perks()
	elif _perk_ui != null:
		_perk_ui.visible = false
	if game.alive == false and not ended:
		_show_end(false)
	elif game.won and not ended:
		_show_end(true)

func _on_fx(pos:Vector2i, text:String, color:Color):
	var px := Vector2(pos.x*TS + TS/2.0, pos.y*TS)
	popups.append({"pos": px, "text": text, "color": color, "life": 1.0})
	if reduced_motion:
		queue_redraw()
		return
	# red popup = the player was hit: flash the screen
	if color.r > 0.9 and color.g < 0.6:
		flash.color = Color(1,0.15,0.15,0.30)
		var tw := create_tween()
		tw.tween_property(flash, "color:a", 0.0, 0.30)
	# a small burst of particles with the moment
	var wp := Vector2(pos.x*TS + TS/2.0, pos.y*TS + TS/2.0)
	var npn := 6
	var rise := false
	if text == "slain": npn = 12
	elif text.begins_with("+"): npn = 5; rise = true
	elif text == "slide!" or text == "echo!": npn = 8
	for i in range(npn):
		var v:Vector2
		if rise: v = Vector2(randf_range(-24.0,24.0), randf_range(-80.0,-30.0))
		else:
			var a := randf()*TAU
			v = Vector2(cos(a), sin(a))*randf_range(30.0, 95.0)
		parts.append({"pos": wp, "vel": v, "life": randf_range(0.5,1.0), "col": color, "size": randf_range(2.0,4.0)})
	if text.begins_with("-") and color.r > 0.9 and color.g < 0.5:
		# a red wound: the world rocks
		if shake_on: shake = maxf(shake, 0.45)
		if pos == game.player["pos"]: hflash["p"] = 1.0
	if text.begins_with("-") and color.r > 0.9 and color.g > 0.8 and color.b < 0.5:
		# a crit: the world holds its breath for a beat
		var htw := create_tween()
		htw.set_ignore_time_scale(true)
		htw.tween_callback(func(): hitstop = 0.07)
		queue_redraw()
	if text.begins_with("-"):
		for e in game.enemies:
			if e["alive"] == false: continue
			if e["pos"] == pos:
				hflash[int(e.get("vid", -1))] = 1.0
				break
	if parts.size() > 240: parts = parts.slice(parts.size()-240)
	queue_redraw()

## One line of the run's deeds for the end screen ("" when there were none).
func _run_summary() -> String:
	var bits := []
	if not game.relics.is_empty(): bits.append("%d relics" % game.relics.size())
	if game.elite_kills > 0: bits.append("%d elites" % game.elite_kills)
	if int(game.bounties_done) > 0: bits.append("%d bounties" % game.bounties_done)
	if int(game.fairy_blessings) > 0: bits.append("%d fairy blessings" % game.fairy_blessings)
	if int(game.caravan_trades) > 0: bits.append("%d caravan trades" % game.caravan_trades)
	if int(game.kill_counts.get("mimic", 0)) > 0:
		bits.append("%d mimics" % int(game.kill_counts.get("mimic", 0)))
	if bits.is_empty(): return ""
	var line := str(bits[0])
	for i in range(1, bits.size()):
		line += (", " if i < bits.size()-1 else " and ") + str(bits[i])
	return "\n" + line.capitalize() + "."

func _show_end(won:bool):
	ended = true
	overlay.visible = true
	var tl := overlay.find_child("Title", true, false)
	if tl: tl.add_theme_color_override("font_color", Color(0.95,0.85,0.4) if won else Color(0.85,0.28,0.25))
	_fade_in(overlay)
	_update_touch_visible()
	path_queue.clear()
	if game.daily: _record_daily()
	if game.weekly: _record_weekly()
	shop_open = false
	shop_panel.visible = false
	hint_label.visible = false
	if _perk_ui != null: _perk_ui.visible = false
	var ngb := overlay.find_child("NgBtn", true, false) as Button
	if ngb != null: ngb.visible = won
	if _meta_run_counted:
		# a win screen already recorded this run (NG+ died later): stats only
		var t2 := overlay.find_child("Title", true, false)
		var s2 := overlay.find_child("Stats", true, false)
		if t2: t2.text = "YOU DIED"
		if s2:
			s2.text = "Depth %d   Level %d   Kills %d   Gold %d   NG+%d\nSeed %d" % [
				game.depth, int(game.player["level"]), game.kills, int(game.player["gold"]),
				game.ng_plus, game.seed_base] + _run_summary()
			if game.death_by != "": s2.text += "\nSlain by %s." % game.death_by
		_delete_save()
		_merge_bestiary()
		Audio.play("death")
		return
	_meta_run_counted = true
	_delete_save()
	_merge_bestiary()
	var m := _load_meta()
	m["runs"] = int(m["runs"]) + 1
	if won: m["wins"] = int(m["wins"]) + 1
	m["best_depth"] = maxi(int(m["best_depth"]), game.depth)
	m["total_kills"] = int(m["total_kills"]) + game.kills
	_save_meta(m)
	var t := overlay.find_child("Title", true, false)
	var s := overlay.find_child("Stats", true, false)
	if t: t.text = "YOU WIN!" if won else "YOU DIED"
	if s:
		var ngs := ("   NG+%d" % game.ng_plus) if game.ng_plus > 0 else ""
		s.text = "Depth %d   Level %d   Kills %d   Gold %d%s\nSeed %d" % [
			game.depth, int(game.player["level"]), game.kills, int(game.player["gold"]), ngs, game.seed_base] + _run_summary()
		if not won and game.death_by != "": s.text += "\nSlain by %s." % game.death_by
		if won:
			s.text += "\nContinue deeper? NEW GAME+ awaits — foes mightier, glory greater."
			# the true ending: every tablet read (across all runs) explains the King
			var known: Array = m.get("lore", []) as Array
			var complete := true
			for lid in DB.LORE.keys():
				if not known.has(str(lid)): complete = false
			if complete:
				s.text += "\nThe tablets told the whole story: you know why the King is hollow.\nThe depths, satisfied, let you go."
				var achv2: Array = m.get("achv", [])
				if not achv2.has("truth_seeker"):
					achv2.append("truth_seeker")
					m["achv"] = achv2
					_save_meta(m)
					_toast("[Achievement] %s — %s" % [DB.ACHIEVEMENTS["truth_seeker"]["name"],
						DB.ACHIEVEMENTS["truth_seeker"]["desc"]])
	Audio.play("death" if not won else "levelup")

func _on_ng_continue():
	if not game.won: return
	ended = false
	overlay.visible = false
	game.continue_ng_plus()
	_save_depth = -1
	_save_turn = -99
	_refresh_camera()
	_on_game_changed()

# ---------------------------------------------------------------- HUD
func _update_hud():
	if not running: return
	var p:Dictionary = game.player
	var ngt := ("" if game.ng_plus == 0 else "  NG+%d" % game.ng_plus)
	if game.daily: ngt += "  DAILY"
	elif game.weekly: ngt += "  WEEKLY"
	if game.floor_mod != "":
		ngt += "  [%s]" % DB.FLOOR_MODS[game.floor_mod]["name"].to_upper()
	info_label.text = "%s  Lv %d    Depth %d — %s  [%s]%s\nATK %d  DEF %d   Gold %d   HP %d/%d   MP %d/%d" % [
		p["name"], int(p["level"]), game.depth, game.biome["name"],
		DB.DIFFS[game.diff]["name"] if DB.DIFFS.has(game.diff) else "?", ngt,
		game.atk_total(), game.def_total(), int(p["gold"]),
		maxi(0, int(p["hp"])), int(p["maxhp"]), maxi(0, int(p["mp"])), int(p["maxmp"])]
	hp_bar.max_value = int(p["maxhp"]); hp_bar.value = maxi(0, int(p["hp"]))
	mp_bar.max_value = maxi(1, int(p["maxmp"])); mp_bar.value = maxi(0, int(p["mp"]))
	xp_bar.max_value = int(p["xp_next"]); xp_bar.value = int(p["xp"])
	# active status effects
	var st:Dictionary = p["st"]
	var parts := []
	var tags := {"poison":"PSN","burn":"BRN","freeze":"FRZ","stun":"STN",
		"regen":"REG","atkup":"ATK+","defup":"DEF+","weak":"WK"}
	for id in st.keys():
		var def:Dictionary = DB.STATUS[id]
		var s:Dictionary = st[id]
		var col:Color = def["color"]
		parts.append("[color=#%s]%s %d[/color]" % [col.to_html(false), tags.get(id, id), int(s["t"])])
	status_label.text = " ".join(parts) if not parts.is_empty() else ""

func _update_log():
	var lines := []
	var n := game.ground_log.size()
	for i in range(maxi(0, n-7), n):
		lines.append(game.ground_log[i])
	log_label.text = "\n".join(lines)

func _update_inventory():
	_hide_tip()
	var inv_was := inv_panel.visible
	inv_panel.visible = inv_open
	if inv_open and not inv_was: _fade_in(inv_panel)
	for c in inv_list.get_children():
		c.queue_free()
	if not inv_open: return
	var p:Dictionary = game.player
	# equipped
	var cursed_slot := str(p.get("cursed",""))
	for slot in ["weapon","armor","helm","gloves","pants","boots","amulet","ring"]:
		var id:String = p[slot]
		var nm := "(empty)" if id=="" else str(DB.ITEMS[id]["name"])
		if slot == cursed_slot and id != "": nm += "  [CURSED]"
		if id != "" and bool(DB.ITEMS[id].get("unique", false)): nm += "  [UNIQUE]"
		var l := _label("%s: %s" % [slot.capitalize(), nm], font_small, 9)
		var lc := Color(0.6,0.75,0.9)
		if slot == cursed_slot and id != "": lc = Color(0.9,0.35,0.4)
		elif id != "" and bool(DB.ITEMS[id].get("unique", false)): lc = Color(1.0,0.85,0.4)
		l.add_theme_color_override("font_color", lc)
		inv_list.add_child(l)
	# relics carried this run
	if not (game.relics as Array).is_empty():
		inv_list.add_child(_label("RELICS", font_small, 10, Color(1.0,0.85,0.4)))
		for rid in game.relics:
			var rl := _label("• %s — %s" % [DB.RELICS[str(rid)]["name"], DB.RELICS[str(rid)]["desc"]], font_small, 8, Color(0.85,0.75,0.5))
			rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rl.custom_minimum_size = Vector2(240, 0)
			inv_list.add_child(rl)
	if p["inv"].is_empty():
		inv_list.add_child(_label("(nothing)", font_small, 9))
		return
	# count duplicates
	var counts := {}
	for id in p["inv"]:
		counts[id] = int(counts.get(id,0)) + 1
	for id in counts:
		var row := HBoxContainer.new()
		var use := Button.new()
		var def:Dictionary = DB.ITEMS[id]
		use.text = "%s x%d" % [def["name"], int(counts[id])]
		use.add_theme_font_override("font", font_small)
		use.add_theme_font_size_override("font_size", 9)
		use.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var iid = id
		use.pressed.connect(func(): game.use_item(iid); _on_game_changed())
		use.mouse_entered.connect(func(): _show_tip(_item_blurb(iid), use))
		use.mouse_exited.connect(_hide_tip)
		if def.get("cursed", false):
			use.modulate = Color(0.85,0.5,0.95)
			use.tooltip_text = "Cursed — equipping it binds this slot"
		row.add_child(use)
		var drop := Button.new()
		drop.text = "x"
		drop.add_theme_font_override("font", font_small)
		drop.add_theme_font_size_override("font_size", 9)
		drop.pressed.connect(func(): game.drop_item(iid); _on_game_changed())
		row.add_child(drop)
		inv_list.add_child(row)

## What a thing does, in one line — the tooltip's text.
func _item_blurb(id:String) -> String:
	var d:Dictionary = DB.ITEMS.get(id, {})
	if d.is_empty(): return ""
	var bits := []
	match str(d.get("kind","")):
		"weapon":
			bits.append("Weapon — ATK +%d" % int(d.get("atk",0)))
			if int(d.get("crit",0)) > 0: bits.append("crit +%d%%" % int(d.get("crit",0)))
			if int(d.get("mp",0)) > 0: bits.append("+%d max MP" % int(d.get("mp",0)))
			if int(d.get("res_shred",0)) > 0: bits.append("shreds %d%% of resist" % int(d.get("res_shred",0)))
		"armor":
			bits.append("Armor — DEF +%d" % int(d.get("def",0)))
		"ring":
			match id:
				"ring_power": bits.append("ATK +2")
				"ring_sight": bits.append("sight +2 tiles")
				"ring_greed": bits.append("gold found +30%")
				"ring_keen": bits.append("crit +15%")
				"ring_ember": bits.append("lava cannot harm you")
				"ring_void": bits.append("negative statuses fade sooner")
				"ring_lore": bits.append("experience gained +25%")
				"ring_ward": bits.append("foes' blows land 1 point lighter")
		"potion":
			match id:
				"pot_red": bits.append("restores half your HP")
				"pot_blue": bits.append("restores 60% of your MP")
				"pot_green": bits.append("Empowered +3 for 40 turns")
				"pot_clear": bits.append("Shielded +3 for 40 turns")
				"pot_berserk": bits.append("Empowered +6 for 25 turns")
				"pot_aegis": bits.append("Shielded +6 for 25 turns")
		"torch": bits.append("lights a wide circle for 70 turns")
		"wand": bits.append("zaps the nearest foe in sight — %d dmg, range %d" % [int(d.get("dmg",0)), int(d.get("range",0))])
		"scroll": bits.append("lifts one curse from your gear")
		"scroll_map": bits.append("maps this floor")
		"scroll_blink": bits.append("teleports you to a nearby open tile")
		"shard_echo": bits.append("resets every ability cooldown at once")
		"fairy_bless": bits.append("a fairy\'s gift — heals and blesses")
		"helm","gloves","pants","boots","amulet":
			var st := []
			if int(d.get("atk",0)) > 0: st.append("ATK +%d" % int(d.get("atk",0)))
			if int(d.get("def",0)) > 0: st.append("DEF +%d" % int(d.get("def",0)))
			bits.append("%s — %s" % [str(d.get("kind","")).capitalize(), ", ".join(st) if not st.is_empty() else "plain gear"])
			if str(d.get("kind","")) == "boots": bits.append("ice cannot slide you")
	var setid := str(d.get("set",""))
	if setid != "" and DB.SETS.has(setid):
		var sd:Dictionary = DB.SETS[setid]
		bits.append("%s set %d/3 — 2pc: %s · 3pc: %s" % [sd["name"], game.set_count(setid), sd["bonus2"], sd["bonus3"]])
	if bool(d.get("unique", false)): bits.append("UNIQUE — only bosses surrender these")
	if bool(d.get("cursed", false)): bits.append("CURSED — binds the slot until cleansed")
	if str(d.get("tradeoff", "")) != "": bits.append("Trade-off — " + str(d["tradeoff"]))
	if bits.is_empty(): return str(d.get("name",""))
	return " · ".join(bits)

## What a foe is: its name, its wounds, and how hard it hits.
func _foe_blurb(ef) -> String:
	var bits := []
	var nm := str(ef.get("name","foe"))
	if bool(ef.get("final", false)): nm = "★ " + nm
	elif bool(ef.get("boss", false)): nm = "BOSS — " + nm
	elif bool(ef.get("elite", false)): nm = "elite " + nm
	bits.append("%s   HP %d/%d" % [nm, maxi(0,int(ef.get("hp",0))), int(ef.get("maxhp",0))])
	bits.append("ATK %d" % int(ef.get("atk",0)))
	if bool(ef.get("ranged", false)):
		bits.append("ranged %d (range %d)" % [int(ef.get("ranged_dmg",0)), int(ef.get("range",0))])
	if int(ef.get("res",0)) > 0: bits.append("resists %d%%" % int(ef.get("res",0)))
	if bool(ef.get("burn", false)): bits.append("strikes set you alight")
	bits.append(game.intent_text(ef))
	if str(ef.get("phase_name", "")) != "":
		bits.append("Phase — " + str(ef["phase_name"]))
	elif bool(ef.get("boss", false)) and bool(ef.get("multi_phase", false)):
		bits.append("Boss form %d/%d" % [int(ef.get("phase_index", 0)) + 1,
			DB.BOSS_PHASES.get(str(ef.get("id", "")), []).size() + 1])
	return " · ".join(bits)

## Short labels stay readable directly over a foe in the 2D view.
func _intent_tag(e:Dictionary) -> String:
	match str(e.get("intent", "")):
		"attack": return "MELEE"
		"ranged": return "RANGED"
		"flee": return "FLEE"
		"buff": return "BUFF"
		"chase": return "CHASE"
		"wander": return "WANDER"
		_: return "WAIT"

## The tooltip at the mouse, clear of the cursor.
func _show_tip_at(text:String, spos: Vector2):
	if text == "": return
	tip_label.text = text
	tip.visible = true
	var x := clampf(spos.x + 18.0, 8.0, VW - 320.0)
	var y := clampf(spos.y - 44.0, 8.0, VH - 80.0)
	tip.position = Vector2(x, y)

func _show_tip(text:String, anchor: Control):
	if text == "": return
	tip_label.text = text
	tip.visible = true
	var ar := anchor.get_global_rect()
	var y := clampf(ar.position.y, 8.0, VH - 80.0)
	tip.position = Vector2(maxf(8.0, ar.position.x - 316.0), y)

func _hide_tip():
	if tip != null: tip.visible = false

## The tooltip above a button, right-aligned to it — for the ability bar at
## the bottom of the screen, where _show_tip's left-side placement would
## hang off the edge.
func _show_tip_above(text:String, anchor: Control):
	if text == "": return
	tip_label.text = text
	tip.visible = true
	var ts := tip.get_combined_minimum_size()
	var ar := anchor.get_global_rect()
	var x := clampf(ar.position.x + ar.size.x - ts.x, 8.0, VW - ts.x - 8.0)
	var y := ar.position.y - ts.y - 10.0
	if y < 8.0: y = 8.0
	tip.position = Vector2(x, y)

func _mk_ability_icon(btn: Button) -> Control:
	var ic:Control = load("res://scripts/ability_icon.gd").new()
	ic.size = Vector2(18, 18)
	ic.position = Vector2(7, (btn.size.y - 18.0) * 0.5)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(ic)
	# the name sits right of the glyph, not under it: left-aligned text and
	# a wider left padding on each of the button's own style boxes
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb:StyleBox = btn.get_theme_stylebox(st)
		if sb is StyleBoxFlat:
			var c:StyleBoxFlat = sb.duplicate()
			c.set_content_margin(SIDE_LEFT, 32.0)
			btn.add_theme_stylebox_override(st, c)
	return ic

func _update_ability():
	if not running: return
	_ability_slot(ability_btn, ability_icon1, game.ability_key(), 0)
	_ability_slot(ability2_btn, ability_icon2, game.ability2_key(), 1)
	_ability_slot(ability3_btn, ability_icon3, game.ability3_key(), 2)
	targeting_label.visible = game.targeting
	if game.targeting:
		targeting_label.text = "FIREBALL: aim with arrows / WASD / stick — ESC or B to cancel"

## One ability button: name and mana on the face, the wait dimmed in place
## of a disabled look (the button stays hoverable so its tooltip still
## answers), and the glyph swapped for this class's ability.
func _ability_slot(btn: Button, ic: Control, ab:String, slot:int) -> void:
	if ab == "":
		btn.visible = false
		return
	btn.visible = true
	var d:Dictionary = DB.ABILITIES.get(ab, {})
	var nm := str(d.get("name", ab)).to_upper()
	var mp:int = int(d.get("mp", 0))
	if mp > 0: nm += " (%d MP)" % mp
	var cd:int = int(game.player["cd"].get(ab, 0))
	if cd > 0:
		btn.text = "%s (%d)" % [nm, cd]
		btn.modulate = Color(0.62, 0.64, 0.70)
	else:
		btn.text = nm
		btn.modulate = Color.WHITE
	if ic != null:
		ic.id = ab
		ic.modulate = btn.modulate
		ic.queue_redraw()

## The hover tooltip's text for one ability: name, what it does, cost,
## cooldown, key — and the wait left when it is not ready.
func _ability_tip(ab:String, slot:int) -> String:
	if game == null or ab == "": return ""
	var d:Dictionary = DB.ABILITIES.get(ab, {})
	if d.is_empty(): return ab
	var meta := ""
	if int(d.get("mp", 0)) > 0: meta += "%d MP · " % int(d.mp)
	meta += ("Cooldown %d turns" % int(d.cd)) if int(d.cd) > 0 else "No cooldown"
	var txt := "%s\n%s\n%s · Key %s" % [
		str(d["name"]).to_upper(), str(d["desc"]), meta,
		_binding_label(["ability", "ability2", "ability3"][slot])]
	var cd:int = int(game.player["cd"].get(ab, 0))
	if cd > 0: txt += "\nNot ready — %d turn(s) left." % cd
	return txt

func _update_shop():
	if not shop_open or game.merchant.is_empty():
		shop_panel.visible = false
		return
	_hide_tip()
	var shop_was := shop_panel.visible
	shop_panel.visible = true
	if not shop_was: _fade_in(shop_panel)
	shop_gold.text = "Your gold: %d" % int(game.player["gold"])
	if int(game.guild_disc) > 0:
		shop_gold.text += "   —  guild discount -%d%%" % int(game.guild_disc)
	for c in shop_list.get_children():
		c.queue_free()
	var stock:Array = game.merchant["stock"]
	if stock.is_empty():
		shop_list.add_child(_label("(sold out)", font_small, 9))
	else:
		shop_list.add_child(_label("CURSED WARES" if bool(game.merchant.get("cursed", false)) else "BUY",
			font_small, 10, Color(0.75,0.45,0.9) if bool(game.merchant.get("cursed", false)) else Color(0.9,0.8,0.5)))
	for i in range(stock.size()):
		var entry:Dictionary = stock[i]
		var id:String = entry["id"]
		var def:Dictionary = DB.ITEMS[id]
		var price := int(entry["price"])
		var row := HBoxContainer.new()
		var buy := Button.new()
		buy.text = "%s  —  %dg" % [def["name"], price]
		buy.add_theme_font_override("font", font_small)
		buy.add_theme_font_size_override("font_size", 9)
		buy.disabled = int(game.player["gold"]) < price
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		buy.pressed.connect(func(): _on_buy(idx))
		var bid := id
		buy.mouse_entered.connect(func(): _show_tip(_item_blurb(bid), buy))
		buy.mouse_exited.connect(_hide_tip)
		row.add_child(buy)
		shop_list.add_child(row)
	# restock: reroll the stock for gold (not the fairy's)
	if not bool(game.merchant.get("fairy", false)):
		var rcost := game.restock_cost()
		var rrow := HBoxContainer.new()
		var rb := Button.new()
		rb.text = "RESTOCK — fresh wares  —  %dg" % rcost
		rb.add_theme_font_override("font", font_small)
		rb.add_theme_font_size_override("font_size", 9)
		rb.disabled = int(game.player["gold"]) < rcost
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.pressed.connect(_on_restock)
		rrow.add_child(rb)
		shop_list.add_child(rrow)
	# purse insurance: one goblin theft paid back (not the fairy's or the dealer's)
	if not bool(game.merchant.get("fairy", false)) and not bool(game.merchant.get("dealer", false)):
		var irow := HBoxContainer.new()
		var ib := Button.new()
		if game.insured:
			ib.text = "PURSE INSURED — the writ covers your next theft"
			ib.disabled = true
		else:
			ib.text = "Insure purse — %dg" % game.insurance_cost()
			ib.disabled = int(game.player["gold"]) < game.insurance_cost()
			ib.pressed.connect(_on_insure)
		ib.add_theme_font_override("font", font_small)
		ib.add_theme_font_size_override("font_size", 9)
		ib.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		irow.add_child(ib)
		shop_list.add_child(irow)
	# training: permanent stat gains, price rises with each purchase (dealers do not train)
	if not bool(game.merchant.get("dealer", false)):
		var trow := HBoxContainer.new()
		var tc := game.train_cost()
		for kind in ["atk","def"]:
			var tb := Button.new()
			tb.text = ("Train ATK" if kind=="atk" else "Train DEF") + "  —  %dg" % tc
			tb.add_theme_font_override("font", font_small)
			tb.add_theme_font_size_override("font_size", 9)
			tb.disabled = int(game.player["gold"]) < tc
			tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var ks:String = str(kind)
			tb.pressed.connect(func(): _on_train(ks))
			trow.add_child(tb)
		shop_list.add_child(trow)
	# bounties: hunt offers and the hunts already taken
	var bcts:Array = game.merchant.get("bounties", [])
	if not bcts.is_empty():
		shop_list.add_child(_label("BOUNTIES", font_small, 10, Color(0.9,0.8,0.5)))
		for i in range(bcts.size()):
			var bentry:Dictionary = bcts[i]
			var bid := str(bentry["id"])
			var taken := false
			for bt in game.bounties_taken:
				if str(bt["id"]) == bid: taken = true; break
			var brow := HBoxContainer.new()
			var bb := Button.new()
			if taken:
				bb.text = "Slay %d %s  —  in progress" % [int(bentry["need"]), DB.ENEMIES[bid]["name"]]
				bb.disabled = true
			else:
				var ctag := ""
				if int(bentry.get("chain", 0)) > 0:
					ctag = "  (chain +%d%%)" % (int(bentry["chain"]) * 25)
				bb.text = "Take bounty: slay %d %s  —  %dg%s" % [
					int(bentry["need"]), DB.ENEMIES[bid]["name"], int(bentry["reward"]), ctag]
				var bidx := i
				bb.pressed.connect(func(): _on_take_bounty(bidx))
			bb.add_theme_font_override("font", font_small)
			bb.add_theme_font_size_override("font_size", 9)
			bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			brow.add_child(bb)
			shop_list.add_child(brow)
		for bt in game.bounties_taken:
			shop_list.add_child(_label("  %s: %d/%d  (%dg on completion)" % [
				DB.ENEMIES[str(bt["id"])]["name"], int(bt["done"]), int(bt["need"]), int(bt["reward"])],
				font_small, 8, Color(0.7,0.85,0.7)))
	# hire: two companion slots, with the second unlocked at hero level 6
	var hires:Array = game.merchant.get("hire", [])
	if not hires.is_empty():
		shop_list.add_child(_label("HIRE", font_small, 10, Color(0.9,0.8,0.5)))
		if not game.hireling.is_empty():
			shop_list.add_child(_label("Slot 1 — %s (level %d, %d/%d HP)" % [
				game.hireling["name"], int(game.hireling["level"]),
				int(game.hireling["hp"]), int(game.hireling["maxhp"])], font_small, 8, Color(0.6,0.8,1.0)))
		if not game.hireling2.is_empty():
			shop_list.add_child(_label("Slot 2 — %s (level %d, %d/%d HP)" % [
				game.hireling2["name"], int(game.hireling2["level"]),
				int(game.hireling2["hp"]), int(game.hireling2["maxhp"])], font_small, 8, Color(0.6,0.8,1.0)))
		elif not game._second_slot_unlocked():
			shop_list.add_child(_label("Slot 2 unlocks at hero level %d" % int(DB.HIRELING_SECOND_LEVEL),
				font_small, 8, Color(0.7,0.7,0.8)))
		for i in range(hires.size()):
			var hentry:Dictionary = hires[i]
			var hdef:Dictionary = DB.HIRELINGS[str(hentry["id"])]
			var hrow := HBoxContainer.new()
			var hb := Button.new()
			hb.text = "Hire %s  —  %dg" % [hdef["name"], int(hentry["price"])]
			hb.add_theme_font_override("font", font_small)
			hb.add_theme_font_size_override("font_size", 9)
			var can_hire:bool = game.hireling.is_empty() or (game.hireling2.is_empty() and game._second_slot_unlocked())
			hb.disabled = not can_hire or int(game.player["gold"]) < int(hentry["price"])
			if not can_hire:
				hb.tooltip_text = "Both companion slots are full" if not game.hireling2.is_empty() \
					else "The second companion slot unlocks at hero level %d" % int(DB.HIRELING_SECOND_LEVEL)
			hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var hidx := i
			hb.pressed.connect(func(): _on_hire(hidx))
			hrow.add_child(hb)
			shop_list.add_child(hrow)
	# sell: everything sellable in the backpack
	var counts := {}
	for iid in game.player["inv"]:
		counts[iid] = int(counts.get(iid,0)) + 1
	var sellable := false
	for iid in counts:
		if game.sell_value(str(iid)) <= 0: continue
		sellable = true
		break
	if sellable:
		shop_list.add_child(_label("SELL", font_small, 10, Color(0.9,0.8,0.5)))
		for iid in counts:
			var sv := game.sell_value(str(iid))
			if sv <= 0: continue
			var srow := HBoxContainer.new()
			var sb := Button.new()
			sb.text = "Sell %s x%d  —  %dg" % [DB.ITEMS[str(iid)]["name"], int(counts[iid]), sv]
			sb.add_theme_font_override("font", font_small)
			sb.add_theme_font_size_override("font_size", 9)
			sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var ids := str(iid)
			sb.pressed.connect(func(): _on_sell(ids))
			srow.add_child(sb)
			shop_list.add_child(srow)

func _on_buy(idx:int):
	game.shop_buy(idx)
	_on_game_changed()

func _on_restock():
	game.shop_restock()
	_on_game_changed()

func _on_insure():
	game.buy_insurance()
	_on_game_changed()

func _on_train(kind:String):
	game.do_train(kind)
	_on_game_changed()

func _on_sell(id:String):
	game.shop_sell(id)
	_on_game_changed()

func _on_hire(idx:int):
	game.hire_from_merchant(idx)
	_on_game_changed()

func _on_take_bounty(idx:int):
	game.take_bounty(idx)
	_on_game_changed()

func _update_hint():
	if not running or ended or shop_open or inv_open:
		hint_label.visible = false
		return
	var ev = game.event_near()
	if ev != null:
		match str(ev["kind"]):
			"merchant":
				hint_label.text = ("Press  F  to browse the fairy merchant's stall"
					if bool(ev.get("fairy", false)) else "Press  F  to trade with the wandering merchant")
			"cache":
				hint_label.text = "Press  F  to open the sealed cache"
			"rune":
				hint_label.text = "Press  F  to touch the watch rune"
			_:
				hint_label.text = "Press  F  to speak with the fairy"
		hint_label.visible = true
	elif game.tablet_near() != null:
		hint_label.text = "Press  F  to read the ancient tablet"
		hint_label.visible = true
	elif game.merchant_near() != null:
		hint_label.text = "Press  F  to trade with the merchant"
		hint_label.visible = true
	else:
		hint_label.visible = false

# ---------------------------------------------------------------- drawing
func _process(delta):
	if hitstop > 0.0:
		hitstop -= delta
		if hitstop <= 0.0: queue_redraw()
		return
	if shake > 0: shake = maxf(0.0, shake - delta*3.0)
	_animate_visuals(delta)
	var moved := false
	for pp in popups:
		pp["life"] = float(pp["life"]) - delta
		var np:Vector2 = pp["pos"]
		np.y -= 26.0*delta
		pp["pos"] = np
		if pp["life"] <= 0: moved = true
	if moved:
		popups = popups.filter(func(pp): return pp["life"] > 0)
	if not popups.is_empty() or shake > 0:
		queue_redraw()
	if achv_toast_t > 0:
		achv_toast_t -= delta
		achv_toast.modulate.a = clampf(achv_toast_t, 0.0, 1.0)
		if achv_toast_t <= 0: achv_toast.visible = false
	if running and not ended:
		var hfrac := clampf(float(game.player["hp"])/float(game.player["maxhp"]), 0.0, 1.0)
		if game.alive and hfrac < 0.3:
			var wpulse := 0.55 + 0.45*sin(float(Time.get_ticks_msec())*(9.0 - hfrac*16.0)/60.0)
			vred.visible = true
			vred.modulate.a = (0.3 - hfrac)/0.3 * 0.7 * wpulse
		else:
			vred.visible = false
		mini.queue_redraw()
		queue_redraw()   # the beacon, bob and embers breathe between turns
	elif select_title != null and select_panel != null and select_panel.visible:
		select_title.modulate.a = 0.80 + 0.20*sin(float(Time.get_ticks_msec())/650.0)
	_step_path(delta)
	_repeat_tick(delta)
	_poll_stick()

## The big floor banner: a boss's name, or the milestone of the descent.
func _banner_floor():
	var boss := ""
	for e in game.enemies:
		if e["alive"] == true and bool(e.get("boss", false)):
			boss = str(e["name"])
			break
	if boss == "": return
	banner.text = "--  %s  --" % boss
	banner.add_theme_color_override("font_color", Color(0.95,0.45,0.4))
	_banner_show(2.6)
	Audio.play("curse", -2.0)
	Audio.play("death", -8.0, 0.8)

func _banner_show(t: float):
	banner.visible = true
	if reduced_motion:
		banner.modulate.a = 1.0
		return
	banner.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.35)
	tw.tween_interval(t)
	tw.tween_property(banner, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func(): banner.visible = false)

## Slides everything toward its logical tile, decays lunges, steps particles
## and glides the camera. Purely cosmetic.
func _animate_visuals(delta: float):
	if not running or ended: return
	if reduced_motion:
		ply_vis = Vector2(game.player["pos"])
		if not game.hireling.is_empty(): hlr_vis = Vector2(game.hireling["pos"])
		if not game.hireling2.is_empty(): hlr2_vis = Vector2(game.hireling2["pos"])
		for e in game.enemies:
			if bool(e.get("alive", true)): foe_vis[int(e.get("vid", -1))] = Vector2(e["pos"])
		lunges.clear(); parts.clear(); dying.clear(); hflash.clear(); ghosts.clear()
		hitstop = 0.0; shake = 0.0
		cam_cur = _camera_offset(); cam_ready = true
		queue_redraw()
		return
	var moving := false
	var ppos := Vector2(game.player["pos"])
	if not vis_ready:
		ply_vis = ppos
	else:
		var np := ply_vis.move_toward(ppos, delta*14.0)
		if np.distance_to(ppos) > 2.5: ply_vis = ppos   # a blink or a descent: snap
		else: ply_vis = np
		if ply_vis != ppos: moving = true
	if not game.hireling.is_empty():
		var hpos := Vector2(game.hireling["pos"])
		if hlr_vis == Vector2.ZERO or hlr_vis.distance_to(hpos) > 2.5: hlr_vis = hpos
		else:
			var nh := hlr_vis.move_toward(hpos, delta*14.0)
			if nh != hpos: moving = true
			hlr_vis = nh
	if not game.hireling2.is_empty():
		var h2pos := Vector2(game.hireling2["pos"])
		if hlr2_vis == Vector2.ZERO or hlr2_vis.distance_to(h2pos) > 2.5: hlr2_vis = h2pos
		else:
			var nh2 := hlr2_vis.move_toward(h2pos, delta*14.0)
			if nh2 != h2pos: moving = true
			hlr2_vis = nh2
	var live := {}
	for e in game.enemies:
		var evid := int(e.get("vid", -1))
		if e["alive"] == false:
			if foe_vis.has(evid) and not dying.has(evid) and game.sees(e["pos"]):
				dying[evid] = {"pos": foe_vis[evid], "a": 1.0,
					"tint": e["tint"], "scale": float(e["scale"]), "spr": str(e.get("sprite", ""))}
			continue
		var vid := int(e.get("vid", -1))
		var epos := Vector2(e["pos"])
		if not foe_vis.has(vid):
			foe_vis[vid] = epos
			continue
		var nv:Vector2 = foe_vis[vid].move_toward(epos, delta*14.0)
		if nv.distance_to(epos) > 2.5: nv = epos
		if nv != epos: moving = true
		foe_vis[vid] = nv
		live[vid] = true
		var fr := clampf(float(e["hp"])/float(e["maxhp"]), 0.0, 1.0)
		if not ghosts.has(vid): ghosts[vid] = fr
		elif float(ghosts[vid]) > fr: ghosts[vid] = maxf(fr, float(ghosts[vid]) - delta*0.30)
		else: ghosts[vid] = fr
	for k in foe_vis.keys():
		if not live.has(k): foe_vis.erase(k)
	if not game.hireling.is_empty():
		var hfr := clampf(float(game.hireling["hp"])/float(game.hireling["maxhp"]), 0.0, 1.0)
		if not ghosts.has("h"): ghosts["h"] = hfr
		elif float(ghosts["h"]) > hfr: ghosts["h"] = maxf(hfr, float(ghosts["h"]) - delta*0.30)
		else: ghosts["h"] = hfr
	else:
		ghosts.erase("h")
	if not game.hireling2.is_empty():
		var h2fr := clampf(float(game.hireling2["hp"])/float(game.hireling2["maxhp"]), 0.0, 1.0)
		if not ghosts.has("h2"): ghosts["h2"] = h2fr
		elif float(ghosts["h2"]) > h2fr: ghosts["h2"] = maxf(h2fr, float(ghosts["h2"]) - delta*0.30)
		else: ghosts["h2"] = h2fr
	else:
		ghosts.erase("h2")
	var gk := live.duplicate()
	if not game.hireling.is_empty(): gk["h"] = true
	if not game.hireling2.is_empty(): gk["h2"] = true
	for k in ghosts.keys():
		if not gk.has(k): ghosts.erase(k)
	vis_ready = true
	var dkeys := []
	for k in dying.keys():
		var da := float(dying[k]["a"]) - delta*2.2
		if da <= 0.0: dkeys.append(k)
		else:
			dying[k]["a"] = da
			moving = true
	for k in dkeys: dying.erase(k)
	var hkeys := []
	for k in hflash.keys():
		var hv := float(hflash[k]) - delta*4.0
		if hv <= 0.0: hkeys.append(k)
		else:
			hflash[k] = hv
			moving = true
	for k in hkeys: hflash.erase(k)
	var lkeys := []
	for k in lunges.keys():
		var off:Vector2 = lunges[k].move_toward(Vector2.ZERO, delta*90.0)
		if off == Vector2.ZERO: lkeys.append(k)
		else:
			lunges[k] = off
			moving = true
	for k in lkeys: lunges.erase(k)
	var pkeep := []
	for pt in parts:
		pt["life"] = float(pt["life"]) - delta*1.7
		if float(pt["life"]) <= 0: continue
		var np2:Vector2 = pt["pos"]
		var vl:Vector2 = pt["vel"] * (1.0 - delta*2.2)
		vl.y += 26.0*delta
		np2 += vl*delta
		pt["pos"] = np2; pt["vel"] = vl
		pkeep.append(pt)
		moving = true
	parts = pkeep
	if cam_ready:
		var ct := _camera_offset()
		if ct.distance_to(cam_cur) > TS*6.0: cam_cur = ct   # a new floor: snap
		else:
			var nc := cam_cur.move_toward(ct, delta*1500.0)
			if nc != ct: moving = true
			cam_cur = nc
	else:
		cam_cur = _camera_offset()
		cam_ready = true
	if moving: queue_redraw()

## A melee blow was landed: the attacker steps toward its target and back.
func _on_lunge(from:Vector2i, to:Vector2i):
	if reduced_motion: return
	var d := Vector2(to.x - from.x, to.y - from.y)
	if d == Vector2.ZERO: return
	var key = "p"
	if Vector2(from) != Vector2(game.player["pos"]):
		for e in game.enemies:
			if e["alive"] == false: continue
			if Vector2(e["pos"]) == Vector2(from):
				key = int(e.get("vid", -1))
				break
	lunges[key] = d.normalized() * 11.0
	queue_redraw()

func _draw():
	if not running: return
	if view3d_on: return
	var cam := (cam_cur if cam_ready else _camera_offset()).round()
	if shake > 0 and shake_on:
		cam += Vector2(randf_range(-1,1), randf_range(-1,1)) * shake * 6.0

	# tiles
	for y in range(game.h):
		for x in range(game.w):
			var p := Vector2i(x,y)
			var i := y*game.w + x
			var dest := Rect2(Vector2(x,y)*TS + cam, Vector2(TS,TS))
			if not game.explored_at(p):
				draw_rect(dest, Color(0.02,0.02,0.04))
				continue
			var seen := game.sees(p)
			var at:Vector2i = game.atlas_arr[i]
			var src := Rect2(at.x*16, at.y*16, 16, 16)
			var mod := Color.WHITE if seen else Color(0.38,0.38,0.48)
			if game.type_arr[i] == DB.T.WALL:
				var wt:Color = game.biome.get("wall_tint", Color.WHITE)
				if wt != Color.WHITE: mod = mod * wt
			draw_texture_rect_region(tile_tex, dest, src, mod)
			# tint per biome
			var tint:Color = game.biome["tint"]
			if tint != Color.WHITE and seen:
				draw_rect(dest, Color(tint.r, tint.g, tint.b, 0.10))
			# lava: a pulsing molten glow over the floor tile
			if game.type_arr[i] == DB.T.LAVA:
				var lp := 0.7 + 0.3*sin(float(game.turn)*0.9 + float(x+y)*0.8)
				draw_rect(dest, Color(1.0,0.42,0.08, (0.42 if seen else 0.20) * lp))
				draw_rect(dest.grow(-TS*0.28), Color(1.0,0.75,0.2, (0.5 if seen else 0.22) * lp))
			# ice: a pale, glassy sheen
			if game.type_arr[i] == DB.T.ICE:
				draw_rect(dest, Color(0.6,0.82,1.0, (0.28 if seen else 0.13)))
				draw_line(dest.position + Vector2(3, TS*0.7), dest.position + Vector2(TS*0.55, 4.0),
					Color(0.85,0.95,1.0, (0.5 if seen else 0.2)), 1.5)
			# biome props: a sparse, deterministic fleck of local flavour
			if seen and game.type_arr[i] == DB.T.FLOOR:
				var hsh := (x*73856093) ^ (y*19349663) ^ int(game.seed_base*83492791.0)
				hsh = absi(hsh)
				if hsh % 100 < 7:
					var pr := str(game.biome.get("prop", ""))
					var ox := dest.position.x + float(hsh % 9) + 3.0
					var oy := dest.position.y + float((hsh/9) % 9) + 3.0
					var cp := Vector2(ox, oy)
					match pr:
						"pebbles":
							draw_rect(Rect2(cp, Vector2(2,2)), Color(0.45,0.45,0.5, 0.5))
							draw_rect(Rect2(cp + Vector2(5,3), Vector2(2,2)), Color(0.5,0.5,0.55, 0.45))
						"bones":
							draw_line(cp, cp + Vector2(6,2), Color(0.85,0.82,0.7, 0.5), 1.5)
							draw_circle(cp + Vector2(6,2), 1.4, Color(0.88,0.85,0.75, 0.5))
						"crystals":
							draw_polygon(PackedVector2Array([cp, cp+Vector2(2,0), cp+Vector2(1,-4)]),
							PackedColorArray([Color(0.7,0.9,1.0,0.55), Color(0.8,0.95,1.0,0.55), Color(0.9,0.98,1.0,0.6)]))
						"moss":
							draw_circle(cp, 1.6, Color(0.35,0.6,0.35, 0.4))
							draw_circle(cp + Vector2(4,2), 1.2, Color(0.3,0.55,0.32, 0.35))
						"embers":
							var ep := 0.5 + 0.5*sin(float(game.turn)*1.3 + float(hsh % 17))
							draw_circle(cp, 1.5, Color(1.0,0.55,0.15, 0.3 + 0.3*ep))

	# stairs
	var st:Vector2i = game.dungeon["stairs"]
	if game.explored_at(st):
		var dest := Rect2(Vector2(st.x,st.y)*TS + cam, Vector2(TS,TS))
		draw_texture_rect(stairs_tex, dest, false, Color.WHITE if game.sees(st) else Color(0.5,0.5,0.6))
		var spulse := 0.5 + 0.5*sin(float(Time.get_ticks_msec())/320.0)
		draw_rect(Rect2(dest.position - Vector2(3,3), dest.size + Vector2(6,6)),
			Color(0.95,0.8,0.35, 0.18 + 0.22*spulse), false, 2.0)

	# vault doors (closed ones; opened ones become floor and draw as tiles)
	for y in range(game.h):
		for x in range(game.w):
			var i2 := y*game.w + x
			if game.type_arr[i2] != DB.T.DOOR: continue
			var p2 := Vector2i(x,y)
			if not game.explored_at(p2): continue
			var dest2 := Rect2(Vector2(x,y)*TS + cam, Vector2(TS,TS))
			draw_rect(dest2, Color(0.28,0.22,0.10) if game.sees(p2) else Color(0.14,0.11,0.06))
			draw_rect(dest2.grow(-4), Color(0.72,0.56,0.2) if game.sees(p2) else Color(0.36,0.28,0.12))
			draw_rect(dest2.grow(-TS*0.3), Color(0.95,0.82,0.35) if game.sees(p2) else Color(0.45,0.40,0.20))

	# traps (hidden ones stay invisible until sprung — unless Trapmaster sees them)
	var tm := int((game.player["perks"] as Dictionary).get("trapmaster", 0)) > 0
	for tr in game.traps:
		if tr["hidden"] and not tm: continue
		var tp:Vector2i = tr["pos"]
		if not game.explored_at(tp): continue
		var o := Vector2(tp.x,tp.y)*TS + cam
		var tcol := Color(0.95,0.45,0.2,0.55) if tr["armed"] else Color(0.5,0.5,0.55,0.4)
		draw_line(o + Vector2(9,9), o + Vector2(TS-9,TS-9), tcol, 2.0)
		draw_line(o + Vector2(TS-9,9), o + Vector2(9,TS-9), tcol, 2.0)

	# shrines
	for sh in game.shrines:
		var sp:Vector2i = sh["pos"]
		if not game.explored_at(sp): continue
		var center := Vector2(sp.x,sp.y)*TS + cam + Vector2(TS/2.0, TS/2.0)
		var sseen := game.sees(sp)
		if sh["used"]:
			draw_circle(center, TS*0.24, Color(0.3,0.3,0.4,0.45))
		else:
			draw_circle(center, TS*0.44, Color(0.4,0.85,1.0,0.22) if sseen else Color(0.3,0.5,0.7,0.13))
			var r := TS*0.26
			var pts := PackedVector2Array([center+Vector2(0,-r), center+Vector2(r,0), center+Vector2(0,r), center+Vector2(-r,0)])
			draw_colored_polygon(pts, Color(0.62,0.95,1.0,0.95) if sseen else Color(0.4,0.6,0.8,0.6))

	# lore tablets (a faint slab with a pulsing rune)
	for tb in game.lore_tablets:
		var tp:Vector2i = tb["pos"]
		if not game.explored_at(tp): continue
		var tcenter := Vector2(tp.x,tp.y)*TS + cam + Vector2(TS/2.0, TS/2.0)
		var tseen := game.sees(tp)
		draw_rect(Rect2(tcenter - Vector2(TS*0.18, TS*0.26), Vector2(TS*0.36, TS*0.52)),
			Color(0.55,0.58,0.68,0.85) if tseen else Color(0.35,0.38,0.48,0.5))
		var tpulse := 0.6 + 0.4*sin(float(game.turn)*0.7 + float(tp.x)*1.3)
		draw_circle(tcenter, TS*0.09,
			Color(0.55,0.85,1.0,0.8*tpulse) if tseen else Color(0.4,0.6,0.85,0.4*tpulse))

	# merchant
	if not game.merchant.is_empty():
		var mp:Vector2i = game.merchant["pos"]
		if game.explored_at(mp):
			var mtex:Texture2D = spr.get("player_cleric", null)
			if mtex != null:
				draw_texture_rect(mtex, Rect2(Vector2(mp.x,mp.y)*TS + cam, Vector2(TS,TS)), false, Color(0.98,0.86,0.42))
			draw_circle(Vector2(mp.x,mp.y)*TS + cam + Vector2(TS/2.0, -TS*0.18), TS*0.13, Color(1.0,0.85,0.2))

	# floor events: merchants, fairies, caches and watch runes stay distinct
	for ev in game.events:
		var ep:Vector2i = ev["pos"]
		if not game.explored_at(ep): continue
		var ec := Vector2(ep.x,ep.y)*TS + cam
		var ekind := str(ev["kind"])
		if ekind == "merchant":
			var wtex:Texture2D = spr.get("player_cleric", null)
			var fairy_ev := bool(ev.get("fairy", false))
			var wtint := Color(1.0,0.7,0.95) if fairy_ev else Color(0.75,0.9,0.7)
			if wtex != null:
				draw_texture_rect(wtex, Rect2(ec, Vector2(TS,TS)), false, wtint)
			draw_circle(ec + Vector2(TS/2.0, -TS*0.18), TS*0.13,
				Color(1.0,0.8,1.0) if fairy_ev else Color(0.6,1.0,0.5))
		elif ekind == "cache":
			var ctex:Texture2D = spr.get("item_chest", null)
			if ctex != null:
				draw_texture_rect(ctex, Rect2(ec + Vector2(TS*0.12,TS*0.12), Vector2(TS*0.76,TS*0.76)),
					false, Color(0.95,0.75,0.35))
			draw_circle(ec + Vector2(TS*0.78,TS*0.22), 3.0, Color(1.0,0.85,0.25))
		elif ekind == "rune":
			var rpulse := 0.75 + 0.25*sin(float(game.turn)*0.8)
			var rcenter := ec + Vector2(TS/2.0,TS/2.0)
			draw_circle(rcenter, TS*0.30*rpulse, Color(0.35,0.65,1.0,0.25))
			draw_line(rcenter + Vector2(0,-TS*0.22), rcenter + Vector2(TS*0.18,0),
				Color(0.65,0.9,1.0,0.9), 2.0)
			draw_line(rcenter + Vector2(TS*0.18,0), rcenter + Vector2(0,TS*0.22),
				Color(0.65,0.9,1.0,0.9), 2.0)
			draw_line(rcenter + Vector2(0,TS*0.22), rcenter + Vector2(-TS*0.18,0),
				Color(0.65,0.9,1.0,0.9), 2.0)
			draw_line(rcenter + Vector2(-TS*0.18,0), rcenter + Vector2(0,-TS*0.22),
				Color(0.65,0.9,1.0,0.9), 2.0)
		else:
			var pulse := 0.75 + 0.25*sin(float(game.turn)*0.8)
			draw_circle(ec + Vector2(TS/2.0, TS/2.0), TS*0.30*pulse, Color(1.0,0.7,0.95,0.25))
			draw_circle(ec + Vector2(TS/2.0, TS/2.0), TS*0.13, Color(1.0,0.85,1.0,0.9*pulse))

	# the faint route to the hovered tile, until a click commits
	if path_queue.is_empty():
		for pt in path_preview:
			if game.explored_at(pt):
				draw_circle(Vector2(pt.x,pt.y)*TS + cam + Vector2(TS/2.0, TS/2.0), TS*0.07, Color(1,1,0.85,0.24))

	# walk path (tap-to-move)
	for pt in path_queue:
		var pp:Vector2i = pt
		if game.explored_at(pp):
			draw_circle(Vector2(pp.x,pp.y)*TS + cam + Vector2(TS/2.0, TS/2.0), TS*0.08, Color(1,1,0.7,0.5))

	# companions (both slots drawn with the foes; sliver and level mark)
	var party:Array = [game.hireling, game.hireling2]
	var hkeys := ["h", "h2"]
	for i in range(party.size()):
		var h:Dictionary = party[i]
		if h.is_empty(): continue
		var hp2:Vector2i = h["pos"]
		if not game.sees(hp2): continue
		var htex:Texture2D = spr.get(h["sprite"], null)
		if htex == null: continue
		var hvis:Vector2 = hlr_vis if i == 0 else hlr2_vis
		var hkey:String = hkeys[i]
		var hs := TS * 0.9
		var hdest := Rect2((hvis*TS + cam + (Vector2(TS,TS)-Vector2(hs,hs))/2.0).round(), Vector2(hs,hs))
		draw_texture_rect(htex, hdest, false, h["tint"])
		var hfrac := clampf(float(h["hp"])/float(h["maxhp"]), 0.0, 1.0)
		if hfrac < 1.0:
			var hbw := TS*0.8
			var hbx := hvis*TS + cam + Vector2((TS-hbw)/2.0, 2)
			draw_rect(Rect2(hbx, Vector2(hbw,4)), Color(0,0,0,0.7))
			var hgf := float(ghosts.get(hkey, hfrac))
			if hgf > hfrac + 0.001:
				draw_rect(Rect2(hbx, Vector2(hbw*hgf,4)), Color(0.95,0.9,0.5,0.65))
			draw_rect(Rect2(hbx, Vector2(hbw*hfrac,4)), Color(1.0,0.65,0.15) if cb_palette else Color(0.3,0.85,0.45))
		if int(h["level"]) > 1:
			draw_string(font_small, hvis*TS + cam + Vector2(2, TS-4),
				str(int(h["level"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.6,0.9,1.0))

	# items (explored tiles keep their loot visible, dimmed when out of sight)
	for it in game.items:
		var p:Vector2i = it["pos"]
		if not game.explored_at(p): continue
		var id:String = it["id"]
		var idef:Dictionary = DB.ITEMS[id]
		var tex:Texture2D = spr.get(idef["sprite"], null)
		if tex == null: continue
		var tint:Color = idef.get("tint", Color.WHITE)
		var s := TS*0.72
		var dest := Rect2((Vector2(p.x,p.y)*TS + cam + (Vector2(TS,TS)-Vector2(s,s))/2.0).round(), Vector2(s,s))
		draw_texture_rect(tex, dest, false, tint if game.sees(p) else tint * Color(0.55,0.55,0.65))
		# a locked chest wears a small gold clasp
		if bool(it.get("locked", false)) and game.sees(p):
			draw_circle(Vector2(p.x,p.y)*TS + cam + Vector2(TS*0.78, TS*0.24), 2.5, Color(1.0,0.85,0.3))

	# enemies (only when visible)
	for dv in dying.values():
		var dtex:Texture2D = spr.get(dv["spr"], null)
		if dtex == null: continue
		var dsz := TS * float(dv["scale"])
		var dcol:Color = dv["tint"]
		dcol.a = clampf(float(dv["a"]), 0.0, 1.0)
		var drect := Rect2((Vector2(dv["pos"])*TS + cam + (Vector2(TS,TS)-Vector2(dsz,dsz))/2.0).round(), Vector2(dsz,dsz))
		draw_texture_rect(dtex, drect, false, dcol)

	for e in game.enemies:
		if e["alive"] == false: continue
		var p:Vector2i = e["pos"]
		if not game.sees(p): continue
		var tex:Texture2D = spr.get(e["sprite"], null)
		if tex == null: continue
		var evis:Vector2 = foe_vis.get(int(e.get("vid", -1)), Vector2(p))
		var eoff:Vector2 = lunges.get(int(e.get("vid", -1)), Vector2.ZERO)
		var bob := sin(float(Time.get_ticks_msec())/450.0 + float(e.get("vid", 0))*1.7)*1.3
		var s := TS * float(e["scale"])
		var dest := Rect2((evis*TS + cam + eoff + Vector2(0, bob) + (Vector2(TS,TS)-Vector2(s,s))/2.0).round(), Vector2(s,s))
		var tintc:Color = e["tint"]
		if hflash.has(int(e.get("vid", -1))):
			tintc = tintc.lerp(Color.WHITE, float(hflash[int(e.get("vid", -1))])*0.85)
		draw_texture_rect(tex, dest, false, tintc)
		# hp sliver
		var frac := clampf(float(e["hp"])/float(e["maxhp"]), 0.0, 1.0)
		if frac < 1.0:
			var bw := TS*0.8
			var bx := evis*TS + cam + Vector2((TS-bw)/2.0, 2)
			draw_rect(Rect2(bx, Vector2(bw,4)), Color(0,0,0,0.7))
			var gf := float(ghosts.get(int(e.get("vid", -1)), frac))
			if gf > frac + 0.001:
				draw_rect(Rect2(bx, Vector2(bw*gf,4)), Color(0.95,0.9,0.5,0.65))
			draw_rect(Rect2(bx, Vector2(bw*frac,4)), Color(0.25,0.55,1.0) if cb_palette else Color(0.9,0.25,0.25))
		# status markers (small colored dots along the top edge)
		var est:Dictionary = e["st"]
		var mx := 0
		for sid in est.keys():
			var scol:Color = DB.STATUS[sid]["color"]
			draw_circle(evis*TS + cam + Vector2(TS-7 - mx*9, 7), 3.2,
				Color(scol.r, scol.g, scol.b, 0.95))
			mx += 1
			if mx >= 4: break
		# The planned action is visible without hovering, not just in the tooltip.
		var tag_col := Color.WHITE if high_contrast else Color(1.0,0.85,0.35)
		if str(e.get("intent", "")) == "attack" or str(e.get("intent", "")) == "ranged":
			tag_col = Color(1.0,0.45,0.35) if not high_contrast else Color.WHITE
		elif str(e.get("intent", "")) == "flee":
			tag_col = Color(0.45,0.75,1.0) if not high_contrast else Color.WHITE
		draw_string(font_small, evis*TS + cam + Vector2(2,-7), _intent_tag(e),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tag_col)
		if int(e.get("phase_index", 0)) > 0:
			draw_string(font_small, evis*TS + cam + Vector2(2,-17), "FORM %d" % (int(e["phase_index"])+1),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1.0,0.35,0.3))

	# player
	var pp:Vector2i = game.player["pos"]
	var ptex:Texture2D = spr.get(game.player["sprite"], null)
	if ptex:
		var poff:Vector2 = lunges.get("p", Vector2.ZERO)
		var ptint := Color.WHITE
		if hflash.has("p"): ptint = Color.WHITE.lerp(Color(1.0,0.35,0.3), float(hflash["p"])*0.8)
		draw_texture_rect(ptex, Rect2((ply_vis*TS + cam + poff).round(), Vector2(TS,TS)), false, ptint)

	# projectiles (flying shots, always drawn over the floor)
	for pr in game.projectiles:
		var prp:Vector2i = pr["pos"]
		if not game.explored_at(prp): continue
		var pcol:Color = pr["color"]
		var ctr := Vector2(prp.x,prp.y)*TS + cam + Vector2(TS/2.0, TS/2.0)
		draw_circle(ctr, TS*0.18, Color(pcol.r, pcol.g, pcol.b, 0.9))
		draw_circle(ctr, TS*0.10, Color(1,1,1,0.85))

	# targeting: faint ember rays show where the fireball would fly
	if game.targeting and game.alive:
		var tpos:Vector2i = game.player["pos"]
		var pulse := 0.75 + 0.25*sin(float(Time.get_ticks_msec())/180.0)
		for td in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var last:Vector2 = Vector2(tpos) * TS + cam + Vector2(TS/2.0, TS/2.0)
			for step in range(1, 9):
				var t:Vector2i = tpos + Vector2i(td.x*step, td.y*step)
				if not game.inb(t.x, t.y) or not game.walkable(t): break
				last = Vector2(t) * TS + cam + Vector2(TS/2.0, TS/2.0)
				var hit: Variant = game.enemy_at(t)
				if hit != null:
					draw_rect(Rect2(Vector2(t.x,t.y)*TS + cam + Vector2(2,2), Vector2(TS-4, TS-4)), Color(1.0,0.45,0.1,0.45*pulse))
					break
			draw_line(Vector2(tpos)*TS + cam + Vector2(TS/2.0, TS/2.0), last, Color(1.0,0.55,0.2,0.40*pulse), 3.0, true)
			for step in range(1, 9):
				var t:Vector2i = tpos + Vector2i(td.x*step, td.y*step)
				if not game.inb(t.x, t.y) or not game.walkable(t): break
				var a := maxf(0.0, 0.75 - step*0.06) * pulse
				var hit2: Variant = game.enemy_at(t)
				if hit2 != null: break
				var cc := Vector2(t)*TS + cam + Vector2(TS/2.0, TS/2.0)
				draw_rect(Rect2(cc - Vector2(3,3), Vector2(6,6)), Color(1.0,0.7,0.3,a))
	# the tile under the mouse: a thin promise of where a click would walk
	if hover_tile.x > -900 and game.inb(hover_tile.x, hover_tile.y) \
			and game.explored_at(hover_tile) and game.walkable(hover_tile) \
			and hover_tile != game.player["pos"]:
		var hd := Rect2(Vector2(hover_tile)*TS + cam + Vector2(1,1), Vector2(TS-2, TS-2))
		draw_rect(hd, Color(1,1,1,0.22), false, 1.0)
	# the biome's own cast of light, barely there
	var bt:Color = game.biome.get("tint", Color(1,1,1))
	if bt != Color(1,1,1):
		draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(bt.r, bt.g, bt.b, 0.06))
	# vignette: the edges of the world fall into shadow
	draw_texture_rect(vignette_tex, Rect2(Vector2.ZERO, get_viewport_rect().size), false)
	# popups
	for ppop in popups:
		var col:Color = ppop["color"]
		col.a = clampf(ppop["life"], 0.0, 1.0)
		draw_string(font_small, ppop["pos"] + cam - Vector2(14,0), ppop["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	# particles: a soft halo, a coloured core and a tiny specular spark
	for pt in parts:
		var life:float = clampf(float(pt["life"]), 0.0, 1.0)
		var center:Vector2 = pt["pos"] + cam
		var col:Color = pt["col"]
		var radius:float = maxf(1.0, float(pt["size"]) * (0.55 + 0.45 * life))
		draw_circle(center, radius * 2.0, Color(col.r, col.g, col.b, 0.10 * life))
		draw_circle(center, radius, Color(col.r, col.g, col.b, 0.88 * life))
		draw_circle(center - Vector2(0.6, 0.6), maxf(0.55, radius * 0.32),
			Color(1.0, 1.0, 1.0, 0.65 * life))

func _camera_offset() -> Vector2:
	var vp := get_viewport_rect().size
	var target := Vector2(game.player["pos"]) * TS + Vector2(TS,TS)/2.0
	var ox := target.x - vp.x/2.0
	var oy := target.y - vp.y/2.0
	ox = clampf(ox, 0, maxf(0, game.w*TS - vp.x))
	oy = clampf(oy, 0, maxf(0, game.h*TS - vp.y))
	return -Vector2(ox, oy)

func _refresh_camera():
	# The view is offset inside _draw (cam), so the node itself stays at origin.
	queue_redraw()

# ---------------------------------------------------------------- input
func _unhandled_input(event):
	# While the remapping panel is open, the next key belongs to the selected
	# action rather than to the game's normal input dispatcher.
	if remap_action != "" and event is InputEventKey and event.pressed and not event.echo:
		var remap_key := int(event.keycode)
		if remap_key == KEY_ESCAPE:
			remap_action = ""
			_show_remap_ui()
			return
		var chosen := remap_action
		if access.bind(chosen, remap_key):
			remap_action = ""
			_save_ui_settings()
			_show_remap_ui()
			_toast("Bound %s to %s" % [chosen, OS.get_keycode_string(remap_key)])
			if _help_ui != null:
				_help_ui.queue_free()
				_help_ui = null
		return
	if _remap_ui != null and _remap_ui.visible and event is InputEventKey \
			and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			remap_action = ""
			_remap_ui.visible = false
		return
	if event is InputEventMouseMotion:
		if view3d_on or not running or ended or inv_open or shop_open or pause_open or help_open: return
		var cam := cam_cur.round()
		var t := Vector2i(int(floor((event.position.x - cam.x)/float(TS))), int(floor((event.position.y - cam.y)/float(TS))))
		if t == hover_tile: return
		hover_tile = t
		# what is it? — a foe under the mouse reads out its numbers
		var ef = game.enemy_at(t)
		if ef != null and game.sees(t):
			_show_tip_at(_foe_blurb(ef), event.position)
		else:
			_hide_tip()
		# where would a click walk? — a faint route before the first step
		path_preview = [] if not path_queue.is_empty() else game.find_path(t)
		if running and not ended: queue_redraw()
		return
	if event is InputEventJoypadButton and event.pressed:
		_joy_button(int(event.button_index))
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if view3d_on: return
		if event.pressed:
			_swipe_from = event.position
		else:
			var disp:Vector2 = event.position - _swipe_from
			if disp.length() > 40.0:
				_swipe_move(disp)   # a drag: one step in the swipe's direction
			else:
				_tap_move(event.position)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k:int = event.keycode
		var action:String = access.key_action(k)
		if action == "fullscreen":
			if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			return
		if action == "view3d":
			_toggle_view3d()
			return
		# The talent cards answer to 1, 2 and 3.
		if int(game.talent_queue) > 0 and _talent_ui != null and _talent_ui.visible \
				and k >= KEY_1 and k <= KEY_3:
			var toffers: Array = game.talent_offers
			var ti := k - KEY_1
			if ti < toffers.size():
				_on_talent(str(toffers[ti]))
			return
		# The perk cards answer to 1, 2 and 3.
		if int(game.perk_queue) > 0 and _perk_ui != null and _perk_ui.visible \
				and k >= KEY_1 and k <= KEY_3:
			var offers: Array = game.perk_offers
			var pi := k - KEY_1
			if pi < offers.size():
				_on_perk(str(offers[pi]))
			return
		if ended:
			if k == KEY_ENTER or k == KEY_SPACE: get_tree().reload_current_scene()
			return
		if not running:
			return
		if pause_open:
			if action == "pause":
				pause_open = false; _set_pause_ui(false)
			elif k == KEY_S:
				_on_save_quit()
			elif k >= KEY_1 and k <= KEY_3:
				_set_slot(k - KEY_1 + 1)
				_toast("Save slot %d selected." % active_slot)
			elif k == KEY_M:
				var mon := Audio.toggle_music()
				_toast("Music %s" % ("on" if mon else "off"))
			return
		if help_open:
			if action == "pause" or action == "help": _close_help()
			return
		if shop_open:
			if action == "interact" or action == "pause" or action == "inventory":
				shop_open = false; _update_shop(); _update_hint()
			return
		if game.targeting:
			var d := _dir_from_key(k)
			if d != Vector2i.ZERO:
				game.cast_fireball(d); _on_game_changed(); shake = 0.5
			elif action == "pause":
				game.targeting = false; _update_ability(); queue_redraw()
			return
		if action == "pause":
			pause_open = true; _set_pause_ui(true); return
		if action == "inventory":
			inv_open = not inv_open; _update_inventory(); _update_hint(); return
		if action == "interact":
			_try_interact()
			return
		if action == "help":
			help_open = true; _set_help_ui(true); return
		var d := _dir_from_key(k)
		if d != Vector2i.ZERO:
			path_queue.clear()
			game.player_move(d.x, d.y)
			shake = 0.18 if d != Vector2i.ZERO else 0.0
			_on_game_changed()
			return
		if action == "wait":
			path_queue.clear()
			game.player_wait(); _on_game_changed(); return
		if action == "ability":
			game.use_ability(); _on_game_changed(); return
		if action == "ability2":
			game.use_ability2(); _on_game_changed(); return
		if action == "ability3":
			game.use_ability3(); _on_game_changed(); return

func _dir_from_key(k:int) -> Vector2i:
	return access.direction_for_action(access.key_action(k))

func _on_ability_pressed():
	if not running or ended: return
	game.use_ability()
	_on_game_changed()

func _on_ability3_pressed():
	if not running or ended: return
	game.use_ability3()
	_on_game_changed()

func _on_ability2_pressed():
	if not running or ended: return
	game.use_ability2()
	_on_game_changed()

# ---------------------------------------------------------------- touch controls
## On-screen D-pad + action buttons. Built once; shown only when a touchscreen
## is available and a run is active. Buttons reuse the keyboard action paths.
func _build_touch_ui():
	_touch_ui = Control.new()
	_touch_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_touch_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_ui.visible = false
	# 3x3 D-pad, bottom-left; center is "wait"
	var dirs := [
		["NW", -1, -1], ["N", 0, -1], ["NE", 1, -1],
		["W", -1, 0], ["·", 0, 0], ["E", 1, 0],
		["SW", -1, 1], ["S", 0, 1], ["SE", 1, 1]]
	var cell := 76
	var ox := 24
	var oy := VH - 3*cell - 28
	for i in range(dirs.size()):
		var d:Array = dirs[i]
		var b := Button.new()
		b.text = str(d[0])
		b.position = Vector2(ox + (i%3)*cell, oy + (i/3)*cell)
		b.size = Vector2(cell - 6, cell - 6)
		b.add_theme_font_size_override("font_size", 16)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		var dx := int(d[1]); var dy := int(d[2])
		b.button_down.connect(func(): _repeat_start(dx, dy))
		b.button_up.connect(_repeat_stop)
		_touch_ui.add_child(b)
	# action column, right side above the ability button
	var acts := [["F", _touch_interact], ["I", _touch_inventory], ["≡", _touch_pause]]
	for i in range(acts.size()):
		var a:Array = acts[i]
		var b := Button.new()
		b.text = str(a[0])
		b.position = Vector2(VW - 96, VH - 64 - 56 - i*56)
		b.size = Vector2(84, 48)
		b.add_theme_font_size_override("font_size", 14)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		b.pressed.connect(a[1])
		_touch_ui.add_child(b)
	ui_layer.add_child(_touch_ui)

## D-pad auto-repeat: holding a direction keeps stepping after a short delay.
var _rep_dx := 0
var _rep_dy := 0
var _rep_t := 0.0
var _rep_active := false

func _repeat_start(dx:int, dy:int):
	_touch_dir(dx, dy)
	if dx == 0 and dy == 0: return   # the wait button never repeats
	_rep_dx = dx; _rep_dy = dy; _rep_t = 0.35; _rep_active = true

func _repeat_stop():
	_rep_active = false

func _repeat_tick(delta: float):
	if not _rep_active: return
	if not running or ended or pause_open or help_open or shop_open or inv_open \
			or game.targeting or int(game.perk_queue) > 0 or int(game.talent_queue) > 0:
		_rep_active = false; return
	_rep_t -= delta
	if _rep_t > 0.0: return
	_rep_t = 0.16
	_touch_dir(_rep_dx, _rep_dy)

func _touch_dir(dx:int, dy:int):
	_rep_active = false   # any manual step cancels a held repeat
	if not running or ended or pause_open or help_open: return
	path_queue.clear()
	if shop_open: return
	if game.targeting:
		if dx != 0 or dy != 0:
			game.cast_fireball(Vector2i(dx, dy)); _on_game_changed(); shake = 0.5
		return
	if dx == 0 and dy == 0:
		game.player_wait(); _on_game_changed(); return
	game.player_move(dx, dy)
	shake = 0.18
	_on_game_changed()

func _touch_interact():
	if not running or ended or pause_open or help_open: return
	_try_interact()

## F/Y: a floor event first (fairy blessing, wandering merchant), else the shop.
func _try_interact():
	if game.event_near() != null:
		if game._event_interact():
			_on_game_changed()
			# a just-adopted wandering merchant opens its counter at once
			if not game.merchant.is_empty():
				inv_open = false
				shop_open = true
				_update_shop()
			_update_hint()
			return
	if game.tablet_near() != null:
		game.read_tablet()
		_on_game_changed()
		_update_hint()
		return
	if game.merchant_near() != null:
		inv_open = false
		shop_open = true
		_update_inventory(); _update_shop(); _update_hint()

func _touch_inventory():
	if not running or ended or pause_open or help_open or shop_open: return
	inv_open = not inv_open
	_update_inventory(); _update_hint()

func _touch_pause():
	if not running or ended: return
	pause_open = not pause_open
	_set_pause_ui(pause_open)

# ---------------------------------------------------------------- gamepad
## D-pad/stick moves (stick is edge-triggered in _process), face buttons:
## A wait, B inventory (or cancel/close), X ability, Y interact, Start pause.
func _joy_button(btn:int):
	if ended or not running: return
	match btn:
		JoyButton.JOY_BUTTON_DPAD_UP: _touch_dir(0, -1)
		JoyButton.JOY_BUTTON_DPAD_DOWN: _touch_dir(0, 1)
		JoyButton.JOY_BUTTON_DPAD_LEFT: _touch_dir(-1, 0)
		JoyButton.JOY_BUTTON_DPAD_RIGHT: _touch_dir(1, 0)
		JoyButton.JOY_BUTTON_A: _touch_dir(0, 0)
		JoyButton.JOY_BUTTON_B:
			if game.targeting:
				game.targeting = false; _update_ability(); queue_redraw()
			elif shop_open:
				shop_open = false; _update_shop(); _update_hint()
			else:
				_touch_inventory()
		JoyButton.JOY_BUTTON_X: _on_ability_pressed()
		JoyButton.JOY_BUTTON_RIGHT_SHOULDER: _on_ability2_pressed()
		JoyButton.JOY_BUTTON_Y: _touch_interact()
		JoyButton.JOY_BUTTON_START: _touch_pause()

var _stick_prev := Vector2i.ZERO

# ---------------------------------------------------------------- tap to move
## Clicking/tapping the map walks the hero there one tile per short step.
## The queue is dropped on any manual input, an overlay, or a world change.
var path_queue: Array = []
var _swipe_from := Vector2.ZERO

## A drag beyond the tap threshold: one step along the dominant axis
## (diagonals when both components are strong).
func _swipe_dir(disp: Vector2) -> Vector2i:
	var ax := absf(disp.x); var ay := absf(disp.y)
	var sx := 1 if disp.x > 0.0 else (-1 if disp.x < 0.0 else 0)
	var sy := 1 if disp.y > 0.0 else (-1 if disp.y < 0.0 else 0)
	if ax > 24.0 and ay > 24.0: return Vector2i(sx, sy)
	return Vector2i(sx, 0) if ax >= ay else Vector2i(0, sy)

func _swipe_move(disp: Vector2):
	if not running or ended or pause_open or help_open or shop_open: return
	if inv_open or game.targeting or int(game.perk_queue) > 0 or int(game.talent_queue) > 0: return
	var d := _swipe_dir(disp)
	if d == Vector2i.ZERO: return
	_touch_dir(d.x, d.y)
var path_step_t := 0.0
var path_expect := Vector2i.ZERO

func _commit_tile_path(t:Vector2i) -> bool:
	if not running or ended or pause_open or help_open or shop_open: return false
	if inv_open or game.targeting or int(game.perk_queue) > 0 or int(game.talent_queue) > 0: return false
	if not game.inb(t.x, t.y) or not game.explored_at(t): return false
	var pth:Array = game.find_path(t)
	if pth.is_empty(): return false
	path_queue = pth
	path_preview = []
	path_step_t = 0.0
	if view3d_on and view3d != null: view3d.set_route_preview(pth, t)
	return true

func _on_view3d_tile_selected(tile:Vector2i):
	_commit_tile_path(tile)

func _tap_move(spos: Vector2):
	var cam := cam_cur.round()
	var t := Vector2i(int(floor((spos.x - cam.x) / float(TS))), int(floor((spos.y - cam.y) / float(TS))))
	_commit_tile_path(t)

func _step_path(delta: float):
	if path_queue.is_empty(): return
	if not running or ended or not game.alive or pause_open or help_open or shop_open or inv_open:
		path_queue.clear(); return
	if int(game.perk_queue) > 0 or int(game.talent_queue) > 0:
		path_queue.clear(); return
	path_step_t -= delta
	if path_step_t > 0.0: return
	path_step_t = 0.13
	var t:Vector2i = path_queue[0]
	var pp:Vector2i = game.player["pos"]
	var d := t - pp
	if absi(d.x) > 1 or absi(d.y) > 1:
		path_queue.clear(); return
	if game.enemy_at(t) != null:
		path_queue.clear()
		game.player_move(d.x, d.y)
		shake = 0.18
		_on_game_changed()
		return
	if not game.walkable(t) and game.tile_at(t) != DB.T.DOOR:
		path_queue.clear(); return
	path_expect = pp + d
	game.player_move(d.x, d.y)
	if Vector2i(game.player["pos"]) != path_expect:
		path_queue.clear()   # stairs, teleport, trap or a bump ended the walk
		return
	path_queue.pop_front()
	if view3d_on and view3d != null:
		if path_queue.is_empty(): view3d.clear_route_preview()
		else: view3d.set_route_preview(path_queue, path_queue.back())
	_on_game_changed()

func _poll_stick():
	if not running or ended or pause_open or help_open or shop_open:
		_stick_prev = Vector2i.ZERO
		return
	var pads := Input.get_connected_joypads()
	if pads.is_empty(): return
	var ax := Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_X)
	var ay := Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_Y)
	var d := Vector2i.ZERO
	if absf(ax) > 0.5 or absf(ay) > 0.5:
		if absf(ax) > absf(ay): d = Vector2i(1 if ax > 0 else -1, 0)
		else: d = Vector2i(0, 1 if ay > 0 else -1)
	if d != _stick_prev:
		_stick_prev = d
		if d != Vector2i.ZERO: _touch_dir(d.x, d.y)

func _update_touch_visible():
	if _touch_ui == null: return
	_touch_ui.visible = touch_on and running and not ended

# pause / help overlays (simple full-screen labels)
var _pause_ui: Control = null
var _help_ui: Control = null

func _set_pause_ui(on:bool):
	if _pause_ui == null:
		_pause_ui = Control.new()
		_pause_ui.theme = ui_theme
		_pause_ui.size = Vector2(VW, VH)
		var d := ColorRect.new()
		d.color = Color(0,0,0,0.6)
		d.size = Vector2(VW, VH)
		_pause_ui.add_child(d)
		_pause_ui.add_child(_menu_panel(Vector2((VW - 600) / 2, 168), Vector2(600, 232), Control.new()))
		var l := _label("PAUSED\n\nESC — resume\nS — save & quit to menu\n1/2/3 — save slot\nM — music on/off\nH — help", font_small, 16)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.position = Vector2((VW - 400)/2, 190)
		_pause_ui.add_child(l)
		# the same commands as buttons, for mouse and touch
		var pb := HBoxContainer.new()
		pb.position = Vector2((VW - 560)/2, 330)
		pb.size = Vector2(560, 48)
		pb.add_theme_constant_override("separation", 12)
		pb.alignment = BoxContainer.ALIGNMENT_CENTER
		_pause_ui.add_child(pb)
		var pr := Button.new()
		pr.text = "RESUME"
		pr.custom_minimum_size = Vector2(170, 46)
		pr.pressed.connect(func(): pause_open = false; _set_pause_ui(false))
		pb.add_child(pr)
		var ps := Button.new()
		ps.name = "SaveQuitBtn"
		ps.text = "SAVE & QUIT"
		ps.custom_minimum_size = Vector2(170, 46)
		ps.pressed.connect(_on_save_quit)
		pb.add_child(ps)
		var ph := Button.new()
		ph.text = "HELP"
		ph.custom_minimum_size = Vector2(170, 46)
		ph.pressed.connect(func():
			pause_open = false
			_set_pause_ui(false)
			help_open = true
			_set_help_ui(true))
		pb.add_child(ph)
		var remap_btn := Button.new()
		remap_btn.name = "RemapBtn"
		remap_btn.text = "REMAP KEYS"
		remap_btn.position = Vector2((VW - 180) / 2, 682)
		remap_btn.size = Vector2(180, 36)
		remap_btn.pressed.connect(_show_remap_ui)
		_pause_ui.add_child(remap_btn)
		# Slot buttons are also available while paused; 1/2/3 work from the keyboard.
		var psr := HBoxContainer.new()
		psr.name = "PauseSlotRow"
		psr.position = Vector2((VW - 560) / 2, 400)
		psr.size = Vector2(560, 36)
		psr.add_theme_constant_override("separation", 8)
		_pause_ui.add_child(psr)
		var psl := _label("Slot %d" % active_slot, font_small, 10)
		psl.name = "PauseSlotLabel"
		psl.custom_minimum_size = Vector2(90, 0)
		psr.add_child(psl)
		for i in range(1, SAVE_SLOT_COUNT + 1):
			var sb := Button.new()
			sb.name = "PauseSlot_%d" % i
			sb.text = "Slot %d" % i
			sb.toggle_mode = true
			sb.button_pressed = (i == active_slot)
			sb.add_theme_font_override("font", font_small)
			sb.add_theme_font_size_override("font_size", 9)
			sb.custom_minimum_size = Vector2(120, 34)
			var selected := i
			sb.pressed.connect(func(): _set_slot(selected))
			psr.add_child(sb)
		# volume sliders: master / music / sfx
		var vb := VBoxContainer.new()
		vb.position = Vector2((VW - 440)/2, 440)
		vb.custom_minimum_size = Vector2(440, 0)
		vb.add_theme_constant_override("separation", 8)
		_pause_ui.add_child(vb)
		for row in [["Master", "vol_master"], ["Music", "vol_music"], ["SFX", "vol_sfx"]]:
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 10)
			var nl := _label(str(row[0]), font_small, 11)
			nl.custom_minimum_size = Vector2(80, 0)
			hb.add_child(nl)
			var sl := HSlider.new()
			sl.name = "Slider_" + str(row[1])
			sl.min_value = 0.0; sl.max_value = 1.0; sl.step = 0.05
			sl.custom_minimum_size = Vector2(280, 24)
			sl.value = clampf(float(Audio.get(str(row[1]))), 0.0, 1.0)
			hb.add_child(sl)
			var vl := _label("%d%%" % int(sl.value * 100.0), font_small, 11)
			vl.name = "VolLbl_" + str(row[1])
			vl.custom_minimum_size = Vector2(50, 0)
			hb.add_child(vl)
			vb.add_child(hb)
			var key := str(row[1])
			sl.value_changed.connect(func(v:float):
				match key:
					"vol_master": Audio.set_master(v)
					"vol_music": Audio.set_music_vol(v)
					"vol_sfx": Audio.set_sfx_vol(v)
				var lb := _pause_ui.find_child("VolLbl_" + key, true, false) as Label
				if lb != null: lb.text = "%d%%" % int(v * 100.0))
		# accessibility toggles
		var ab := HBoxContainer.new()
		ab.position = Vector2((VW - 650)/2, 560)
		ab.add_theme_constant_override("separation", 18)
		_pause_ui.add_child(ab)
		for row2 in [["Screen shake", "ShakeChk", "shake"], ["Colorblind palette", "CbChk", "cb"],
				["High contrast", "ContrastChk", "contrast"], ["Reduced motion", "MotionChk", "motion"]]:
			var ck := CheckButton.new()
			ck.name = str(row2[1])
			ck.text = str(row2[0])
			ck.add_theme_font_override("font", font_small)
			ck.add_theme_font_size_override("font_size", 10)
			var akey := str(row2[2])
			ck.button_pressed = shake_on if akey == "shake" else (cb_palette if akey == "cb" else (high_contrast if akey == "contrast" else reduced_motion))
			ck.toggled.connect(func(pressed:bool):
				match akey:
					"shake": shake_on = pressed
					"cb": cb_palette = pressed
					"contrast":
						high_contrast = pressed; access.high_contrast = pressed
					"motion":
						reduced_motion = pressed; access.reduced_motion = pressed
				access.text_scale = text_scale
				_save_ui_settings()
				_refresh_accessibility())
			ab.add_child(ck)
		var tsrow := HBoxContainer.new()
		tsrow.position = Vector2((VW - 400)/2, 620)
		tsrow.add_theme_constant_override("separation", 12)
		_pause_ui.add_child(tsrow)
		tsrow.add_child(_label("Text scale", font_small, 10))
		var ts := HSlider.new()
		ts.name = "TextScale"
		ts.min_value = 0.8; ts.max_value = 1.5; ts.step = 0.05
		ts.value = text_scale
		ts.custom_minimum_size = Vector2(280, 24)
		ts.value_changed.connect(func(v:float):
			text_scale = v; access.text_scale = v
			_save_ui_settings()
			_refresh_accessibility())
		tsrow.add_child(ts)
		ui_layer.add_child(_pause_ui)
		_refresh_accessibility()
	_pause_ui.visible = on

## A small modal key-binding editor. Choosing an action arms the next key;
## Escape cancels without changing the saved bindings.
func _show_remap_ui():
	if _remap_ui != null: _remap_ui.queue_free()
	_remap_ui = Control.new()
	_remap_ui.theme = ui_theme
	_remap_ui.size = Vector2(VW, VH)
	var dim := ColorRect.new()
	dim.color = Color(0,0,0,0.72)
	dim.size = Vector2(VW, VH)
	_remap_ui.add_child(dim)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 7)
	var title := _label("REMAP CONTROLS", font_big, 18, Color(0.87,0.74,0.44))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	_remap_status = _label("Choose an action, then press a key. Escape cancels.", font_small, 10)
	_remap_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_remap_status)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	for action in REMAP_ACTIONS:
		var action_id := str(action)
		var b := Button.new()
		b.text = "%s — %s" % [action_id, _binding_label(action_id)]
		b.custom_minimum_size = Vector2(360, 32)
		b.add_theme_font_override("font", font_small)
		b.add_theme_font_size_override("font_size", 9)
		b.pressed.connect(func():
			remap_action = action_id
			_remap_status.text = "Press a key for %s (Escape cancels)." % action_id)
		grid.add_child(b)
	vb.add_child(grid)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(180, 36)
	close.pressed.connect(func():
		remap_action = ""
		_remap_ui.visible = false)
	vb.add_child(close)
	_remap_ui.add_child(_menu_panel(Vector2((VW - 800) / 2, 60), Vector2(800, 0), vb))
	ui_layer.add_child(_remap_ui)
	_remap_ui.visible = true
	_refresh_accessibility()

func _set_help_ui(on:bool):
	if _help_ui == null:
		_help_ui = Control.new()
		_help_ui.theme = ui_theme
		_help_ui.size = Vector2(VW, VH)
		var d := ColorRect.new()
		d.color = Color(0,0,0,0.7)
		d.size = Vector2(VW, VH)
		_help_ui.add_child(d)
		_help_ui.add_child(_menu_panel(Vector2((VW - 980) / 2, 46), Vector2(980, 0), _help_body()))
		var close := Button.new()
		close.name = "HelpCloseBtn"
		close.text = "CLOSE"
		close.position = Vector2((VW - 180) / 2, VH - 70)
		close.size = Vector2(180, 44)
		close.pressed.connect(_close_help)
		_help_ui.add_child(close)
		ui_layer.add_child(_help_ui)
		_refresh_accessibility()
	_help_ui.visible = on

## The help screen's body: a title, a controls table on the left and the
## rules of the descent on the right, in one bordered panel.
func _help_body() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	var title := _label("HOW TO PLAY", font_big, 18, Color(0.87, 0.74, 0.44))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub := _label("Depths of the Hollow King — fifteen floors between you and the crown", font_small, 11, Color(0.62, 0.64, 0.72))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	vb.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 5)
	left.custom_minimum_size = Vector2(470, 0)
	cols.add_child(left)
	left.add_child(_menu_sec("CONTROLS"))
	for row in [
		[_binding_label("move_up") + " / " + _binding_label("move_down"), "move; other directions use their listed bindings"],
		["Click / tap", "walk to a tile; drag for a single step"],
		[_binding_label("wait"), "wait a turn"],
		[_binding_label("ability"), "first ability, or its button"],
		[_binding_label("ability2"), "second ability, or its button"],
		[_binding_label("ability3"), "third ability, or its button"],
		[_binding_label("inventory"), "inventory — click an item to use, x to drop"],
		[_binding_label("interact"), "trade, or speak to a fairy or a lore tablet"],
		[_binding_label("pause"), "pause — then S saves and quits, M toggles music"],
		[_binding_label("view3d"), "the low-poly 3D view of the same dungeon"],
		[_binding_label("fullscreen"), "fullscreen"],
		[_binding_label("help"), "this screen"],
		["Gamepad", "stick or d-pad move · A wait · B cancel · X ability · Y trade · Start pause"],
	]:
		left.add_child(_menu_key_row(row[0], row[1]))
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 7)
	right.custom_minimum_size = Vector2(420, 0)
	cols.add_child(right)
	right.add_child(_menu_sec("THE DESCENT"))
	for b in [
		"Bump into a monster to attack it.",
		"Stand on the stairs and step off to descend. Fifteen depths lie below, and the Hollow King waits above the last.",
		"Watch the floor: traps, shrines and ice all trigger underfoot.",
		"Each level-up offers three perks; at 5, 10 and 15 a talent, and at 20 your class's ultimate awakens.",
		"The merchant sells wares and hires mercenaries who fight at your side; goblins may prefer to run off with your purse.",
		"Hover an ability button to learn what it does, what it costs and where its wait lies.",
		"Die, and the run is over. Good luck.",
	]:
		var bl := _label("•  " + b, font_small, 11, Color(0.80, 0.81, 0.86))
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.custom_minimum_size = Vector2(420, 0)
		right.add_child(bl)
	var foot := _label("H, Esc or ? closes this screen", font_small, 10, Color(0.50, 0.52, 0.60))
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(foot)
	return vb

## The bordered, dark panel the menus sit in.
func _menu_panel(pos: Vector2, size: Vector2, inner: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = pos
	if size.x > 0.0: p.size = size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.10, 0.97)
	sb.border_color = Color.WHITE if high_contrast else Color(0.42, 0.36, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 18.0
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(inner)
	return p

func _menu_sec(t:String) -> Label:
	return _label(t, font_small, 12, Color(0.87, 0.74, 0.44))

## One controls row: the keys in warm colour at a fixed width, the action
## beside them, wrapping when it must.
func _menu_key_row(k:String, a:String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var kl := _label(k, font_small, 11, Color(0.93, 0.85, 0.62))
	kl.custom_minimum_size = Vector2(158, 0)
	var al := _label(a, font_small, 11, Color(0.78, 0.79, 0.85))
	al.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(kl)
	h.add_child(al)
	return h

# ---------------------------------------------------------------- 3D view (F3)
## Toggles the low-poly 3D mirror of the dungeon (scripts/view3d.gd). The 2D
## game keeps running underneath: F3 is only a different lens on the same
## state, and every key still works while it is on.
func _toggle_view3d():
	if view3d == null:
		view3d = load("res://scripts/view3d.gd").new()
		view3d.name = "View3D"
		add_child(view3d)
		view3d.tile_selected.connect(_on_view3d_tile_selected)
		view3d.reduced_motion = reduced_motion
		view3d.high_contrast = high_contrast
	view3d_on = not view3d_on
	view3d.visible = view3d_on
	if view3d_on:
		_hide_tip()
		path_preview = []
		view3d.sync(game)
	queue_redraw()
