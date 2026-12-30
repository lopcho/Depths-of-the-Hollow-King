extends RefCounted
## Persistent accessibility and control-binding settings. The main scene owns
## the UI; this object owns validation and serialization so old settings files
## remain compatible.

const DEFAULT_BINDINGS := {
	"move_up": [KEY_UP, KEY_W, KEY_KP_8, KEY_Y],
	"move_down": [KEY_DOWN, KEY_S, KEY_KP_2, KEY_B],
	"move_left": [KEY_LEFT, KEY_A, KEY_KP_4],
	"move_right": [KEY_RIGHT, KEY_D, KEY_KP_6],
	"move_up_left": [KEY_KP_7, KEY_U],
	"move_up_right": [KEY_KP_9, KEY_O],
	"move_down_left": [KEY_KP_1, KEY_N],
	"move_down_right": [KEY_KP_3, KEY_M],
	"wait": [KEY_PERIOD, KEY_SPACE, KEY_KP_5, KEY_KP_DIVIDE],
	"ability": [KEY_Q, KEY_E],
	"ability2": [KEY_R],
	"ability3": [KEY_T],
	"interact": [KEY_F, KEY_ENTER],
	"inventory": [KEY_I, KEY_TAB],
	"help": [KEY_H, KEY_SLASH, KEY_QUESTION],
	"pause": [KEY_ESCAPE],
	"view3d": [KEY_F3],
	"fullscreen": [KEY_F11],
}

var text_scale := 1.0
var high_contrast := false
var reduced_motion := false
var bindings := {}

func _init():
	for action in DEFAULT_BINDINGS.keys():
		bindings[action] = (DEFAULT_BINDINGS[action] as Array).duplicate()

func load_data(data:Dictionary) -> void:
	text_scale = clampf(float(data.get("text_scale", 1.0)), 0.8, 1.5)
	high_contrast = bool(data.get("high_contrast", false))
	reduced_motion = bool(data.get("reduced_motion", false))
	var saved:Variant = data.get("bindings", {})
	if saved is Dictionary:
		for action in DEFAULT_BINDINGS.keys():
			var keys:Variant = (saved as Dictionary).get(action, [])
			if keys is Array and not keys.is_empty():
				var clean := []
				for key in keys:
					# JSON numbers arrive as floats even when the original key was an int.
					if typeof(key) == TYPE_INT or typeof(key) == TYPE_FLOAT:
						clean.append(int(key))
				if not clean.is_empty(): bindings[action] = clean

func snapshot() -> Dictionary:
	var saved_bindings := {}
	for action in bindings.keys():
		saved_bindings[action] = (bindings[action] as Array).duplicate()
	return {"text_scale": text_scale, "high_contrast": high_contrast,
		"reduced_motion": reduced_motion, "bindings": saved_bindings}

func key_action(keycode:int) -> String:
	for action in bindings.keys():
		if (bindings[action] as Array).has(keycode): return str(action)
	return ""

func bind(action:String, keycode:int) -> bool:
	if not DEFAULT_BINDINGS.has(action): return false
	# A key has one action; remove it from other bindings so dispatch cannot
	# become ambiguous. Other default keys for the action remain available.
	for other in bindings.keys():
		(bindings[other] as Array).erase(keycode)
	bindings[action] = [keycode]
	return true

func direction_for_action(action:String) -> Vector2i:
	match action:
		"move_up": return Vector2i(0, -1)
		"move_down": return Vector2i(0, 1)
		"move_left": return Vector2i(-1, 0)
		"move_right": return Vector2i(1, 0)
		"move_up_left": return Vector2i(-1, -1)
		"move_up_right": return Vector2i(1, -1)
		"move_down_left": return Vector2i(-1, 1)
		"move_down_right": return Vector2i(1, 1)
	return Vector2i.ZERO
