extends Node
var Game = preload("res://scripts/game.gd")
func _ready():
	var g = Game.new()
	g.new_run("warrior", 606)
	g.player["hp"] = 1
	g.traps.append({"pos": g.player["pos"], "hidden": false, "armed": true})
	print("trap pos ", g.traps[0]["pos"], " player ", g.player["pos"])
	g._trap_at(g.player["pos"])
	print("hp ", g.player["hp"], " alive ", g.alive, " cause ", g.death_by, " traps left ", g.traps.size())
	get_tree().quit()
