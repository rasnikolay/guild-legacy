extends Node2D

## Координаты относительно точки удара на верхней стороне заготовки.
## В smith.svg десять единиц рисунка на единицу позы. У каждой детали
## собственный центр вращения, длины костей и инструментов неизменны.
const ATLAS := preload("smith.svg")
const GLOW := preload("res://features/room_details/light.svg")
const RAYS := preload("res://places/a/particles/effect_2.png")
const CYCLE := 4.8
const INTERVAL := 1.6
const IMPACT := 1.08
const SPARK_DURATION := 0.31
const SPARK_RADIUS := 0.71
const UPPER := 11.3
const FOREARM := 10.4
const FACE := Vector2(16.1, 5.2)
const JAW := Vector2(-4.3, 0)
const LEFT_FOOT := Vector2(-46, 30)
const RIGHT_FOOT := Vector2(-28, 26.5)
# Разлёт окалины к краям бойка. В центре до отскока видна только вспышка.
const SPARKS := [
	Vector2(-27, -16), Vector2(-20, -35), Vector2(-9, -44),
	Vector2(13, -40), Vector2(19, -49), Vector2(26, -26), Vector2(35, -18),
]

var body: Transform2D
var neck: Transform2D
var hammer: Transform2D
var tongs: Transform2D
var shoulder: Vector2
var elbow: Vector2
var grip: Vector2
var spark_age := -1.0
var hearth: Vector2
var _tint := Color.WHITE
var _seconds := -1.0
var _draft := 0.0


# По двум точкам опоры строим треугольник плеча и предплечья.
# Локоть остаётся на нижней стороне дуги, в том числе в верхней точке.
static func _joint(start: Vector2, end: Vector2) -> Vector2:
	var span := end - start
	var length := span.length()
	var axis := span / length
	var along := (UPPER * UPPER - FOREARM * FOREARM + length * length) / (2.0 * length)
	var height := sqrt(maxf(0.0, UPPER * UPPER - along * along))
	return start + along * axis + height * Vector2(-axis.y, axis.x)


func pose(seconds: float) -> void:
	var cycle := fposmod(seconds, CYCLE)
	var t := cycle if cycle < INTERVAL else cycle - INTERVAL
	var raise := smoothstep(0.0, 0.82, t)
	# На замах уходит больше времени, чем на ускоряющийся удар.
	var fall := clampf((t - 0.82) / (IMPACT - 0.82), 0.0, 1.0)
	var up := raise * (1.0 - fall * fall * (2.5 - 1.5 * fall))
	spark_age = t - IMPACT
	var recoil := smoothstep(0.04, 0.16, spark_age) * (1.0 - smoothstep(0.16, 0.43, spark_age))
	var rest := 1.0 - raise + smoothstep(1.25, INTERVAL, t)
	var shift := 1.0 - up - rest
	var hip := Vector2(-35.6 - 1.9 * up + 2.8 * shift, 1.6 - 1.8 * up + 1.2 * shift)
	var lean := 0.23 - 0.12 * up + 0.22 * shift - 0.04 * recoil
	body = Transform2D(lean, hip)
	neck = Transform2D(0.29 - 0.11 * shift, body * Vector2(1.9, -19.7))
	shoulder = body * Vector2(-3.9, -15.5)
	var hand := -FACE + Vector2(2.5 * sin(PI * up) - 4.7 * up, -18.4 * up)
	hand += Vector2(-0.7, -3.2) * rest + Vector2(-0.4, -2.2) * recoil
	hammer = Transform2D(-1.91 * up - 0.32 * rest - 0.27 * recoil, hand)
	elbow = _joint(shoulder, hand)
	# Клещи поворачиваются вокруг губок. В паузе мастер меняет хват,
	# не сдвигая железо с рабочей плоскости.
	var turn := sin(PI * smoothstep(3.0, 4.55, cycle))
	var angle := 0.08 * up + 0.21 * turn
	tongs = Transform2D(angle, Vector2(-4.3, 1.0) - JAW.rotated(angle))
	grip = tongs * Vector2(-18.5, 0)


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func sample(seconds: float, shade: Color, draft: float) -> void:
	var tint := shade.lerp(Color.WHITE, 0.54)
	if _seconds == seconds and _tint == tint:
		return
	_seconds = seconds
	_tint = tint
	_draft = draft
	pose(seconds)
	queue_redraw()


func _draw() -> void:
	_flames()
	_worker()
	draw_set_transform(Vector2.ZERO)
	_anvil(self, _tint)
	_tools()


# Привязка заднего плана к очагу на самой панораме. До появления
# мастера наковальня остаётся на месте, без огня на рабочей грани.
static func station(surface: Node2D, shade: Color, active: bool) -> void:
	_region(surface, Rect2(0, 0, 600, 400), Vector2(300, 340), shade.lerp(Color.WHITE, 0.4))
	if not active:
		_anvil(surface, shade)


static func _anvil(surface: Node2D, tint: Color) -> void:
	_region(surface, Rect2(0, 400, 600, 400), Vector2(300, 460), tint)


static func _region(surface: Node2D, rect: Rect2, pivot: Vector2, tint: Color) -> void:
	var dst := Rect2((rect.position - pivot) * 0.1, rect.size * 0.1)
	var src := Rect2(rect.position * 0.5, rect.size * 0.5)
	surface.draw_texture_rect_region(ATLAS, dst, src, tint)


func _part(rect: Rect2, pivot: Vector2, joint: Transform2D, tint: Color) -> void:
	draw_set_transform_matrix(joint)
	_region(self, rect, pivot, tint)


func _flames() -> void:
	# Высота ограничена аркой проёма. Разные периоды смещают вершины
	# языков относительно друг друга, угли остаются на поду.
	var heat := 0.76 + 0.12 * _draft + 0.09 * sin(6.6 * _seconds)
	for i in range(-2, 3):
		var phase := 5.3 * _seconds + i * 2.3
		var sway := 0.12 * sin(phase) + 0.06 * sin(phase * 1.37)
		var height := 0.8 - absf(i) * 0.12 + 0.17 * _draft + 0.11 * sin(phase * 1.46)
		var offset := 200.0 if i % 2 else 0.0
		var root := hearth + Vector2(4.4 * i, 0)
		var flame := Transform2D(sway, Vector2(0.58, height), 0.0, root)
		_part(Rect2(1400 + offset, 520, 200, 280), Vector2(1500 + offset, 750), flame,
				Color(Color.WHITE, heat))
	_part(Rect2(1400, 800, 380, 210), Vector2(1590, 900),
			Transform2D(0.0, hearth), Color(Color.WHITE, heat))


func _shadow(at: Vector2, size: Vector2) -> void:
	var floor_pose := Transform2D(0.0, size, 0.0, at)
	_part(Rect2(0, 800, 600, 200), Vector2(300, 900), floor_pose, Color.WHITE)


func _leg(foot: Vector2, side: float, tone: Color) -> void:
	var hip := body.origin + Vector2(4.5 * side, 0)
	var bend := 0.12 - 0.09 * side + 0.025 * (body.origin.x + 35.6)
	var knee := foot - Vector2(0, 14.2).rotated(bend)
	_part(Rect2(960, 400, 200, 220), Vector2(1000, 510), Transform2D(hip.angle_to_point(knee), hip), tone)
	_part(Rect2(1160, 400, 240, 280), Vector2(1250, 460), Transform2D(bend, knee), tone)


func _arm(start: Vector2, joint: Vector2, hand: Vector2, tone: Color) -> void:
	_part(Rect2(960, 0, 200, 200), Vector2(1010, 100), Transform2D(start.angle_to_point(joint), start), tone)
	_part(Rect2(960, 200, 200, 200), Vector2(1010, 300), Transform2D(joint.angle_to_point(hand), joint), tone)


func _worker() -> void:
	var far := Color("bd9b86") * _tint
	_shadow(Vector2(-38, 29), Vector2(1.1, 0.87))
	for foot: Vector2 in [LEFT_FOOT, RIGHT_FOOT]:
		_shadow(foot + Vector2(3, 0), Vector2(0.47, 0.42))
	_leg(RIGHT_FOOT, 1.0, far)
	_leg(LEFT_FOOT, -1.0, _tint)
	var other := body * Vector2(5.2, -15.5)
	_arm(other, _joint(other, grip), grip, far)
	_part(Rect2(600, 480, 360, 260), Vector2(780, 540),
			Transform2D(body.get_rotation() * 0.32, body.origin), _tint)
	_part(Rect2(600, 0, 360, 480), Vector2(780, 290), body, _tint)
	_part(Rect2(1160, 0, 240, 240), Vector2(1260, 170), neck, _tint)


func _tools() -> void:
	draw_set_transform(Vector2.ZERO)
	draw_texture_rect(GLOW, Rect2(-20, -12, 42, 26), false, Color("ff6a1e", 0.52))
	_part(Rect2(1400, 400, 400, 120), Vector2(1600, 450), Transform2D.IDENTITY, Color.WHITE)
	_part(Rect2(1360, 200, 420, 200), Vector2(1700, 290), tongs, _tint)
	var glove := Rect2(1160, 240, 200, 160)
	var palm := Vector2(1260, 320)
	_part(glove, palm, Transform2D(tongs.get_rotation(), grip), _tint)
	_arm(shoulder, elbow, hammer.origin, _tint)
	_part(Rect2(1400, 0, 400, 200), Vector2(1520, 100), hammer, _tint)
	_part(glove, palm, hammer, _tint)
	if has_sparks():
		_sparks()


func has_sparks() -> bool:
	return spark_age >= 0.0 and spark_age < SPARK_DURATION


func spark_position(stride: Vector2) -> Vector2:
	var age := spark_age / SPARK_DURATION
	return stride * age + Vector2.DOWN * 37.0 * age * age


func _sparks() -> void:
	draw_set_transform(Vector2.ZERO)
	var age := spark_age / SPARK_DURATION
	var flash := 1.0 - smoothstep(0.06, 0.31, age)
	if flash > 0.0:
		var radius := 13.0 + 26.0 * age
		draw_texture_rect_region(RAYS, Rect2(-radius, -radius * 0.8, 2 * radius, radius * 0.8),
				Rect2(0, 0, 256, 128), Color("ffdc86", flash))
		draw_texture_rect(GLOW, Rect2(-14, -12, 28, 24), false, Color("fff3b7", flash))
	var glow := 1.0 - smoothstep(0.44, 1.0, age)
	for stride: Vector2 in SPARKS:
		var point := spark_position(stride)
		var tail := (stride + Vector2.DOWN * 74.0 * age) * minf(age, 0.09)
		draw_texture_rect(GLOW, Rect2(point - Vector2(4, 4), Vector2(8, 8)), false,
				Color("ff811c", 0.88 * glow))
		draw_line(point - tail, point, Color("ffac2a", glow), 0.86, true)
		draw_circle(point, SPARK_RADIUS, Color("fff9b8", glow), true, -1.0, true)
