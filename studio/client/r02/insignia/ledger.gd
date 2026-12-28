extends RefCounted
## Внутри строки 24×24. Суммы, условие выдачи и доступный текст задаёт экран.
const Art := preload("res://r02/gear/art.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const INK := Color("091722")
const LIGHT := Color("ffe3a3")
const ICE := Color("adede0")
const ALERT := Color("ffae80")


static func mark(canvas: CanvasItem, at: Vector2, kind: String, forecast: bool) -> void:
	var icon: Texture2D
	match kind:
		"gold", "metal", "alloy", "xp":
			icon = Art.material(kind)
		"focus":
			icon = Marks.texture(kind)
		"danger", "choice":
			pass
		_:
			return
	var frame := Rect2(at - Vector2(11,11), Vector2(22,22))
	canvas.draw_rect(frame, INK)
	if forecast:
		# Four open corners leave gaps even at logical 1×.
		for side: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
			var tip := at + side * 10.5
			canvas.draw_polyline(PackedVector2Array([tip - Vector2(side.x * 6,0),
					tip, tip - Vector2(0,side.y * 6)]), LIGHT, 2, true)
	else:
		canvas.draw_rect(frame.grow(-0.5), ICE, false, 1.8, true)
	if icon != null:
		canvas.draw_texture_rect(icon, frame.grow(-1), false)
	elif kind == "danger":
		# Без указания типа атаки или оценки вероятности поражения.
		canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(0,-9),
				at + Vector2(9,7), at + Vector2(-9,7)]), ALERT)
		canvas.draw_line(at + Vector2(0,-4), at + Vector2(0,1), INK, 2.4, true)
		canvas.draw_circle(at + Vector2(0,4), 1.4, INK, true, -1, true)
	elif kind == "choice":
		# Two settings of the same departure share the foot of the fork.
		for sign_x: float in [-1,1]:
			var end := at + Vector2(6 * sign_x,-6)
			canvas.draw_polyline(PackedVector2Array([at + Vector2(0,8), at + Vector2(0,2),
					at + Vector2(6 * sign_x,-2), end]), LIGHT, 2.2, true)
			canvas.draw_circle(end, 2.4, LIGHT, true, -1, true)
