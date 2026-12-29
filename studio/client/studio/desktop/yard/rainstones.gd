extends RefCounted

## Местные координаты двора 1280 × 720. Участки выбраны на yard.png
## вдоль швов и уже написанных бликов. Общие лужи остаются в A/Wet.
const SOFT := preload("res://features/room_details/light.svg")
const INTERVAL := 0.16
const LIFETIME := 0.59
const DELAY := 0.105
# Капля может запоздать внутри шага. К пятому следующему шагу она уже погасла.
const MAX_ACTIVE := 5
const SITES: Array[Vector2] = [
	Vector2(727, 412), Vector2(1016, 365), Vector2(603, 381), Vector2(988, 416),
	Vector2(837, 440), Vector2(810, 357), Vector2(702, 434), Vector2(1102, 405),
	Vector2(545, 425), Vector2(914, 450), Vector2(780, 374), Vector2(885, 659),
	Vector2(646, 381), Vector2(988, 377), Vector2(755, 412), Vector2(932, 355),
	Vector2(875, 441), Vector2(650, 470), Vector2(1040, 415), Vector2(684, 367),
	Vector2(734, 381), Vector2(901, 683),
]

# Затеняем короткие участки раствора. Края каждого мазка сходят на нет.
static var _joints: Array[PackedVector2Array] = [
	PackedVector2Array([Vector2(543.2, 415.5), Vector2(553.9, 413.2),
			Vector2(563.1, 412.5), Vector2(569.2, 413.2), Vector2(582.2, 413.2)]),
	PackedVector2Array([Vector2(578.4, 443.9), Vector2(586, 441.6),
			Vector2(598.3, 440), Vector2(604.4, 438.5), Vector2(616.7, 436.2)]),
	PackedVector2Array([Vector2(668.7, 440), Vector2(675.6, 441.6),
			Vector2(684.8, 438.5), Vector2(693.2, 436.2), Vector2(693.2, 442.3)]),
	PackedVector2Array([Vector2(695.5, 418.6), Vector2(703.9, 417.1),
			Vector2(714.6, 410.2), Vector2(726.1, 413.2), Vector2(739.1, 414.8)]),
	PackedVector2Array([Vector2(730.7, 420.1), Vector2(733.8, 427.8),
			Vector2(739.1, 430.1), Vector2(748.3, 426.3), Vector2(756, 427)]),
	PackedVector2Array([Vector2(763.6, 410.2), Vector2(774.4, 409.4),
			Vector2(782, 407.1), Vector2(787.4, 404.8), Vector2(791.2, 400.2)]),
	PackedVector2Array([Vector2(791.2, 359.6), Vector2(803.4, 361.1),
			Vector2(814.9, 358.9), Vector2(824.1, 358.1), Vector2(836.4, 356.6)]),
	PackedVector2Array([Vector2(921.3, 361.9), Vector2(934.4, 362.7),
			Vector2(945.8, 361.1), Vector2(955, 362.7), Vector2(961.1, 362.7)]),
	PackedVector2Array([Vector2(977.2, 412.5), Vector2(981.8, 417.1),
			Vector2(981.8, 423.2), Vector2(994.1, 420.9), Vector2(1007.1, 423.2)]),
	PackedVector2Array([Vector2(1021.6, 411.7), Vector2(1030, 414),
			Vector2(1044.6, 414), Vector2(1053, 410.9), Vector2(1062.2, 409.4)]),
	PackedVector2Array([Vector2(831.8, 450.8), Vector2(838.7, 451.5),
			Vector2(840.2, 446.9), Vector2(841, 441.6), Vector2(837.9, 437.7)]),
	PackedVector2Array([Vector2(645.7, 467.6), Vector2(659.5, 468.4),
			Vector2(668.7, 470.7), Vector2(674.8, 472.2), Vector2(687.8, 471.4)]),
	PackedVector2Array([Vector2(860.1, 672.1), Vector2(868.5, 673.7),
			Vector2(873.1, 676), Vector2(880, 676), Vector2(888.4, 676)]),
	PackedVector2Array([Vector2(886.9, 674.4), Vector2(886.1, 679.8),
			Vector2(889.2, 681.3), Vector2(901.4, 680.6), Vector2(916.7, 683.6)]),
]

# Две жаровни у подножия лестницы и два фонаря в проёме ворот.
# Отражение прерывается на выпуклых камнях. У бликов заданы X, Y и ширина.
const LIGHT: Array[Rect2] = [
	Rect2(811, 342, 19, 25), Rect2(924, 343, 20, 25),
	Rect2(843, 641, 22, 46), Rect2(910, 641, 22, 44),
]
const GLINTS: Array[Vector3] = [
	Vector3(822, 348, 9), Vector3(820, 351, 17), Vector3(817, 354, 7), Vector3(821, 356, 12),
	Vector3(937, 349, 8), Vector3(932, 353, 14), Vector3(929, 357, 16), Vector3(936, 361, 7),
	Vector3(852, 648, 14), Vector3(855, 653, 11), Vector3(852, 660, 19), Vector3(856, 665, 8),
	Vector3(851, 673, 14), Vector3(854, 678, 7), Vector3(920, 645, 9), Vector3(918, 648, 15),
	Vector3(920, 654, 11), Vector3(921, 658, 18), Vector3(924, 665, 8), Vector3(919, 677, 11),
]

# Две разные кромки одной волны, с просветами по бокам.
static var _crest := PackedVector2Array([Vector2(-0.94, 0.34), Vector2(-0.65, 0.76),
		Vector2(-0.18, 0.98), Vector2(0.31, 0.95), Vector2(0.76, 0.65)])
static var _trough := PackedVector2Array([Vector2(-0.55, -0.84), Vector2(-0.17, -0.98),
		Vector2(0.28, -0.96), Vector2(0.64, -0.77), Vector2(0.93, -0.37)])


static func paint(canvas: Node2D, seconds: float, sunlight: float, rain: float,
		wind: float, wetness: float, reduced: bool) -> void:
	var levels := _levels(sunlight, rain, wetness, reduced)
	if levels.x > 0.0:
		var ink := _taper(Color("152736", 0.52 * levels.x))
		for joint in _joints:
			canvas.draw_polyline_colors(joint, ink, 0.75 + 0.65 * levels.x, true)
	if levels.y > 0.0:
		_reflections(canvas, levels.y)
	if levels.z <= 0.0:
		return
	var latest := floori(seconds / INTERVAL)
	for i in MAX_ACTIVE:
		var step := latest - i
		var wave := _wave(step, seconds, levels.z)
		if wave.w > 0.0:
			_ripple(canvas, wave, wind, step % 2 == 0)


static func _levels(sunlight: float, rain: float, wetness: float, reduced: bool) -> Vector3:
	# Блики уходят раньше, чем высохнет раствор. Движение зависит только
	# от текущих осадков, поэтому после дождя рябь не появляется.
	var damp := clampf(wetness, 0.0, 1.0)
	var dusk := 1.0 - 0.84 * smoothstep(0.12, 0.8, sunlight)
	var lamps := dusk * smoothstep(0.10, 0.90, damp)
	return Vector3(damp, lamps, 0.0 if reduced else clampf(rain, 0.0, 1.0))


static func _reflections(canvas: Node2D, strength: float) -> void:
	for pool in LIGHT:
		canvas.draw_texture_rect(SOFT, pool, false, Color("ff913b", 0.42 * strength))
	for gleam in GLINTS:
		var size := Vector2(gleam.z, 1.7 + gleam.z * 0.09)
		var patch := Rect2(Vector2(gleam.x, gleam.y) - size * 0.5, size)
		canvas.draw_texture_rect(SOFT, patch, false, Color("ffe6ac", 0.86 * strength))


# Номер удара определяет задержку, камень и размер независимо от частоты
# кадров. XY — точка удара, Z — радиус, W — видимость кромки.
static func _wave(step: int, seconds: float, rain: float) -> Vector4:
	var delay := DELAY * posmod(step * 37, 53) / 53.0
	var age := (seconds - step * INTERVAL - delay) / LIFETIME
	if age <= 0.0 or age >= 1.0:
		return Vector4.ZERO
	var threshold := 0.04 * posmod(step * 7, 19)
	var strength := smoothstep(threshold, threshold + 0.20, rain)
	if strength <= 0.0:
		return Vector4.ZERO
	var center := SITES[posmod(step, SITES.size())] + Vector2(
			0.53 * (posmod(step * 5, 13) - 6), 0.19 * (posmod(step * 3, 11) - 5))
	var size := 5.8 + 0.45 * posmod(step * 13, 7)
	var radius := 0.8 + size * age * (1.55 - 0.55 * age)
	var fade := smoothstep(0.0, 0.09, age) * (1.0 - smoothstep(0.22, 1.0, age))
	return Vector4(center.x, center.y, radius, strength * fade)


static func _taper(ink: Color, middle := 1.0) -> PackedColorArray:
	var clear := Color(ink, 0.0)
	return PackedColorArray([clear, Color(ink, ink.a * 0.67), Color(ink, ink.a * middle),
			Color(ink, ink.a * 0.78), clear])


static func _oval(wave: Vector4, wind: float, mirror: bool) -> Transform2D:
	var across := Vector2.LEFT if mirror else Vector2.RIGHT
	var depth := Vector2(0.13 * wind, 0.31)
	return Transform2D(across * wave.z, depth * wave.z, Vector2(wave.x, wave.y))


static func _ripple(canvas: Node2D, wave: Vector4, wind: float, mirror: bool) -> void:
	var oval := _oval(wave, wind, mirror)
	# Гребень распадается на два отблеска у краёв камня.
	var middle := 1.0 - smoothstep(3.2, 5.7, wave.z)
	canvas.draw_polyline_colors(oval * _trough, _taper(Color("213b52", 0.48 * wave.w)), 0.8, true)
	canvas.draw_polyline_colors(oval * _crest, _taper(Color("d4f1ff", 0.76 * wave.w), middle), 0.66, true)
	# Короткий отблеск при ударе исчезает до раскрытия волны.
	if wave.z < 4.0:
		var flash := wave.w * (1.0 - smoothstep(1.0, 4.0, wave.z))
		var patch := Rect2(oval.origin - Vector2(1.6, 1.9), Vector2(3.2, 2.6))
		canvas.draw_texture_rect(SOFT, patch, false, Color("e6f8ff", flash))
