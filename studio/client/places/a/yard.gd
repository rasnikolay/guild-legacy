extends Node2D

# The parent supplies the same time and weather as the surrounding buildings.
const SHOP := preload("res://places/a/workshop.svg")
const GLOW := preload("res://features/room_details/light.svg")
const ORIGIN := Vector2(922, 198)
const IRON := Color("#20242b")
const EMBER := Color("#ff9a42")
const ANVIL := Vector2(88, 136)
var _time := 0.0
var _sun := 1.0
var _rain := 0.0
var _wind := 0.0


func set_environment(seconds: float, sky: Vector3) -> void:
	_time = seconds
	_sun = sky.x
	_rain = sky.y
	_wind = sky.z
	queue_redraw()


func _draw() -> void:
	var day := _sun * (1.0 - 0.54 * _rain)
	var shade := Color("#6582a6").lerp(Color.WHITE, day)
	_flock(day)
	_smoke(day)
	draw_set_transform(ORIGIN)
	draw_texture_rect(SHOP, Rect2(0, 0, 240, 180), false, shade)
	_fire(day)
	_smith(shade)
	_banner(shade)
	draw_set_transform(Vector2.ZERO)
	_wet_stone(day)


func _flock(day: float) -> void:
	for i in 4:
		var age := fposmod(_time / 27.0 + 0.018 * i, 1.0)
		var flap := sin(9.0 * _time + i * 0.9)
		var at := Vector2(1010.0 - 430.0 * age, 93.0 + 18.0 * sin(TAU * age) + i * 5.0)
		var opacity := day * smoothstep(0.0, 0.16, age) * (1.0 - smoothstep(0.8, 1.0, age))
		var wing := PackedVector2Array([at + Vector2(-7, -4 * flap), at + Vector2(-3, -2),
				at, at + Vector2(3, -1), at + Vector2(6, -3 * flap)])
		draw_polyline(wing, Color(IRON, opacity), 1.4, true)


func _smoke(day: float) -> void:
	var mouth := ORIGIN + Vector2(166, 6)
	var tone := Color("#9eaab6").lerp(Color("#544e49"), day)
	for i in 12:
		var age := fposmod(_time * 0.19 + i / 12.0, 1.0)
		var shift := _wind * 76.0 * age * age + 7.0 * sin(11.0 * age - _time) * age
		var point := mouth + Vector2(shift, -114.0 * age)
		var extent := Vector2(12, 18).lerp(Vector2(51, 37), age)
		var fade := smoothstep(0.0, 0.08, age) * (1.0 - age) * 0.28
		draw_texture_rect(GLOW, Rect2(point - extent, extent * 2.0), false, Color(tone, fade))


func _fire(day: float) -> void:
	var center := Vector2(149, 129)
	var pulse := 0.5 + 0.29 * sin(8.0 * _time) + 0.21 * sin(13.0 * _time)
	var strength := 0.66 - 0.35 * day + 0.16 * pulse
	draw_texture_rect(GLOW, Rect2(center - Vector2(65, 50), Vector2(130, 100)),
			false, Color(EMBER, strength))
	for i in range(-2, 3):
		var base := center + Vector2(i * 3.2, 1.0)
		var tip := base + Vector2(2.0 * sin(_time * 6.0 + i),
				-12.0 + absf(i) * 3.0 - 5.0 * sin(_time * 9.0 + i * 1.6))
		draw_colored_polygon(PackedVector2Array([base + Vector2.LEFT * 3.0, tip,
				base + Vector2.RIGHT * 3.0]), Color("#ffb647"))
		draw_line(base, base.lerp(tip, 0.52), Color("#fff099"), 2.0, true)


func _smith(shade: Color) -> void:
	# Two blows, then a pause to turn the work. The sparks share the impact clock.
	var cycle := fposmod(_time, 4.8)
	var t := cycle if cycle < 1.6 else cycle - 1.6
	var lift := smoothstep(0.0, 0.82, t) * (1.0 - smoothstep(0.82, 1.08, t))
	var settle := sin(PI * smoothstep(1.08, 1.4, t))
	var shoulder := Vector2(58 - 3 * lift, 119 - 4 * lift + 2 * settle)
	var hip := Vector2(55, 142)
	var skin := Color("#c17c50") * shade
	var apron := Color("#824636") * shade
	for foot in [Vector2(45, 159), Vector2(65, 159)]:
		draw_line(hip, foot, IRON, 7.0, true)
		draw_line(foot, foot + Vector2(6, 0), IRON, 4.5, true)
	draw_line(hip, shoulder, IRON, 19.0, true)
	draw_line(hip + Vector2(2, 1), shoulder, apron, 13.0, true)
	draw_line(hip - Vector2(7, 4), hip + Vector2(9, -5), Color("#412d24"), 3.0)
	var head := shoulder + Vector2(4, -8)
	draw_circle(head, 6.0, skin)
	draw_arc(head, 5.0, 2.5, 6.0, 10, IRON, 5.0, true)
	draw_line(head + Vector2(1, 3), head + Vector2(5, 6), IRON, 4.0)
	draw_line(shoulder, Vector2(73, 137), skin, 4.0, true)
	draw_rect(Rect2(82, 141, 13, 19), Color("#402f26") * shade)
	draw_colored_polygon(PackedVector2Array([Vector2(74, 136), Vector2(104, 136),
			Vector2(97, 142), Vector2(79, 142)]), IRON)
	draw_line(Vector2(75, 136), Vector2(102, 136), Color("#b9b6a2") * shade, 1.6)
	draw_line(Vector2(71, 136), Vector2(94, 135), EMBER, 2.2)
	var fist := Vector2(72 - 10 * lift, 128 - 23 * lift - 3 * settle)
	var elbow := shoulder.lerp(fist, 0.46) + Vector2(-4, 6)
	draw_line(shoulder, elbow, apron, 7.0, true)
	draw_line(elbow, fist, skin, 4.0, true)
	var axis := Vector2(16, 5).rotated(-1.83 * lift)
	var hammer := fist + axis
	draw_line(fist - axis * 0.31, hammer, Color("#bd8b52") * shade, 2.8, true)
	var side := axis.orthogonal().normalized() * 4.0
	draw_line(hammer - side, hammer + side, IRON, 6.5, true)
	draw_line(hammer - side, hammer, Color("#a3b6b9") * shade, 1.5, true)
	if t >= 1.08 and t < 1.52:
		var age := (t - 1.08) / 0.44
		for i in 7:
			var speed := Vector2(16 + 4 * i, -28 - (i * 13) % 31)
			var point := ANVIL + speed * age + Vector2.DOWN * 53.0 * age * age
			draw_line(point, point - speed * 0.06, Color(EMBER, 1.0 - age), 1.5, true)


func _banner(shade: Color) -> void:
	draw_line(Vector2(28, 95), Vector2(3, 95), IRON, 2.8)
	var a := Vector2(6, 96)
	var b := Vector2(24, 96)
	for i in range(1, 10):
		var t := i / 9.0
		var wave := sin(_time * 3.6 - t * 5.4)
		var left := Vector2(6 + _wind * (9 + 6 * wave) * t, 96 + 42 * t)
		var right := left + Vector2(18, 2 * wave * t)
		var color := Color("#982e29").lerp(Color("#dc6740"), 0.42 + 0.31 * wave)
		draw_colored_polygon(PackedVector2Array([a, b, right, left]), color * shade)
		draw_line(a, left, Color("#efb553") * shade, 1.4)
		draw_line(b, right, Color("#662929") * shade, 1.6)
		if i in [3, 4, 5, 6]:
			var width := 0.34 if i in [4, 5] else 0.17
			draw_line(left.lerp(right, 0.5 - width), left.lerp(right, 0.5 + width),
					Color("#ffd786") * shade, 4.7)
		a = left
		b = right


func _wet_stone(day: float) -> void:
	var center := ORIGIN + Vector2(149, 129)
	var light := (0.32 + 0.68 * _rain) * (1.0 - 0.61 * day)
	for i in 16:
		var t := i / 16.0
		var x := 6.0 * sin(_time * 2.0 + i * 2.9)
		var mid := center + Vector2(x - 44 * t, 41 + 82 * t)
		var width := 9 + 5 * sin(i * 2.1 + _time * 2.7)
		draw_line(mid - Vector2.RIGHT * width, mid + Vector2.RIGHT * width,
				Color(EMBER, light * (1.0 - t) * 0.39), 1.8, true)
