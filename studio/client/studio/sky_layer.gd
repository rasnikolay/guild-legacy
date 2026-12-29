extends Node2D

## Рисуем только над пейзажем. Вывески, кнопки и панели остаются выше
## этого узла, а их цвета и обработка ввода не зависят от погоды.
const Daylight := preload("daylight.gd")
const Valley := preload("desktop/yard/valley.gd")
const Cascade := preload("desktop/yard/cascade.gd")
const Parallax := preload("desktop/yard/parallax.gd")
const GLOW := preload("res://features/room_details/light.svg")
enum View { YARD, TERRACE, WORKSITE, LAND }

# Центры пламени на рисунке двора (1280×720) и двух видах стройки (1672×941).
const YARD_FIRES := [
	Vector2(499, 437), Vector2(577, 481), Vector2(698, 512), Vector2(1071, 509),
	Vector2(1151, 447), Vector2(823, 296), Vector2(935, 296), Vector2(835, 230),
	Vector2(923, 229), Vector2(1113, 320), Vector2(787, 618), Vector2(994, 620),
]
const SITE_FIRES := [
	Vector2(798, 269), Vector2(956, 269), Vector2(480, 536), Vector2(1101, 537),
	Vector2(684, 784), Vector2(1010, 786),
]

var view: View
var sky: Daylight
var parallax: Parallax
var frame := Rect2(0, 0, 1280, 720)
var reduced := false
var _last := -1
var _last_still := false


func _init(place: View) -> void:
	view = place
	visibility_changed.connect(_refresh)


func set_sky(source: Daylight) -> void:
	if sky == source:
		return
	if sky:
		sky.changed.disconnect(_sample)
	sky = source
	sky.changed.connect(_sample)
	_refresh()


func _refresh() -> void:
	_last = -1
	_sample()


func _sample() -> void:
	if not sky or not is_visible_in_tree():
		return
	var tick := floori(sky.seconds * 30.0)
	var still := reduced or sky.reduced
	if tick == _last and still == _last_still:
		return
	_last = tick
	_last_still = still
	if view == View.WORKSITE or view == View.LAND:
		get_parent().self_modulate = sky.tint
	queue_redraw()


# Два коротких пролёта разной длительности за шесть минут. Интервал
# между стаями существенно длиннее самого пролёта.
static func flight(time: float) -> float:
	var t := fposmod(time, 360.0)
	if t >= 8.0 and t <= 21.0:
		return (t - 8.0) / 13.0
	if t >= 167.0 and t <= 184.0:
		return (t - 167.0) / 17.0
	return -1.0


func _draw() -> void:
	if not sky or not frame.has_area():
		return
	var still := reduced or sky.reduced
	var t := sky.motion
	if view != View.TERRACE:
		var drift := 0.5 if still else 0.5 + 0.33 * sin(t * 0.047) + 0.09 * cos(t * 0.11)
		var center := frame.position + frame.size * Vector2(drift, 0.36)
		var span := frame.size * Vector2(0.82, 0.94)
		draw_texture_rect(GLOW, Rect2(center - span / 2.0, span), false,
				Color("ffe2a2", 0.125 * sky.sun))
	if view == View.YARD:
		Valley.paint(self, sky, still)
		Cascade.paint(self, sky, still, parallax.shift if parallax else Vector2.ZERO)
	if view == View.YARD or view == View.WORKSITE:
		_braziers(0.0 if still else t)
	if still:
		return
	if view in [View.WORKSITE, View.LAND] and sky.conditions.y > 0.0:
		_drizzle(t)
	var progress := flight(t)
	if progress < 0 or sky.sun < 0.02:
		return
	var returning := fposmod(t, 360.0) > 160.0
	var count := 2 if returning else 3
	for i in count:
		var u := progress - i * 0.036
		var fade := smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.78, 0.92, u))
		if fade <= 0.0:
			continue
		var x := 1.0 - u if returning else u
		var point: Vector2
		match view:
			View.YARD:
				point = Vector2(453 + 325 * x, 218 - 20 * x)
			View.TERRACE:
				point = Vector2(344 + 638 * x, 181 + 18 * x)
			View.WORKSITE:
				# Просвет у акведука. Если камера смотрит в нижнюю
				# часть картины, стая остаётся за пределами кадра.
				point = frame.position + frame.size * Vector2(0.012 + 0.27 * x, 0.14 - 0.07 * x)
			View.LAND:
				# Вид с высоты. Стая проходит над дальним краем долины.
				point = Vector2(get_parent().size.x * x, get_parent().size.y * (0.32 - x * 0.18))
		point.y += 7 * sin(u * TAU + 0.32 * i) + (9 if i == 1 else -5 * i)
		_bird(point, t, i, fade * sky.sun, returning)
	draw_set_transform(Vector2.ZERO)


func _braziers(time: float) -> void:
	# Ночная окраска пейзажа приглушает и нарисованный огонь.
	# Возвращаем свет в сердцевину жаровни и на ближайшую кладку.
	var dusk := (1.0 - smoothstep(0.12, 0.8, sky.conditions.x)) * (1.0 - 0.4 * sky.conditions.y)
	if dusk == 0.0:
		return
	var fires := YARD_FIRES if view == View.YARD else SITE_FIRES
	var unit := 1.0 if view == View.YARD else frame.size.x / 1672.0
	for i in fires.size():
		var center: Vector2 = frame.position + fires[i] * unit
		var strength := dusk * (0.92 + 0.08 * sin(time * 4.7 + 1.7 * i))
		var radius := Vector2.ONE * 60 * unit
		draw_texture_rect(GLOW, Rect2(center - radius, radius * 2), false, Color("ff842b", 0.34 * strength))
		radius = Vector2(12, 17) * unit
		draw_texture_rect(GLOW, Rect2(center - radius, radius * 2), false, Color("ffdf84", 0.78 * strength))


func _bird(point: Vector2, time: float, index: int, alpha: float, returning: bool) -> void:
	# Два-три взмаха, затем крыло распрямляется до следующего набора
	# высоты. Кисть отстаёт от плеча в начале каждого взмаха.
	var rhythm := time + 0.47 * index
	var flap := 1.0 - smoothstep(-0.25, 0.4, sin(rhythm * 1.76))
	var beat := rhythm * 11.6 + 0.35 * sin(rhythm * 1.7)
	var elbow := -1.55 - 1.45 * flap * sin(beat)
	var tip := -1.1 - 4.1 * flap * sin(beat - 0.49)
	var unit := (0.81 if view == View.LAND else 1.0) * (1.0 - index * 0.08)
	var tilt := 0.14 * sin(rhythm * 1.31) + (-0.42 if view == View.LAND else -0.06)
	draw_set_transform(point, tilt, Vector2(-unit if returning else unit, unit))
	var ink := Color("18202b", 0.95 * alpha)
	var rim := Color("ffedc5", 0.85 * alpha)
	draw_line(Vector2(-2.2, 0.9), Vector2(2.4, -0.5), ink, 1.8, true)
	for side in [-1, 1]:
		var wing := PackedVector2Array([Vector2.ZERO, Vector2(2.6 * side, elbow),
				Vector2(4.4 * side, lerpf(elbow, tip, 0.25)), Vector2(7.5 * side, tip)])
		draw_polyline(wing, ink, 1.55, true)
		draw_line(wing[0], wing[1], ink, 2.25, true)
		draw_line(wing[0] + Vector2.UP, wing[1] + Vector2.UP, rim, 0.85, true)
		draw_line(wing[1] + Vector2.UP, wing[2] + Vector2.UP, rim, 0.7, true)


func _drizzle(time: float) -> void:
	var area: Vector2 = get_parent().size
	var wet := sky.conditions.y
	var slope := 0.08 + 0.2 * sky.conditions.z
	# Начала траекторий заходят за правый край на величину сноса ветром.
	var width := area.x + area.y * slope
	for i in 96:
		var y := area.y * fposmod(i * 0.5698403 + time * (0.72 + 0.075 * (i % 7)), 1.0)
		var at := Vector2(fposmod(i * 0.75487766, 1.0) * width - y * slope, y)
		var length := 5.0 + i % 9
		draw_line(at, at + Vector2(-slope, 1) * length, Color("d0e3ff", wet * 0.27), 1.0, true)
