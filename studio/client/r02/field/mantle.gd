extends RefCounted

# Local +X points away from the head. All parts stay behind the shell.
const FANS := [
	preload("res://r02/field/beast/crest_arch.svg"),
	preload("res://r02/field/beast/crest_slate.svg"),
	preload("res://r02/field/beast/crest_briar.svg"),
]
const FLINT := preload("res://r02/field/beast/flint.svg")
const SPINDLE := preload("res://r02/field/beast/spindle.svg")
const SPAR := preload("res://r02/field/beast/spar.svg")
const BLADES := preload("res://r02/field/beast/blades.svg")
const KEEL := preload("res://r02/field/beast/crest_keel.svg")
const INK := Color("#121a28")
const SALT := Color("#b5f6e5")
const BRASS := Color("#fbad52")
const CHALK := Color("#fff2cd")


static func paint(canvas: Node2D, scene_id: int, anchor: Vector2, axis: Vector2,
		open: float, fold: float, large: bool, shoulder := 0.0) -> void:
	if scene_id < 0 or fold >= 0.96:
		return
	if scene_id in [8, 9]:
		var enamel := Color("#89fff1") if scene_id == 8 else Color("#ffb06a")
		blades(canvas, anchor, axis, open, fold, large, shoulder, Transform2D.IDENTITY, enamel)
		return
	var scale_factor := (1.0 if large else 0.83) * (1.0 - fold)
	canvas.draw_set_transform(anchor, (-axis).angle(), Vector2.ONE * scale_factor)
	match scene_id:
		0, 1, 2:
			# One opaque silhouette behind the carapace. No flash or
			# independent timer that could be mistaken for an attack.
			var tip := (42.0 if large else 39.0) + 3.0 * open
			canvas.draw_texture_rect(FANS[scene_id], Rect2(0, -24, tip, 48), false)
		3: _crystals(canvas, open, large)
		4:
			# Keep the winding drums rigid; only their hubs travel with the shoulders.
			var diameter := 34.0 if large else 30.0
			for side: int in [-1, 1]:
				var hub := Vector2(21 + 4 * open, side * (19 + open * 3))
				var mount := Transform2D((-axis).angle(), Vector2.ONE * scale_factor, 0.0, anchor)
				canvas.draw_set_transform_matrix(mount * Transform2D(0.3 * open * side, hub))
				canvas.draw_texture_rect(SPINDLE, Rect2(Vector2.ONE * -0.5 * diameter, Vector2.ONE * diameter), false)
		5: _horns(canvas, open, large)
		6: _vanes(canvas, open, large)
		7: canvas.draw_texture_rect(KEEL, Rect2(0, -18, 42 + 3 * open, 36), false)
	canvas.draw_set_transform(Vector2.ZERO)


# Carry the same hinge, scale and split through the floor projection.
static func blades(canvas: CanvasItem, anchor: Vector2, axis: Vector2, open: float,
		fold: float, large: bool, shoulder: float, plane: Transform2D, tint: Color) -> void:
	# Slide the hinge under the shell. Only the upper blade fans out
	# towards the dial above the shoulder. Both keep their original length.
	if not large and shoulder != 0.0:
		var inset := 4.0 + (3.0 + 10.0 * maxf(open, 0.0) if shoulder < 0.0 else 0.0)
		anchor.x -= inset * smoothstep(0.0, 0.08, absf(shoulder))
	var scale_factor := (1.0 if large else 0.83) * (1.0 - fold)
	var mount := plane * Transform2D((-axis).angle(), Vector2.ONE * scale_factor, 0.0, anchor)
	var size := Vector2(41 + 4 * open, 38 + 8 * open)
	if large:
		for side: int in [-1, 1]:
			var turn := side * (0.32 + 0.18 * open)
			canvas.draw_set_transform_matrix(mount * Transform2D(turn, Vector2.ZERO))
			canvas.draw_texture_rect(BLADES, Rect2(0, -10, size.x, 20), false, tint)
	else:
		canvas.draw_set_transform_matrix(mount)
		canvas.draw_texture_rect(BLADES, Rect2(0, -size.y * 0.5, size.x, size.y), false, tint)
	canvas.draw_set_transform(Vector2.ZERO)


static func _crystals(c: Node2D, lift: float, large: bool) -> void:
	var count := 2 if large else 1
	for i in range(-count, count + 1):
		var root := Vector2(9, i * 7)
		var tip := Vector2(40 + lift * 6 - 6 * absi(i), i * (14 + 2 * lift))
		var edge := (tip - root).normalized().orthogonal() * 6.0
		var knee := root.lerp(tip, 0.65)
		var cut := PackedVector2Array([root - edge, knee - edge, tip, knee + edge, root + edge])
		c.draw_colored_polygon(cut, Color("#317883"))
		c.draw_colored_polygon(PackedVector2Array([root, knee - edge, tip, knee]), SALT)
		c.draw_polyline(cut, INK, 1.8, true)
		c.draw_line(knee + edge * 0.58, tip, Color.WHITE, 1.3, true)


static func _horns(c: Node2D, lift: float, large: bool) -> void:
	for side: float in [-1.0, 1.0]:
		var arc := PackedVector2Array()
		for p: Vector2 in [Vector2(7, 9), Vector2(26, 13), Vector2(32, 23),
				Vector2(25, 32), Vector2(-5, 37), Vector2(18, 26), Vector2(15, 22), Vector2(6, 21)]:
			arc.append(Vector2(p.x, side * p.y).rotated(side * lift * 0.14))
		c.draw_colored_polygon(arc, Color("#9c806e"))
		c.draw_colored_polygon(PackedVector2Array([arc[2], arc[3], arc[4], arc[5]]), CHALK)
		c.draw_polyline(arc, INK, 1.9, true)
		if large:
			c.draw_line(arc[1], arc[6], INK, 4, true)
			c.draw_line(arc[1], arc[6], CHALK, 1.8, true)


static func _vanes(c: Node2D, lift: float, large: bool) -> void:
	# Two folded bronze leaves. The enamel strip belongs to the shell
	# and remains distinct from the actual guard on the heavy actor.
	for side: float in [-1, 1]:
		var root := Vector2(8, side * 4)
		var ridge := Vector2(32 if large else 27, side * (11 + 6 * lift))
		var tip := ridge + Vector2(9, side * 6)
		var rim := ridge + Vector2(-11, side * 8)
		var fan := PackedVector2Array([root, ridge - Vector2(0, side * 6), tip, rim, root])
		c.draw_colored_polygon(fan.slice(0, 4), Color("#86422f"))
		c.draw_polyline(fan, INK, 3, true)
		c.draw_line(root, tip, BRASS, 3, true)
		c.draw_line(ridge, tip, Color("#ffedb9"), 1.5, true)
		c.draw_line(root, rim, Color("#42908a"), 4, true)
