extends RefCounted
class_name FOV
## Simple ray-cast field of view with wall blocking.

static func compute(type:Array, w:int, h:int, ox:int, oy:int, radius:int) -> Array:
	var vis := []
	vis.resize(w*h)
	for i in range(w*h): vis[i] = false
	for dy in range(-radius, radius+1):
		for dx in range(-radius, radius+1):
			if dx*dx + dy*dy > radius*radius: continue
			var x := ox+dx
			var y := oy+dy
			if x<0 or y<0 or x>=w or y>=h: continue
			if _los(type, w, h, ox, oy, x, y):
				vis[y*w+x] = true
	return vis

static func _los(type:Array, w:int, h:int, x0:int,y0:int, x1:int,y1:int) -> bool:
	# Bresenham; blocked if a wall or closed door is strictly between (target itself ok)
	var dx := absi(x1-x0)
	var dy := absi(y1-y0)
	var sx := 1 if x1>x0 else -1
	var sy := 1 if y1>y0 else -1
	var err := dx-dy
	var x := x0
	var y := y0
	while !(x==x1 and y==y1):
		var e2 := err*2
		if e2 > -dy: err -= dy; x += sx
		if e2 <  dx: err += dx; y += sy
		if x==x1 and y==y1: break
		if type[y*w+x] != DB.T.FLOOR:
			return false
	return true