extends RefCounted

## Поток под мостом. Положения и длины мазков до проекции заданы в пикселях yard.png.
const Daylight := preload("res://studio/daylight.gd")
const Planes := preload("parallax_planes.gd")
const PIXEL := preload("geometry.gd").FRAME / Vector2(Planes.WIDTH, Planes.HEIGHT)
const BOUNDS := Rect2(Vector2(496, 630) * PIXEL, Vector2(102, 110) * PIXEL)
const BRUSH := preload("res://features/room_details/light.svg")
const WATER := Vector2.ONE * Planes.FALLS
# Сначала вода обегает камень с двух сторон. У кромки разделяется
# на узкую струю за ветками и широкий поток до нижнего уступа.
const COURSES := [
	[Vector2(509, 646), Vector2(521, 649), Vector2(534, 655), Vector2(529, 668)],
	[Vector2(528, 643), Vector2(550, 649), Vector2(578, 647), Vector2(553, 666)],
	[Vector2(525, 669), Vector2(530, 671), Vector2(530, 679), Vector2(534, 701)],
	[Vector2(543, 669), Vector2(556, 671), Vector2(560, 684), Vector2(566, 724)],
]
const COUNT := [3, 4, 4, 8]
const TRAVEL := [1.12, 1.37, 0.79, 0.97]
const SPREAD := [1.6, 1.8, 2.2, 4.7]
const STEPS := 32
const IMPACT := Vector2(567, 724)
const ROCK := Vector2(541, 654)
const DROPS := [Vector2(33, -94), Vector2(-24, -67), Vector2(9, -81), Vector2(43, -56)]
const GRAVITY := 530.0
const PERIOD := 3.0
const FIRST := 0.14
const SECOND := 1.31
const EXTRA := 2.28


class Strand:
	var samples := PackedVector4Array()
	var offset: float
	var rate: float
	var width: float

	func phase(seconds: float) -> float:
		return fposmod(seconds * rate + offset, 1.0)

	func point(u: float, shift: Vector2) -> Vector2:
		var last := samples.size() - 1
		var step := clampf(u, 0.0, 1.0) * last
		var i := mini(int(step), last - 1)
		var p := samples[i].lerp(samples[i + 1], step - i)
		return Vector2(p.x, p.y) + Vector2(p.z, p.w) * shift


static var _strands: Array[Strand] = []


# На пороге весь поток ещё находится на плане воды. Внизу сдвиг меняется
# по двум треугольникам между водой и берегом. Диагональ соединяет левый
# нижний и правый верхний углы, как при построении сетки в parallax_planes.gd.
static func _weight(p: Vector2) -> Vector2:
	if p.y <= Planes.BANKS[12][3]:
		return WATER
	var i := 12 if p.x <= Planes.BANKS[13][0] else 13 # Срезы x = 521, 562, 596.
	var left: Array = Planes.BANKS[i]
	var right: Array = Planes.BANKS[i + 1]
	var u := inverse_lerp(left[0], right[0], p.x)
	var top := lerpf(left[3], right[3], u)
	if p.y <= top:
		return WATER
	var a := Planes._bank(left[0], left[4])
	var diagonal := lerpf(left[4], right[3], u)
	if p.y <= diagonal:
		return WATER.lerp(a, (p.y - top) / (left[4] - left[3]))
	var b := Planes._bank(right[0], right[4])
	return a.lerp(WATER, u) + (b - WATER) * ((p.y - diagonal) / (right[4] - right[3]))


# Каждая дорожка строится один раз. В кадре остаётся интерполяция двух
# концов блика, без поиска треугольников, частиц с состоянием и своих часов.
static func _prepare() -> void:
	if not _strands.is_empty(): return
	for channel in COURSES.size():
		var curve: Array = COURSES[channel]
		var start: Vector2 = curve[0]
		for index in int(COUNT[channel]):
			var strand := Strand.new()
			var lane := cos(2.4 * index + channel)
			strand.offset = fposmod(index * 0.618 + channel * 0.39, 1.0)
			strand.rate = 1.0 / (float(TRAVEL[channel]) * (1.0 + lane * 0.12))
			strand.width = (3.4 if channel < 2 else 4.4) + 0.8 * lane
			for j in range(STEPS + 1):
				var u := float(j) / STEPS
				var p := start.bezier_interpolate(curve[1], curve[2], curve[3], u)
				var axis := start.bezier_derivative(curve[1], curve[2], curve[3], u)
				var drift := float(SPREAD[channel]) * lane + 0.45 * sin(u * 11.0 + index)
				p += axis.orthogonal().normalized() * drift * smoothstep(0.0, 0.36, u)
				var weight := _weight(p)
				strand.samples.append(Vector4(p.x, p.y, weight.x, weight.y))
			_strands.append(strand)


static func _stroke(canvas: Node2D, pos: Vector2, axis: Vector2, width: float, tone: Color) -> void:
	var across := Vector2(-axis.y, axis.x).normalized() * width
	canvas.draw_set_transform_matrix(Transform2D(axis * PIXEL, across * PIXEL, pos * PIXEL))
	canvas.draw_texture_rect(BRUSH, Rect2(-0.5, -0.5, 1, 1), false, tone)


static func _foam(sky: Daylight) -> Color:
	return Color("c4e6ff").lerp(Color("fafffc"), sky.sun) * sky.tint


static func paint(canvas: Node2D, sky: Daylight, still: bool, shift: Vector2) -> void:
	if still or sky.reduced:
		return
	if not canvas.get_viewport_rect().intersects(canvas.get_global_transform_with_canvas() * BOUNDS):
		return
	_prepare()
	var t := sky.motion
	var rain := sky.conditions.y
	var foam := _foam(sky)
	var blue := Color("123d5c") * sky.tint
	# Расстояние между двумя фазами потока растёт при падении. Дождь
	# расширяет гребни, сохраняя их положение при смене погоды.
	for strand in _strands:
		var u := strand.phase(t)
		var strength := smoothstep(0.0, 0.14, u) * (1.0 - smoothstep(0.86, 1.0, u))
		var tail := strand.point(u - 0.085, shift)
		var head := strand.point(u + 0.045, shift)
		var axis := head - tail
		var width := strand.width * (1.0 + 0.27 * rain)
		var center := (head + tail) * 0.5
		_stroke(canvas, center + Vector2(1.3, 0.9), axis * 1.3, width * 1.55, Color(blue, 0.48 * strength))
		_stroke(canvas, center, axis, width, Color(foam, (0.78 + 0.15 * rain) * strength))
	_burst(canvas, _age(t, FIRST), IMPACT, 1.0, shift, foam)
	_burst(canvas, _age(t, SECOND), ROCK, 0.56, shift, foam)
	if rain > 0.0:
		_burst(canvas, _age(t, EXTRA), IMPACT, 0.85, shift, Color(foam, rain))
	canvas.draw_set_transform(Vector2.ZERO)


static func _age(seconds: float, delay: float) -> float:
	return fposmod(seconds - delay, PERIOD)


# Капли вылетают по очереди. В воздухе они сохраняют план точки удара.
static func _drop(age: float, velocity: Vector2) -> Vector3:
	var life := -2.0 * velocity.y / GRAVITY
	if age <= 0.0 or age >= life:
		return Vector3.ZERO
	var fade := smoothstep(0.0, 0.035, age) * (1.0 - smoothstep(0.68 * life, life, age))
	return Vector3(velocity.x * age, (velocity.y + 0.5 * GRAVITY * age) * age, fade)


static func _burst(canvas: Node2D, age: float, origin: Vector2, reach: float, shift: Vector2, foam: Color) -> void:
	if age >= 0.46:
		return
	var base := origin + _weight(origin) * shift
	var wave := age / 0.46
	_stroke(canvas, base + Vector2(1.5, 1.0) * wave, Vector2(9 + 16 * wave, 1.4) * reach,
			5.5 * reach, Color(foam, foam.a * 0.7 * sin(PI * wave)))
	for i in DROPS.size():
		var velocity: Vector2 = DROPS[i]
		var elapsed := age - 0.028 * i
		var drop := _drop(elapsed, velocity)
		if drop.z <= 0.0:
			continue
		var at := base + Vector2(drop.x, drop.y) * reach
		var axis := (velocity + Vector2(0, GRAVITY * elapsed)).normalized() * 4.1
		_stroke(canvas, at, axis * reach, 2.8 * reach, Color(foam, foam.a * drop.z))
