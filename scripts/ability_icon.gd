extends Control
## The glyph on an ability button: one small vector drawing per ability id,
## drawn in _draw so the project carries no icon files. main.gd sets `id`
## from the game state and calls queue_redraw() after changing it. The canvas
## is 18x18 pixels; every drawing is a handful of lines, circles and
## polygons in the ability's colour.

var id := ""

func _draw() -> void:
	var center := Vector2(9, 9)
	draw_circle(center, 8.4, Color(0.035, 0.045, 0.075, 0.30))
	draw_arc(center, 7.9, 0.0, TAU, 40, Color(0.55, 0.65, 0.80, 0.16), 1.0, true)
	match id:
		"power_strike":
			var c := Color(0.82, 0.86, 0.95)
			_stroke(PackedVector2Array([Vector2(4, 14), Vector2(13, 4)]), c, 2.0)
			_stroke(PackedVector2Array([Vector2(6, 6), Vector2(12, 12)]), Color(0.65, 0.72, 0.85), 1.8)
			_dot(Vector2(4.5, 13.5), 1.4, c)
			draw_line(Vector2(11.7, 5.3), Vector2(13, 4), Color(1, 1, 1, 0.8), 1.0, true)
		"fireball":
			_shape(PackedVector2Array([Vector2(2, 16), Vector2(6, 9), Vector2(9, 13)]), Color(0.85, 0.32, 0.10))
			_dot(Vector2(10.5, 8), 3.4, Color(1.0, 0.55, 0.16))
			_dot(Vector2(10.5, 8), 1.5, Color(1.0, 0.90, 0.45))
			draw_circle(Vector2(4, 5), 0.8, Color(1.0, 0.65, 0.20, 0.8))
		"poison":
			var c := Color(0.49, 0.78, 0.31)
			_shape(PackedVector2Array([Vector2(9, 2.5), Vector2(5.4, 10), Vector2(9, 15), Vector2(12.6, 10)]), c)
			draw_circle(Vector2(7.5, 10), 1.0, Color(1, 1, 1, 0.35))
			draw_circle(Vector2(12, 14), 1.0, Color(0.35, 0.65, 0.25, 0.8))
		"mend":
			var c := Color(1.0, 0.85, 0.54)
			_shape(PackedVector2Array([Vector2(7.4, 3), Vector2(10.6, 3), Vector2(10.6, 7.4),
				Vector2(15, 7.4), Vector2(15, 10.6), Vector2(10.6, 10.6), Vector2(10.6, 15),
				Vector2(7.4, 15), Vector2(7.4, 10.6), Vector2(3, 10.6), Vector2(3, 7.4), Vector2(7.4, 7.4)]), c)
			draw_rect(Rect2(8.2, 4, 1.2, 10), Color(1, 1, 1, 0.35))
		"volley":
			var c := Color(0.82, 0.86, 0.95)
			var start := Vector2(9, 15)
			for t in [Vector2(4, 6), Vector2(9, 4), Vector2(14, 6)]:
				var target:Vector2 = t
				var direction := (target - start).normalized()
				var side := direction.orthogonal()
				_stroke(PackedVector2Array([start, target]), c, 1.4)
				_shape(PackedVector2Array([target, target - direction * 3.0 + side * 1.5,
					target - direction * 3.0 - side * 1.5]), c)
		"flurry":
			var c := Color(0.92, 0.93, 0.96)
			_stroke(PackedVector2Array([Vector2(4, 12), Vector2(10, 4)]), c, 1.8)
			_stroke(PackedVector2Array([Vector2(8, 14), Vector2(14, 6)]), c, 1.8)
			draw_line(Vector2(5, 10), Vector2(8, 13), Color(0.65, 0.72, 0.85), 1.4, true)
			draw_line(Vector2(9, 12), Vector2(12, 15), Color(0.65, 0.72, 0.85), 1.4, true)
		"bulwark":
			var c := Color(0.50, 0.66, 0.85)
			_shape(PackedVector2Array([Vector2(9, 2), Vector2(15, 4.5), Vector2(15, 9),
				Vector2(9, 16), Vector2(3, 9), Vector2(3, 4.5)]), c)
			_stroke(PackedVector2Array([Vector2(9, 4), Vector2(9, 13)]), Color(0.20, 0.28, 0.40), 1.2)
			draw_circle(Vector2(6, 6), 0.8, Color(0.85, 0.92, 1.0))
			draw_circle(Vector2(12, 6), 0.8, Color(0.85, 0.92, 1.0))
		"spark":
			_shape(PackedVector2Array([Vector2(10, 1), Vector2(5, 10), Vector2(8, 10),
				Vector2(6, 17), Vector2(13, 7), Vector2(9, 7)]), Color(1.0, 0.88, 0.29))
			_shape(PackedVector2Array([Vector2(10, 4), Vector2(7, 10), Vector2(9, 10),
				Vector2(8, 13), Vector2(11, 8), Vector2(9, 8)]), Color(1.0, 0.98, 0.72))
		"smoke":
			var c := Color(0.60, 0.63, 0.68, 0.82)
			draw_circle(Vector2(6, 11), 3.4, c)
			draw_circle(Vector2(11.5, 10.5), 3.8, c)
			draw_circle(Vector2(8.5, 6.5), 3.0, c)
			draw_arc(Vector2(8.5, 9), 5.8, PI * 0.15, PI * 0.85, 16, Color(0.85, 0.88, 0.92, 0.35), 1.0, true)
		"purge":
			var c := Color(1.0, 0.96, 0.80)
			_stroke(_ring(9, 9, 4.6, 12), c, 1.4)
			for a in range(4):
				var d := Vector2.RIGHT.rotated(a * PI * 0.5 + PI * 0.25)
				_stroke(PackedVector2Array([center + d * 6.0, center + d * 8.0]), c, 1.4)
			_dot(center, 1.2, c)
		"triple":
			var c := Color(0.82, 0.86, 0.95)
			for y in [3.5, 8.0, 12.5]:
				_stroke(PackedVector2Array([Vector2(3, y + 2), Vector2(12, y + 2)]), c, 1.4)
				_shape(PackedVector2Array([Vector2(15, y + 2), Vector2(10, y), Vector2(10, y + 4)]), c)
		"palm":
			var c := Color(0.91, 0.76, 0.60)
			_shape(PackedVector2Array([Vector2(5, 10), Vector2(13, 10), Vector2(14, 14),
				Vector2(9, 16), Vector2(4, 14)]), c)
			for i in range(4):
				var x := 5.4 + i * 2.1
				_stroke(PackedVector2Array([Vector2(x, 10), Vector2(x, 4 + absf(i - 1.5) * 0.8)]), c, 1.5)
			draw_line(Vector2(6, 12), Vector2(12, 12), Color(0.65, 0.45, 0.35, 0.65), 1.0, true)
		"grit":
			var c := Color(1.0, 0.60, 0.35)
			_stroke(PackedVector2Array([Vector2(5, 10), Vector2(9, 5), Vector2(13, 10)]), c, 2.0)
			_stroke(PackedVector2Array([Vector2(5, 14), Vector2(13, 14)]), c, 1.6)
		"frost":
			var c := Color(0.60, 0.85, 1.0)
			for i in range(6):
				var d := Vector2.RIGHT.rotated(i * TAU / 6.0)
				var side := d.orthogonal()
				_stroke(PackedVector2Array([center + d * 2.0, center + d * 7.0]), c, 1.3)
				_stroke(PackedVector2Array([center + d * 4.5 + side * 1.5, center + d * 4.5,
					center + d * 4.5 - side * 1.5]), c, 1.1)
		"vanish":
			var c := Color(0.71, 0.54, 0.88)
			for k in range(6):
				_stroke(_ring(9, 9, 5.4, 3, k * 60.0, k * 60.0 + 40.0), c, 1.4)
			draw_circle(center, 1.2, Color(0.85, 0.70, 1.0, 0.65))
		"hymn":
			var c := Color(1.0, 0.93, 0.66)
			_dot(Vector2(6.5, 13), 2.4, c)
			_stroke(PackedVector2Array([Vector2(8.9, 13), Vector2(8.9, 3.5)]), c, 1.5)
			_shape(PackedVector2Array([Vector2(8.9, 3.5), Vector2(14, 5.5), Vector2(8.9, 7.5)]), c)
		"cripple":
			var c := Color(0.62, 0.78, 0.55)
			_stroke(PackedVector2Array([Vector2(4, 5), Vector2(9, 10)]), c, 1.6)
			_stroke(PackedVector2Array([Vector2(11, 12), Vector2(13, 14)]), c, 1.6)
			_shape(PackedVector2Array([Vector2(13.5, 13.5), Vector2(9, 12.5), Vector2(12.5, 9)]), c)
			_stroke(PackedVector2Array([Vector2(7, 14), Vector2(9, 16), Vector2(11, 14)]), c, 1.4)
		"still":
			var c := Color(0.44, 0.85, 0.78)
			for dy in [0.0, 5.0]:
				_stroke(PackedVector2Array([Vector2(3, 7 + dy), Vector2(6, 5.5 + dy),
					Vector2(9, 7 + dy), Vector2(12, 5.5 + dy), Vector2(15, 7 + dy)]), c, 1.5)
		_:
			draw_arc(center, 4.0, 0.0, TAU, 24, Color(0.65, 0.65, 0.75), 1.4, true)
			draw_circle(center, 1.4, Color(0.65, 0.65, 0.75))

## Points on a circle (or an arc between two degrees), for rings and dashes.
func _ring(cx: float, cy: float, r: float, n: int,
		a0: float = 0.0, a1: float = 360.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var span := a1 - a0
	var steps := n if a1 - a0 >= 360.0 else n
	for i in range(steps + 1):
		var a := deg_to_rad(a0 + span * float(i) / float(steps))
		pts.append(Vector2(cx, cy) + Vector2.RIGHT.rotated(a) * r)
	return pts

## Dark under-strokes keep the tiny glyphs readable on bright buttons.
func _stroke(points: PackedVector2Array, color: Color, width: float = 1.5) -> void:
	if points.size() < 2: return
	draw_polyline(points, Color(0.025, 0.035, 0.06, 0.78), width + 1.1, true)
	draw_polyline(points, color, width, true)

## Filled vector shapes get a fine outline instead of a flat silhouette.
func _shape(points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3: return
	draw_colored_polygon(points, color)
	var outline := points.duplicate()
	outline.append(points[0])
	draw_polyline(outline, Color(0.025, 0.035, 0.06, 0.72), 1.0, true)

## A small highlight gives circles and gems a polished, dimensional finish.
func _dot(center: Vector2, radius: float, color: Color) -> void:
	draw_circle(center, radius + 0.8, Color(0.025, 0.035, 0.06, 0.72))
	draw_circle(center, radius, color)
	if radius >= 1.2:
		draw_circle(center - Vector2(radius * 0.22, radius * 0.22), maxf(0.45, radius * 0.25),
			Color(1, 1, 1, 0.42))