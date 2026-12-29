extends Node2D

const WIDTH := 1280.0
const HEIGHT := 720.0
const BACK_Y := 422.0
const FRONT_Y := 650.0
const RIPPLE_TIME := 0.55
const LANES := 127

# Открытые участки в координатах кадра 1280×720. У A передний край уже.
const FLOOR_A := Rect2(280, 407, 680, 163)
const FRONT_A := Rect2(360, 530, 460, 60)
const FLOOR_B := Rect2(220, 407, 880, 129)

class Drop:
	var phase: float
	var speed: float
	var landing_y: float
	var start_x: float
	var stride: int
	var threshold: float
	var strength: float
	var splash: bool


var _seconds := 0.0
var _daylight := 0.0
var _rain := 0.0
var _wind := 0.0
var _surface_weight := 0.0
var _custom_floor_a := false
var _far: Array[Drop]
var _middle: Array[Drop]
var _near: Array[Drop]
var _stroke: Texture2D
var _mist: Texture2D


func set_surface(mix: float, custom_floor_a := false) -> void:
	var weight := smoothstep(0.0, 1.0, mix)
	if weight == _surface_weight and custom_floor_a == _custom_floor_a:
		return
	_surface_weight = weight
	_custom_floor_a = custom_floor_a
	if _rain > 0.0:
		queue_redraw()


func set_environment(seconds: float, daylight: float, rain: float, wind: float) -> void:
	daylight = clampf(daylight, 0.0, 1.0)
	rain = clampf(rain, 0.0, 1.0)
	wind = clampf(wind, 0.0, 1.0)
	if rain == 0.0 and _rain == 0.0:
		return
	if seconds == _seconds and daylight == _daylight and rain == _rain and wind == _wind:
		return
	_seconds = seconds
	_daylight = daylight
	_rain = rain
	_wind = wind
	queue_redraw()


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 16831
	_far = _layer(rng, 226, 330.0, BACK_Y, 468.0)
	_middle = _layer(rng, 178, 555.0, 468.0, 576.0)
	_near = _layer(rng, 96, 810.0, 576.0, FRONT_Y, true)
	_stroke = _make_stroke()
	_mist = _make_mist()


func _layer(rng: RandomNumberGenerator, count: int, speed: float,
		top: float, bottom: float, foreground: bool = false) -> Array[Drop]:
	var drops: Array[Drop] = []
	for i in range(count):
		var drop := Drop.new()
		drop.phase = rng.randf()
		drop.speed = speed * rng.randf_range(0.87, 1.13)
		drop.landing_y = rng.randf_range(top, bottom)
		drop.start_x = rng.randf()
		drop.stride = rng.randi_range(17, 110)
		drop.threshold = rng.randf_range(-0.16, 0.76)
		drop.strength = rng.randf_range(0.56, 1.0)
		drop.splash = i % 19 == 0
		if foreground and not drop.splash and i % 2 == 0:
			drop.landing_y = HEIGHT
		drops.append(drop)
	return drops


func _draw() -> void:
	if _rain == 0.0:
		return
	var tint := Color("acd1eb").lerp(Color("d9dcd5"), _daylight)
	var wet := smoothstep(0.0, 0.25, _rain)
	_draw_mist(Color(tint, _rain * wet * 0.088))
	_draw_layer(_far, 2.25, 0.03 + 0.31 * _wind, Color(tint, wet * 0.16))
	_draw_layer(_middle, 2.9, 0.02 + 0.27 * _wind, Color(tint, wet * 0.25))
	_draw_layer(_near, 3.8, 0.01 + 0.23 * _wind, Color(tint, wet * 0.31))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_layer(drops: Array[Drop], width: float, slope: float, tint: Color) -> void:
	# Общий наклон оставляет место удара каждой капли на камне неподвижным.
	var slant := Transform2D(Vector2.RIGHT, Vector2(slope, 1.0), Vector2.ZERO)
	draw_set_transform_matrix(slant)
	for drop: Drop in drops:
		var alpha := tint.a * drop.strength * smoothstep(drop.threshold, drop.threshold + 0.24, _rain)
		if alpha <= 0.0:
			continue
		var fall := drop.landing_y / drop.speed
		var period := fall + (RIPPLE_TIME if drop.splash else 0.04)
		# Номер пролёта задаёт горизонтальное смещение. Возраст 0 совпадает с ударом.
		var turn := fposmod(_seconds / period + drop.phase, LANES)
		var cycle := floorf(turn)
		var age := (turn - cycle) * period - fall
		var x := fposmod(drop.start_x + cycle * drop.stride / LANES, 1.0) * (WIDTH + 200.0)
		if age >= 0.0:
			if drop.splash:
				_draw_splash(Vector2(x, drop.landing_y), age, Color(tint, alpha))
				draw_set_transform_matrix(slant)
			continue
		var length := drop.speed * 0.046
		var y := drop.landing_y + age * drop.speed
		var head_x := x + slope * (y - drop.landing_y)
		var margin := minf(head_x - length * slope, WIDTH - head_x) - width * 0.5
		if y <= length or margin <= 0.0:
			continue
		alpha *= smoothstep(length, length * 1.7, y) * smoothstep(0.0, 12.0, margin)
		alpha *= smoothstep(0.0, 0.028, -age)
		var left := x - slope * drop.landing_y - width * 0.5
		draw_texture_rect(_stroke, Rect2(left, y - length, width, length), false, Color(tint, alpha))


func _splash_coverage(at: Vector2) -> float:
	# На панораме мостовая уже рисует свои круги. Прежняя площадка
	# захватывала склон и часть деревьев перед стеной.
	# Запас под полное кольцо (радиус 18, сжатие 0.34), брызги и сглаживание.
	# Проверяем сразу весь путь, чтобы кольцо не исчезало посреди расширения.
	var bounds := Rect2(at - Vector2(20, 12), Vector2(40, 21))
	var on_a := not _custom_floor_a and (FLOOR_A.encloses(bounds) or FRONT_A.encloses(bounds))
	var on_b := FLOOR_B.encloses(bounds)
	return lerpf(1.0 if on_a else 0.0, 1.0 if on_b else 0.0, _surface_weight)


func _draw_splash(at: Vector2, age: float, tint: Color) -> void:
	var coverage := _splash_coverage(at)
	if coverage <= 0.0:
		return
	var phase := clampf(age / RIPPLE_TIME, 0.0, 1.0)
	var scale_at_depth := lerpf(0.60, 1.0, (at.y - BACK_Y) / (FRONT_Y - BACK_Y))
	var radius := (1.0 + 17.0 * phase * (2.0 - phase)) * scale_at_depth
	var alpha := tint.a * coverage * smoothstep(0.0, 0.08, phase) * (1.0 - phase)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.34))
	draw_arc(Vector2.ZERO, radius, 0.14, 2.82, 16, Color(tint, alpha * 1.3), 1.35, true)
	draw_arc(Vector2.ZERO, radius, 3.48, 5.94, 16, Color(tint, alpha * 0.84), 1.1, true)
	if phase < 0.4:
		draw_set_transform(at)
		var u := phase / 0.4
		var lift := 4.0 * u * (1.0 - u) * scale_at_depth
		var glint := Color(tint.lerp(Color("efc597"), 0.28), alpha * 1.7 * (1.0 - u))
		draw_circle(Vector2(-6.0 * u, -6.0 * lift), 1.05, glint, true, -1.0, true)
		draw_circle(Vector2((9.0 + 2.0 * _wind) * u, -9.0 * lift), 1.3, glint, true, -1.0, true)


func _draw_mist(tint: Color) -> void:
	var size := _mist.get_size()
	for i in range(5):
		var width := 720.0 - 57.0 * i
		var height := 132.0 - 14.0 * i
		var travel := _seconds * (37.0 + 13.0 * i) + 903.0 * i + 72.0 * _wind
		var x := fposmod(travel, WIDTH + width) - width
		var y := 100.0 + 109.0 * i + 12.0 * sin(_seconds * 0.67 + i * 2.1)
		var left := maxf(0.0, x)
		var span := minf(WIDTH, x + width) - left
		if span > 0.0:
			var source := Rect2((left - x) * size.x / width, 0, span * size.x / width, size.y)
			draw_texture_rect_region(_mist, Rect2(left, y, span, height), source, tint)


# Два небольших мягких мазка создаются один раз и переиспользуются при отрисовке.
func _make_stroke() -> Texture2D:
	var brush := Image.create_empty(12, 48, false, Image.FORMAT_RGBA8)
	for y in range(48):
		var v := y / 47.0
		var coverage := smoothstep(0.0, 0.78, v) * (1.0 - smoothstep(0.81, 1.0, v))
		for x in range(12):
			var u := absf(2.0 * x / 11.0 - 1.0)
			var alpha := coverage * (1.0 - smoothstep(0.0, 0.52 + v * 0.48, u))
			brush.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(brush)


func _make_mist() -> Texture2D:
	var brush := Image.create_empty(192, 48, false, Image.FORMAT_RGBA8)
	for x in range(192):
		var u := x / 191.0
		var taper := sin(PI * u)
		var axis := 0.53 - 0.11 * u + 0.072 * sin(11.0 * u) + 0.026 * sin(29.0 * u)
		var spread := 0.23 + 0.08 * sin(17.0 * u) + 0.04 * cos(39.0 * u)
		for y in range(48):
			var d := y / 47.0 - axis
			var veil := 1.0 - smoothstep(0.0, spread, absf(d))
			var curl := 1.0 - smoothstep(0.0, 0.09, absf(d - 0.16 * sin(13.0 * u)))
			brush.set_pixel(x, y, Color(1.0, 1.0, 1.0, taper * (veil * 0.68 + curl * 0.32)))
	return ImageTexture.create_from_image(brush)
