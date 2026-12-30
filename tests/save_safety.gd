extends Node
## Focused save-safety regression test. All writes use an isolated /tmp path.

var fails := 0
var root: String = ""
var main: Node2D

func _ready():
	root = "/tmp/opencode/roguelike_save_safety_%d" % Time.get_ticks_usec()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	main.save_dir = root
	main.meta_path = root + "/meta.json"
	main.active_slot = 1

	# The original path remains slot 1, including for existing installs.
	main.save_dir = "user://"
	_check(main._slot_path(1) == Game.SAVE_PATH, "slot 1 is not the legacy path")
	main.save_dir = root
	_check(main._slot_path(1) == root + "/save.json", "isolated slot 1 path is wrong")

	main._start_run("warrior")
	await get_tree().process_frame
	_check(main.running, "run did not start")
	_check(main._has_save(), "autosave did not create a save")
	var p1: String = main._slot_path(1)
	_check(FileAccess.file_exists(p1), "legacy-named primary save is missing")

	# Two saves rotate primary -> .bak -> .bak2 without losing either version.
	main.game.turn = 10
	_check(main._save_run(), "first manual save failed")
	_check(int(_read(p1).get("turn", -1)) == 10, "primary did not save turn 10")
	_check(FileAccess.file_exists(p1 + ".bak"), "first backup was not created")
	main.game.turn = 20
	_check(main._save_run(), "second manual save failed")
	_check(int(_read(p1).get("turn", -1)) == 20, "primary did not save turn 20")
	_check(int(_read(p1 + ".bak").get("turn", -1)) == 10, "backup rotation lost turn 10")
	_check(int(_read(p1 + ".bak2").get("turn", -1)) == 0, "older backup was not rotated")
	_check(not FileAccess.file_exists(p1 + ".tmp"), "temporary save file was left behind")

	# Slots are independent; slot 1 remains untouched while slot 2 is used.
	main._set_slot(2)
	_check(main.active_slot == 2, "slot selection did not change")
	_check(main._save_run(), "slot 2 save failed")
	var p2: String = main._slot_path(2)
	_check(FileAccess.file_exists(p2), "slot 2 file is missing")
	main.game.turn = 30
	_check(main._save_run(), "slot 2 second save failed")
	_check(int(_read(p1).get("turn", -1)) == 20, "slot 2 overwrote slot 1")
	_check(int(_read(p2).get("turn", -1)) == 30, "slot 2 did not save its own state")
	main._set_slot(1)
	_check(int(main._peek_save().get("turn", -1)) == 20, "slot 1 could not be selected")

	# A corrupt primary falls back to the newest valid backup and is restored.
	var backup_turn: int = int(_read(p1 + ".bak").get("turn", -1))
	var broken := FileAccess.open(p1, FileAccess.WRITE)
	broken.store_string("{not json")
	broken.close()
	_check(int(main._peek_save().get("turn", -1)) == backup_turn, "corrupt primary did not fall back")
	main.running = false
	_check(main._load_run(), "backup load failed")
	_check(main.running and int(main.game.turn) == backup_turn, "backup state was not loaded")
	_check(not _read(p1).is_empty(), "recovered primary was not restored")

	# If every copy is corrupt, the slot is cleared rather than crashing.
	for path in [p1, p1 + ".bak", p1 + ".bak2"]:
		var f := FileAccess.open(str(path), FileAccess.WRITE)
		if f != null:
			f.store_string("broken")
			f.close()
	main.running = false
	_check(not main._load_run(), "fully corrupt save unexpectedly loaded")
	_check(not main._has_save(), "fully corrupt save was not cleared")

	# The pause-menu save button reports failure and keeps the run alive.
	main.save_dir = root
	main._start_run("warrior")
	await get_tree().process_frame
	main.pause_open = true
	main._set_pause_ui(true)
	_check(main._pause_ui.find_child("PauseSlot_2", true, false) != null, "pause slot controls are missing")
	main._set_slot(2)
	_check(main.active_slot == 2, "pause slot selection failed")
	main.save_dir = "/proc/"
	var save_quit := main._pause_ui.find_child("SaveQuitBtn", true, false) as Button
	_check(save_quit != null, "save & quit button is missing")
	if save_quit != null:
		save_quit.pressed.emit()
	_check(main.running, "failed manual save quit the run")
	_check(main.pause_open, "failed manual save closed the pause menu")
	main.save_dir = root

	_remove_tree(root)
	print("=== SAVE SAFETY DONE fails=%d ===" % fails)
	get_tree().quit(0 if fails == 0 else 1)

func _check(ok:bool, message:String):
	if not ok:
		fails += 1
		push_error("SAVE SAFETY: " + message)

func _read(path:String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	return data if typeof(data) == TYPE_DICTIONARY else {}

func _remove_tree(path:String):
	var d := DirAccess.open(path)
	if d == null: return
	for name in d.get_files():
		DirAccess.remove_absolute(path + "/" + str(name))
	for name in d.get_directories():
		_remove_tree(path + "/" + str(name))
	DirAccess.remove_absolute(path)
