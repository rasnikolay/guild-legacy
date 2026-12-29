extends RefCounted

## Воздух поверх рисунка, под жителями и вывесками. Время берём у неба,
## поэтому возврат из здания не выпускает целую очередь частиц.
const Daylight := preload("res://studio/daylight.gd")
const SOFT := preload("res://features/room_details/light.svg")
const FOAM := [Vector2(347, 364), Vector2(384, 479), Vector2(435, 564),
		Vector2(507, 643), Vector2(1209, 476)]
const GROVES := [Vector2(572, 258), Vector2(352, 372), Vector2(774, 183)]
const FALL := [146.0, 98.0, 181.0]
const COPPER := [Color("de7c31"), Color("e6ad3e"), Color("b34623"), Color("e8bb52")]


static func paint(canvas: Node2D, sky: Daylight, still: bool) -> void:
	var t := 0.0 if still else sky.motion
	var rain := sky.conditions.y
	var daylight := sky.conditions.x
	# В тени над водой остаётся холодный туман. У рассвета и за дождём
	# дымка чуть плотнее. Каждая гряда тянется со своей скоростью.
	var veil := 0.065 + 0.15 * sky.wetness + (1.0 - daylight) * 0.06
	var mist := Color("637796").lerp(Color("c3d6df"), daylight) * sky.temperature
	for i in FOAM.size():
		var anchor: Vector2 = FOAM[i]
		var wind := sky.wind_at(anchor.x)
		for k in 3:
			var phase := fposmod(t / (7.4 + k * 0.75) + i * 0.318 + k * 0.33, 1.0)
			var reach := 22.0 + wind * 14.0
			var pos := anchor + Vector2(phase * reach - 11.0, -phase * 14.0)
			var span := Vector2(75 + 54 * phase, 35 + 22 * phase)
			var alpha := veil * (1.0 + sin(phase * TAU - PI / 2.0)) * 0.65
			canvas.draw_texture_rect(SOFT, Rect2(pos - 0.5 * span, span), false, Color(mist, alpha))
	for i in 3:
		var offset := Vector2(57 * sin(t * 0.041 + i * 1.3), 9 * cos(t * 0.09 + i))
		var span := Vector2(352, 78)
		var center := Vector2(240 + 171 * i, 142 - 18 * i) + offset
		canvas.draw_texture_rect(SOFT, Rect2(center - 0.5 * span, span), false, Color(mist, veil))
	if still or rain >= 0.65:
		return
	# Разные деревья вступают по очереди. Ветер сносит сорвавшийся лист
	# с ветки, затем он планирует и ложится на землю, теряя высоту.
	for i in GROVES.size():
		var origin: Vector2 = GROVES[i]
		var age := fposmod(t - origin.x / 340.0 - 1.5 - i * 23.0, 69.0)
		if age >= 9.0: continue
		for k in 5:
			var u := (age - 0.23 * k) / (5.8 + k * 0.39)
			if u < 0.0 or u >= 1.0: continue
			var light := (0.36 + 0.64 * daylight) * (1.0 - smoothstep(0.13, 0.65, rain))
			_leaf(canvas, origin, u, i, k, light, sky.conditions.z)


static func _leaf(canvas: Node2D, origin: Vector2, u: float, tree: int, index: int, light: float, wind: float) -> void:
	var drift := 92.0 + 13.0 * index + 47.0 * wind
	var turn := TAU * (1.75 * u + index * 0.37)
	var flutter := sin(turn) * sin(PI * u)
	var x := drift * (1.0 - (1.0 - u) ** 2) + 10 * flutter
	var y := (float(FALL[tree]) + 4.0 * index) * (1.16 * u - 0.16 * u * u)
	y += 9 * cos(turn + 0.4) * sin(PI * u)
	var p := origin + Vector2(x, y)
	var opacity := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.85, 1.0, u))
	var tone: Color = COPPER[(index + tree) % COPPER.size()]
	var face := Color(tone * light, opacity)
	var scale := Vector2(1.0, 0.16 + 0.84 * absf(cos(1.61 * turn)))
	canvas.draw_set_transform(p, 0.34 + 1.45 * sin(turn) + u * PI, scale)
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(-3,0), Vector2(-1,-1.7),
			Vector2(1,-1.25), Vector2(3.5,0), Vector2(0,1.7), Vector2(-1.6,1.3)]), face)
	canvas.draw_line(Vector2(-4.2,0), Vector2(2.4,0), Color(Color("ffdaa0") * light, opacity * 0.72), 0.7, true)
	canvas.draw_set_transform(Vector2.ZERO)
