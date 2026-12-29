extends RefCounted

const Yard := preload("res://places/a/yard.gd")
const FEET: Array[Vector2] = [Vector2(801, 251), Vector2(849, 260)]
const HEIGHT := 89.0
const STEPS := 16
const MARGIN := 3
const HALF_BADGE := Vector2(0, 10)
const DARK: Array[Color] = [Color("122937"), Color("501c25")]
const LIGHT: Array[Color] = [Color("528b98"), Color("bf6042")]
static var _insignia: Texture2D


static func paint(canvas: Node2D, shade: Color, seconds: float, wind: float, rain: float) -> void:
	# Масштаб и смещение уже заданы двором. Вымокшее полотно тяжелее.
	var breeze := wind * (1.0 - 0.4 * rain)
	for i in FEET.size():
		var foot: Vector2 = FEET[i]
		var pin := foot + Vector2.UP * HEIGHT
		var phase := seconds * 3.1 - i * 0.8
		var cloth := _outline(pin + Vector2(2, 6), phase, breeze)
		if canvas is Yard:
			canvas._cloth_shadow(cloth, foot, HEIGHT)
		_pole(canvas, foot, pin, shade)
		_weave(canvas, cloth, i, phase, breeze, shade)


static func _outline(at: Vector2, phase: float, breeze: float) -> PackedVector2Array:
	# Верхняя кромка идёт от древка, нижняя с вырезом возвращается к нему.
	# Свободный нижний угол подхватывает порыв чуть позже верхнего.
	var points := PackedVector2Array()
	points.resize(2 * (STEPS + 1))
	var fly := Vector2(4 + 3 * sin(phase), 1.8 * sin(phase)) * breeze
	var tail := Vector2(6 + 6 * sin(phase - 1.2), 5 * sin(phase - 0.8)) * breeze
	for j in STEPS + 1:
		var u := float(j) / STEPS
		var sag := sin(PI * u)
		var wave := sin(phase - 4.2 * u) * breeze
		var notch := 5.0 * (1.0 - absf(2.0 * u - 1.0))
		var edge := at + Vector2(31 * u, sag * (1.3 + 1.7 * wave))
		points[j] = edge + fly * u
		points[-1 - j] = edge + tail * u * u + Vector2(sag * (1 + wave), 35 - 2 * u - notch)
	return points


static func _weave(canvas: Node2D, cloth: PackedVector2Array, side: int,
		phase: float, breeze: float, shade: Color) -> void:
	var border := PackedColorArray()
	border.resize(cloth.size())
	var upper := Color.WHITE
	var lower := Color.WHITE
	var thread := PackedColorArray()
	for j in STEPS + 1:
		var u := float(j) / STEPS
		var a := cloth[j]
		var b := cloth[-1 - j]
		# У древка складки собраны плотнее. Блик на тесьме следует рельефу ткани.
		var fold := 13.0 * u + 1.25 * sin(PI * u) - 0.75 * breeze * sin(phase - 4.2 * u)
		var light := 0.55 + 0.34 * sin(fold) - 0.11 * cos(2 * fold)
		var top := DARK[side].lerp(LIGHT[side], light) * shade
		var bottom := DARK[side].lerp(LIGHT[side], 0.31 + 0.28 * sin(fold - 0.6)) * shade
		var gold := Color("966036").lerp(Color("ffda89"), light) * shade
		border[j] = gold
		border[-1 - j] = gold * Color("e4caa9")
		if j > 0:
			canvas.draw_polygon(PackedVector2Array([cloth[j - 1], a, b, cloth[-j]]),
					PackedColorArray([upper, top, bottom, lower]))
		upper = top
		lower = bottom
		thread.append(Color("cda973", 0.76).lerp(Color("fff4db", 0.94), light) * shade)
	_badge(canvas, cloth, thread)
	_hem(canvas, cloth, border, shade)


static func _badge_center(cloth: PackedVector2Array, j: int) -> Vector2:
	# Нашивка жёстче ткани и лишь частично повторяет её изгиб.
	var flat := cloth[0] + Vector2(31.0 * j / STEPS, 15.0)
	return flat.lerp(cloth[j].lerp(cloth[-1 - j], 0.45), 0.42)


static func _badge(canvas: Node2D, cloth: PackedVector2Array, thread: PackedColorArray) -> void:
	# В общем плане у знака всего 16 пикселей. Один раз готовим уровни
	# уменьшения для обоих полотен, чтобы вышивка не рябила на ветру.
	if _insignia == null:
		_insignia = Yard.DRILL
		var image := Yard.DRILL.get_image()
		if image != null and not image.has_mipmaps() and image.generate_mipmaps() == OK:
			_insignia = ImageTexture.create_from_image(image)
	var left := _badge_center(cloth, MARGIN)
	var start := 0.0
	for j in range(MARGIN + 1, STEPS - MARGIN + 1):
		var right := _badge_center(cloth, j)
		var end := float(j - MARGIN) / (STEPS - 2 * MARGIN)
		canvas.draw_polygon(PackedVector2Array([left - HALF_BADGE, right - HALF_BADGE,
				right + HALF_BADGE, left + HALF_BADGE]),
				PackedColorArray([thread[j - 1], thread[j], thread[j], thread[j - 1]]),
				PackedVector2Array([Vector2(start, 0), Vector2(end, 0),
				Vector2(end, 1), Vector2(start, 1)]), _insignia)
		left = right
		start = end


static func _hem(canvas: Node2D, cloth: PackedVector2Array, border: PackedColorArray, shade: Color) -> void:
	var loop := cloth.duplicate()
	loop.append(loop[0])
	border.append(border[0])
	canvas.draw_polyline(loop, Color("28191f") * shade, 2.35, true)
	canvas.draw_polyline_colors(loop, border, 1.1, true)
	# Два коротких стежка вдоль скосов нижней кромки.
	for start in [1, 10]:
		var seam := PackedVector2Array()
		for j in range(start, start + 6):
			seam.append(cloth[-1 - j] + Vector2.UP * 2.35)
		canvas.draw_polyline(seam, Color("fbd68b", 0.84) * shade, 0.75, true)


static func _pole(canvas: Node2D, foot: Vector2, pin: Vector2, shade: Color) -> void:
	var iron := Color("251c23") * shade
	var brass := Color("b67b40") * shade
	var sun := Color("ffdd8e") * shade
	canvas.draw_line(foot + Vector2(-14, 3), foot + Vector2(7, 1), Color("231e2b", 0.3), 5, true)
	canvas.draw_line(foot + Vector2(-6, 1), foot + Vector2(4, 0), Color("151926", 0.48), 4, true)
	canvas.draw_line(foot, pin, iron, 5, true)
	canvas.draw_line(foot, pin, Color("8b5132") * shade, 3.3, true)
	canvas.draw_line(foot + Vector2.LEFT, pin + Vector2.LEFT, Color("dfab6c") * shade, 1.1, true)
	canvas.draw_line(foot, foot + Vector2.UP * 7, iron, 5.8, true)
	for ring: Vector2 in [foot + Vector2.UP * 7, pin + Vector2(0, 4), pin + Vector2(0, 39)]:
		canvas.draw_line(ring - Vector2(3, 0), ring + Vector2(3, 0), iron, 3.6, true)
		canvas.draw_line(ring - Vector2(2.8, 0), ring + Vector2(2.5, 0), brass, 2.0, true)
		canvas.draw_line(ring - Vector2(2, 0.5), ring + Vector2(0.5, -0.5), sun, 0.9, true)
	canvas.draw_circle(pin, 4.1, iron, true, -1, true)
	canvas.draw_circle(pin - Vector2(0.2, 0.25), 3.35, brass, true, -1, true)
	canvas.draw_circle(pin - Vector2(1, 1.25), 1.75, sun, true, -1, true)
