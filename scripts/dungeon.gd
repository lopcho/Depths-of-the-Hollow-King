extends RefCounted
class_name DungeonGen
## Procedural rooms+corridors dungeon generator.

const W := 46
const H := 32

static func generate(depth:int, seed_val:int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var biome := DB.biome_for(depth)

	var type := []          # w*h ints
	var atlas := []         # w*h Vector2i
	type.resize(W*H); atlas.resize(W*H)
	for i in range(W*H):
		type[i] = DB.T.WALL
		atlas[i] = Vector2i.ZERO

	var idx := func(x:int,y:int)->int: return y*W + x
	var inb := func(x:int,y:int)->bool: return x>=0 and y>=0 and x<W and y<H

	# --- place rooms ---
	var rooms:Array[Rect2i] = []
	var tries := 0
	var target := 8 + rng.randi_range(0,3)
	while rooms.size() < target and tries < 200:
		tries += 1
		var rw := rng.randi_range(5,9)
		var rh := rng.randi_range(4,7)
		var rx := rng.randi_range(1, W-rw-2)
		var ry := rng.randi_range(1, H-rh-2)
		var r := Rect2i(rx,ry,rw,rh)
		var ok := true
		for o in rooms:
			if r.grow(1).intersects(o): ok = false; break
		if ok: rooms.append(r)

	# --- carve rooms ---
	for r in rooms:
		for y in range(r.position.y, r.position.y+r.size.y):
			for x in range(r.position.x, r.position.x+r.size.x):
				type[idx.call(x,y)] = DB.T.FLOOR

	# --- connect with L corridors (chain) ---
	for i in range(1, rooms.size()):
		var a := _center(rooms[i-1], rng)
		var b := _center(rooms[i], rng)
		_carve_corridor(type, idx, inb, a, b, rng)

	# --- start & stairs ---
	var start := _center(rooms[0], rng)
	var stairs := start
	var best := -1.0
	for r in rooms:
		var c := _center(r, rng)
		var d := float(abs(c.x-start.x) + abs(c.y-start.y))
		if d > best: best = d; stairs = c

	# --- vault room: a locked 3x3 chamber with one door, carved into a
	# room corner. Skipped when it would break connectivity (BFS-checked). ---
	var vault := {}
	if rooms.size() >= 3:
		var candidates := []
		for ri in range(1, rooms.size()):
			var rc:Rect2i = rooms[ri]
			if rc.size.x >= 6 and rc.size.y >= 5: candidates.append(ri)
		if not candidates.is_empty():
			var chosen:Rect2i = rooms[candidates[rng.randi_range(0, candidates.size()-1)]]
			var res := _carve_vault(type, idx, inb, chosen, rng)
			if not res.is_empty():
				if _reachable(type, idx, inb, start, stairs):
					vault = res
				else:
					# the vault would cut the floor in two — put it back
					for ci in res["changed"]:
						type[int(ci)] = int(res["changed"][ci])

	# --- lava pools: from depth 6, small flows inside rooms (never on the
	# start or stairs; corridors stay clear so nothing is ever walled off) ---
	if depth >= 6 and rooms.size() >= 2:
		var npools := rng.randi_range(1, 3)
		for pi in range(npools):
			var rc:Rect2i = rooms[1 + rng.randi_range(0, rooms.size()-2)]
			var ox := rng.randi_range(rc.position.x, rc.position.x + rc.size.x - 2)
			var oy := rng.randi_range(rc.position.y, rc.position.y + rc.size.y - 2)
			for yy in range(oy, oy+2):
				for xx in range(ox, ox+2):
					var li:int = idx.call(xx,yy)
					if type[li] != DB.T.FLOOR: continue
					var lc := Vector2i(xx,yy)
					if lc == start or lc == stairs: continue
					type[li] = DB.T.LAVA

	# --- ice patches: from depth 8, slick sheets inside rooms (never on the
	# start or stairs; corridors stay clear so nothing is ever walled off) ---
	if depth >= 8 and rooms.size() >= 2:
		var npatches := rng.randi_range(1, 2)
		for pi in range(npatches):
			var rc:Rect2i = rooms[1 + rng.randi_range(0, rooms.size()-2)]
			var ox := rng.randi_range(rc.position.x, rc.position.x + rc.size.x - 2)
			var oy := rng.randi_range(rc.position.y, rc.position.y + rc.size.y - 2)
			for yy in range(oy, oy+2):
				for xx in range(ox, ox+2):
					var ii:int = idx.call(xx,yy)
					if type[ii] != DB.T.FLOOR: continue
					var ic := Vector2i(xx,yy)
					if ic == start or ic == stairs: continue
					type[ii] = DB.T.ICE

	# --- assign atlases ---
	var fpool:Array = DB.ATLAS[biome["floor"]]
	var wpool:Array = DB.ATLAS[biome["wall"]]
	for y in range(H):
		for x in range(W):
			var i:int = idx.call(x,y)
			if type[i] == DB.T.FLOOR or type[i] == DB.T.LAVA or type[i] == DB.T.ICE:
				atlas[i] = fpool[rng.randi_range(0, fpool.size()-1)]
			else:
				atlas[i] = wpool[rng.randi_range(0, wpool.size()-1)]

	return {
		"w": W, "h": H, "type": type, "atlas": atlas,
		"biome": biome, "start": start, "stairs": stairs, "rooms": rooms,
		"vault": vault,
	}

static func _center(r:Rect2i, rng:RandomNumberGenerator) -> Vector2i:
	return Vector2i(rng.randi_range(r.position.x, r.position.x+r.size.x-1),
					rng.randi_range(r.position.y, r.position.y+r.size.y-1))

## Carves a 3x3 vault with a ring of walls and one door into a room corner.
## Returns {"door": Vector2i, "cells": [interior cells], "changed": {i: oldtype}}
## or {} when the room is too small. The caller must revert "changed" if the
## result breaks connectivity.
static func _carve_vault(type:Array, idx:Callable, inb:Callable, r:Rect2i, rng:RandomNumberGenerator) -> Dictionary:
	if r.size.x < 6 or r.size.y < 5: return {}
	# a 4x4 block in one of the room's corners
	var corners := [
		Vector2i(r.position.x, r.position.y),
		Vector2i(r.position.x + r.size.x - 4, r.position.y),
		Vector2i(r.position.x, r.position.y + r.size.y - 4),
		Vector2i(r.position.x + r.size.x - 4, r.position.y + r.size.y - 4),
	]
	var b:Vector2i = corners[rng.randi_range(0, corners.size()-1)]
	var changed := {}
	var cells := []
	for y in range(b.y, b.y+4):
		for x in range(b.x, b.x+4):
			if not inb.call(x,y): return {}
			var i:int = idx.call(x,y)
			changed[i] = type[i]
			var interior := x >= b.x+1 and x <= b.x+3 and y >= b.y+1 and y <= b.y+3
			if interior:
				type[i] = DB.T.FLOOR
				cells.append(Vector2i(x,y))
			else:
				type[i] = DB.T.WALL
	# the door sits on the ring side facing the room's interior
	var options := []
	if b.x == r.position.x:
		options.append(Vector2i(b.x+3, b.y+1)); options.append(Vector2i(b.x+3, b.y+2))
	else:
		options.append(Vector2i(b.x, b.y+1)); options.append(Vector2i(b.x, b.y+2))
	if b.y == r.position.y:
		options.append(Vector2i(b.x+1, b.y+3)); options.append(Vector2i(b.x+2, b.y+3))
	else:
		options.append(Vector2i(b.x+1, b.y)); options.append(Vector2i(b.x+2, b.y))
	var door:Vector2i = options[rng.randi_range(0, options.size()-1)]
	type[idx.call(door.x,door.y)] = DB.T.DOOR
	return {"door": door, "cells": cells, "changed": changed}

## Breadth-first reachability over floor tiles.
static func _reachable(type:Array, idx:Callable, inb:Callable, a:Vector2i, b:Vector2i) -> bool:
	if a == b: return true
	var seen := {}
	var queue := [a]
	seen[idx.call(a.x,a.y)] = true
	while not queue.is_empty():
		var c:Vector2i = queue.pop_front()
		for d in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1)]:
			var n:Vector2i = c + d
			if not inb.call(n.x,n.y): continue
			var ni:int = idx.call(n.x,n.y)
			if seen.has(ni): continue
			if type[ni] != DB.T.FLOOR: continue
			seen[ni] = true
			if n == b: return true
			queue.append(n)
	return false

static func _carve_corridor(type:Array, idx:Callable, inb:Callable, a:Vector2i, b:Vector2i, rng:RandomNumberGenerator):
	var x := a.x
	var y := a.y
	var horiz_first := rng.randf() < 0.5
	if horiz_first:
		while x != b.x:
			type[idx.call(x,y)] = DB.T.FLOOR
			x += 1 if b.x > x else -1
		while y != b.y:
			type[idx.call(x,y)] = DB.T.FLOOR
			y += 1 if b.y > y else -1
	else:
		while y != b.y:
			type[idx.call(x,y)] = DB.T.FLOOR
			y += 1 if b.y > y else -1
		while x != b.x:
			type[idx.call(x,y)] = DB.T.FLOOR
			x += 1 if b.x > x else -1
	type[idx.call(b.x,b.y)] = DB.T.FLOOR