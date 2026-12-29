extends Node2D

## Участки воды обмерены в пикселях yard.png. Камеру наследуем от двора.
## Обод, спицы и камни перед нижней лопастью остаются на самой картине.
const PIXEL := preload("geometry.gd").FRAME / Vector2(1672, 940)
const BLADES: Array[Vector2] = [
	Vector2(1594, 384), Vector2(1567, 389), Vector2(1549, 418), Vector2(1552, 467),
]
const LIPS := [Vector2(1568, 399), Vector2(1559, 413), Vector2(1554, 430), Vector2(1552, 449)]
const CHUTE: Array[Vector2] = [
	Vector2(1637, 377), Vector2(1644, 384), Vector2(1647, 427), Vector2(1646, 481),
]
const LEDGE: Array[Vector2] = [
	Vector2(1599, 494), Vector2(1593, 496), Vector2(1593, 505), Vector2(1588, 518),
]
const SPILL: Array[Vector2] = [
	Vector2(1633, 501), Vector2(1627, 505), Vector2(1628, 514), Vector2(1623, 534),
]
const GLINT := Color("e1f4ff")
const WATER := Color("80bfdf")
const DEEP := Color("234d69")
var _brush := GradientTexture2D.new()
var _seconds := 0.0
var _still := true


func _init() -> void:
	name = "Mill"
	texture_filter = TEXTURE_FILTER_LINEAR
	_brush.width = 32
	_brush.height = 32
	_brush.fill = GradientTexture2D.FILL_RADIAL
	_brush.fill_from = Vector2(0.5, 0.5)
	_brush.fill_to = Vector2(1.0, 0.5)
	_brush.gradient = Gradient.new()
	_brush.gradient.offsets = PackedFloat32Array([0.0, 0.24, 0.72, 1.0])
	_brush.gradient.colors = PackedColorArray([
		Color.WHITE, Color(Color.WHITE, 0.91), Color(Color.WHITE, 0.22), Color(Color.WHITE, 0.0),
	])


func sample(seconds: float, sky: Vector3, reduced: bool) -> void:
	# Тот же свет, что на фасаде кузницы. При снижении движения остаётся
	# нарисованная вода, без взвешенных в воздухе брызг.
	self_modulate = Color("6582a6").lerp(Color.WHITE, sky.x * (1.0 - 0.54 * sky.y))
	if reduced == _still and (reduced or seconds == _seconds): return
	_still = reduced
	_seconds = seconds
	queue_redraw()


func _draw() -> void:
	if _still: return
	_stream(BLADES, 1.18, 8, 5.3, 0.2)
	_stream(CHUTE, 0.86, 10, 4.9, 0.7)
	_stream(LEDGE, 0.4, 3, 3.2, 0.9)
	_stream(SPILL, 0.46, 4, 3.7, 0.1)
	# Тонкие блики перебегают по намокшим кромкам над парапетом.
	for lip: Vector2 in LIPS:
		var phase := _seconds * 4.8 - lip.y * 0.084
		_stroke(lip + Vector2(3.2 * sin(phase), 0), Vector2(8, 0.4), 2.3,
				Color(GLINT, 0.28 + 0.16 * sin(phase * 1.7)))
	_foam(CHUTE.back(), 12, 0.0)
	_foam(LEDGE.back(), 8, 0.41)
	_foam(SPILL.back(), 8, 0.72)
	_drop(Vector2(1548, 430), Vector2(-14, 14), 0.34, 3.7, 0.1)
	_drop(Vector2(1648, 480), Vector2(35, -72), 0.27, 2.4, 0.32)
	_drop(Vector2(1649, 480), Vector2(53, -49), 0.18, 2.4, 0.37)
	_drop(Vector2(1587, 517), Vector2(-34, -56), 0.21, 3.2, 1.4)


func _stroke(at: Vector2, axis: Vector2, width: float, tone: Color) -> void:
	if tone.a <= 0.0: return
	var side := Vector2(-axis.y, axis.x).normalized() * width
	draw_set_transform_matrix(Transform2D(axis * PIXEL, side * PIXEL, at * PIXEL))
	draw_texture_rect(_brush, Rect2(-0.5, -0.5, 1, 1), false, tone)


# Редкие светлые гребни и их холодная обратная сторона идут по одной дуге.
# Ближе к подножию вода ускоряется, блик вытягивается по касательной.
func _stream(path: Array[Vector2], period: float, count: int, spread: float, offset: float) -> void:
	for i in count:
		var lane := cos(2.4 * i + offset)
		var travel := period * (1.0 + 0.09 * lane)
		var t := fposmod(_seconds / travel + i * 0.38 + offset, 1.0)
		var release := smoothstep(0.0, 0.16, t)
		var strength := release * (1.0 - smoothstep(0.82, 1.0, t))
		var point := path[0].bezier_interpolate(path[1], path[2], path[3], t)
		var velocity := path[0].bezier_derivative(path[1], path[2], path[3], t) / travel
		var normal := Vector2(velocity.y, -velocity.x).normalized()
		point += normal * (spread * lane + 0.68 * sin(11 * t + i)) * release
		var streak := velocity * (0.092 + 0.025 * sin(i * 3.7)) * lerpf(0.4, 1.0, strength)
		_stroke(point + normal * 1.7, streak, 3.7, Color(DEEP, 0.34 * strength))
		_stroke(point, streak, 2.6, Color(GLINT, 0.63 * strength))
		_stroke(point - streak * 0.47 - normal * 0.8, streak * 0.38, 1.8, Color(WATER, 0.52 * strength))


func _foam(foot: Vector2, reach: float, offset: float) -> void:
	for i in 6:
		var t := fposmod(_seconds * (1.44 + 0.11 * i) + i * 0.38 + offset, 1.0)
		var strength := sin(PI * t)
		var side := -1.0 if i % 2 else 1.0
		var point := foot + Vector2(side * reach * t, 1.7 * t - (1.0 + i * 0.46) * strength)
		_stroke(point, Vector2(5 + 6 * t, -0.4), 6 * strength, Color(WATER, 0.35 * strength))
		_stroke(point, Vector2(3 + 4 * t, 0.2), 2.5, Color(GLINT, 0.58 * strength))


func _drop(start: Vector2, speed: Vector2, duration: float, period: float, delay: float) -> void:
	var age := fposmod(_seconds - delay, period)
	if age >= duration: return
	var gravity := Vector2(0, 530)
	var point := start + speed * age + 0.5 * gravity * age * age
	var velocity := speed + gravity * age
	var strength := smoothstep(0.0, 0.18, age / duration) * (1.0 - smoothstep(0.72, 1.0, age / duration))
	var axis := velocity.normalized() * 2.6 + velocity * 0.014
	_stroke(point, axis * 1.3, 3.4, Color(WATER, 0.55 * strength))
	_stroke(point, axis, 2.0, Color(GLINT, 0.85 * strength))
