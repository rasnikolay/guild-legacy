extends Node2D

const LIGHT := preload("res://features/room_details/light.svg")
const ICE := Color("#97e2f2")
const WHITE := Color("#e8ffff")
const INK := Color("#101d30")
const END := 24

var _age := END
var _loss := ""
var _broken := false


func play(loss: int, broken: bool) -> void:
	_loss = str(loss)
	_broken = broken
	_age = 0
	queue_redraw()


func seek(age: int) -> void:
	var tick := clampi(age, 0, END)
	if _age != tick:
		_age = tick
		queue_redraw()


func _draw() -> void:
	if _age == END:
		return
	if _age < 16:
		var t := _age / 16.0
		var strength := 1.0 - smoothstep(0.18, 1.0, t)
		var radius := 48.0 + 24.0 * t
		var half := Vector2(radius, radius)
		draw_texture_rect(LIGHT, Rect2(-half, half * 2.0), false, Color(ICE, 0.9 * strength))
		# An intact plate rings. A broken one scatters in two fans.
		for side: float in [-1.0, 1.0]:
			var center := Vector2.RIGHT * (16.0 - 20.0 * t)
			var spread := t * t * 38.0 if _broken else 0.0
			center.y += side * spread
			var a := PI + side * 0.62
			draw_arc(center, 21.0 + 9.0 * t, a - 0.57, a + 0.57, 14,
					Color(WHITE, strength), 3.5 * strength + 0.5, true)
			if _broken:
				for i in 3:
					var direction := Vector2.from_angle(side * (0.65 + 0.86 * i))
					var tip := direction * (10.0 + (35.0 + 12.0 * i) * t) + Vector2.DOWN * 26.0 * t * t
					var edge := direction.orthogonal() * (3.0 - t)
					draw_colored_polygon(PackedVector2Array([
						tip, tip - direction * 7.0 + edge, tip - direction * 13.0 - edge,
					]), Color(ICE, strength))
	_draw_loss()


func _draw_loss() -> void:
	# Leave the rising number from Impact on the right, even for a split hit.
	var opacity := 1.0 - smoothstep(20.0, float(END), float(_age))
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(_loss, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x
	var origin := Vector2(-24.0 - width, -33.0 - 17.0 * smoothstep(0.0, 22.0, _age)).round()
	draw_string_outline(font, origin, _loss, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, 5, Color(INK, opacity))
	draw_string(font, origin, _loss, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, Color(ICE, opacity))
	draw_badge(self, origin + Vector2(-13, -9), 0.76, opacity)


static func draw_badge(canvas: Node2D, at: Vector2, size: float, opacity: float) -> void:
	canvas.draw_set_transform(at, 0.0, Vector2.ONE * size)
	var rim := PackedVector2Array([
		Vector2(-10, -8), Vector2(0, -12), Vector2(10, -8),
		Vector2(8, 4), Vector2(0, 12), Vector2(-8, 4), Vector2(-10, -8),
	])
	canvas.draw_colored_polygon(rim.slice(0, 6), Color(0.14, 0.3, 0.41, opacity))
	canvas.draw_polyline(rim, Color(INK, opacity), 6, true)
	canvas.draw_polyline(rim, Color(ICE, opacity), 2.5, true)
	canvas.draw_line(Vector2(0, -6), Vector2(0, 6), Color(WHITE, opacity), 2, true)
	canvas.draw_set_transform(Vector2.ZERO)
