extends Node2D

## Один такт дворовых часов. Начало координат на земле между подошвами.
## В атласе десять точек на единицу позы. У лука два упругих плеча,
## тетива натянута даже в покое. Цель задаётся в координатах лучника.
const ATLAS := preload("ranger.svg")
const CYCLE := 16.0
const UPPER := 10.1
const LOWER := 10.5
const THIGH := 15.65
const SHIN := 15.45
const BACK_ANKLE := Vector2(-8, -3.2)
const FRONT_ANKLE := Vector2(6, -3.2)
const NOCK := Vector2(-5.8, -21.0)
const HALF_STRING := 25.0
const SHAFT := 28.0
const NOCKED := 6.32
const RELEASE := 8.85
const LAUNCH := RELEASE + 0.05
const IMPACT := LAUNCH + 0.30

var body: Transform2D
var head: Transform2D
var tail: Transform2D
var cloak: Transform2D
var bow: Transform2D
var top: Transform2D
var bottom: Transform2D
var string: Vector2
var shoulder: Vector2
var elbow: Vector2
var draw_shoulder: Vector2
var draw_elbow: Vector3
var fingers: Vector3
var arrow := Transform2D.IDENTITY # начало в наконечнике, ось X вдоль древка
var arrow_alpha := 0.0
var _target := Vector2.ZERO
var _launch: Vector2
var _tint := Color.WHITE
var _seconds := -1.0
var _wind := 0.0


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Точка схода с тетивы не зависит от того, попал ли спуск в кадр.
	_pose(LAUNCH)
	_bend(0.0)
	_launch = string
	sample(0, Vector3.RIGHT, true)


func sample(seconds: float, sky: Vector3, reduced: bool, target := Vector2.ZERO) -> void:
	var t := 0.0 if reduced else fposmod(seconds, CYCLE)
	# На двух следующих прицеливаниях только отрабатывает стойку.
	if (t < 5.37 or t >= 12.46 or fposmod(seconds, CYCLE * 3) >= CYCLE
			or not target.is_finite() or target.x <= _launch.x + SHAFT):
		target = Vector2.ZERO
	var wind := 0.0 if reduced else sky.z
	var day := sky.x * (1.0 - 0.54 * sky.y)
	var tint := Color("6582a6").lerp(Color.WHITE, day).lerp(Color.WHITE, 0.54)
	if _seconds == t and _tint == tint and _wind == wind and _target == target:
		return
	_seconds = t
	_wind = wind
	_tint = tint
	_target = target
	arrow_alpha = 0.0
	arrow = Transform2D.IDENTITY
	_pose(t)
	if _target != Vector2.ZERO:
		_arrow_pose(t)
	queue_redraw()


static func _hold(t: float, start: float, high: float, low: float, end: float) -> float:
	return smoothstep(start, high, t) * (1.0 - smoothstep(low, end, t))


func _pose(t: float) -> void:
	var phase := TAU * t / CYCLE
	var reach := _hold(t, 2.45, 3.55, 11.25, 12.46)
	var check := _hold(t, 1.94, 3.12, 5.34, 6.23)
	var feel := 0.23 * _hold(t, 3.60, 4.15, 4.28, 4.87)
	feel += 0.12 * _hold(t, 4.92, 5.28, 5.35, 5.73)
	var aim := _hold(t, 6.18, 7.94, 9.45, 11.18)
	var lift := 1.0 - pow(1.0 - aim, 1.55)
	var brace := _hold(t, 5.84, 7.55, 9.66, 11.5)
	var breath := sin(phase * 4.0) * (1.0 - 0.92 * brace)
	# Сначала перенос веса на переднюю ногу, затем разворот плеч.
	var hip := Vector2(-1.3 + 0.16 * sin(phase * 2.0) + 1.7 * brace - 0.36 * check,
			-33.3 + 0.28 * check + 0.63 * brace + 0.18 * breath)
	var lean := 0.025 + 0.07 * reach - 0.118 * lift + 0.012 * breath
	body = Transform2D(lean, hip)
	head = Transform2D(0.03 + 0.32 * check - 0.08 * brace + 0.018 * breath,
			body * Vector2(1.1, -21.6 - 0.14 * breath))
	var breeze := sin(5.0 * phase) * _wind
	var sway := sin(PI * aim) * (1.0 if t < 9.0 else -1.0)
	tail = Transform2D(0.10 * breath + 0.22 * check + 0.18 * sway + 0.10 * breeze,
			head * Vector2(-3.45, -7.65))
	cloak = Transform2D(0.06 + 0.1 * sway + 0.043 * sin(phase * 3.0) + 0.052 * breeze,
			body * Vector2(-3.6, -16.7))

	shoulder = body * Vector2(3.9, -16.3)
	draw_shoulder = body * Vector2(-3.9, -16.3)
	# При проверке держит тетиву перед лицом, при полном натяжении — у скулы.
	var grip := Vector2(14.9, 6.65 + 0.33 * breath).lerp(Vector2(13.8, 5.0), reach)
	grip += Vector2(0.2, -9.2) * lift + Vector2(5.57 * aim, -1.6) * aim
	var angle := lerpf(-0.02 + 0.025 * breath, -0.025, reach) + 0.025 * lift
	bow = Transform2D(angle, shoulder + grip)
	var pull := feel + 0.12 * _hold(t, 5.5, 6.18, 11.18, 11.25) + 0.88 * pow(aim, 1.5)
	if _target != Vector2.ZERO:
		pull *= 1.0 - _hold(t, 5.37, 5.48, NOCKED, 6.62)
	_bend(pull)
	var rest := draw_shoulder + Vector2(0.45 + 0.58 * breath, 20.05)
	var hand := rest.lerp(string, reach) + Vector2(2.2, 1.0) * sin(PI * reach)
	fingers = Vector3(hand.x, hand.y, 4.8 * aim)
	if _target != Vector2.ZERO:
		_practice(t, rest)
	elbow = _joint(shoulder, bow.origin, UPPER, LOWER)
	_draw_arm_pose(2.77 * aim)


func _quiver() -> Transform2D:
	return Transform2D(0.04 - 0.6 * cloak.get_rotation(), body * Vector2(-7.3, -0.1))


func _practice(t: float, rest: Vector2) -> void:
	if t < RELEASE:
		var feather := _quiver() * Vector2(3.8, -8.3)
		fingers = fingers.lerp(Vector3(feather.x, feather.y, 2.4), _hold(t, 5.48, 5.83, 5.92, NOCKED))
		return
	# Кисть отходит вдоль скулы, тетива уходит вперёд независимо от неё.
	fingers += Vector3(-2.1, 0.52, 0) * _hold(t, RELEASE, 8.99, 9.16, 9.94)
	fingers = fingers.lerp(Vector3(rest.x, rest.y, 0), smoothstep(9.40, 11.18, t))
	if t < LAUNCH:
		var u := (t - RELEASE) / (LAUNCH - RELEASE)
		_bend(1.0 - u * u)
		return
	var after := t - LAUNCH
	var recoil := _hold(after, 0.0, 0.085, 0.11, 0.46)
	bow.origin += Vector2(-0.74, 0.52) * recoil
	bow = bow * Transform2D(0.062 * exp(-8.0 * after) * sin(39.0 * after), Vector2.ZERO)
	_bend(-0.32 * exp(-11.0 * after) * sin(87.0 * after))


func _arrow_pose(t: float) -> void:
	arrow_alpha = _hold(t, 5.83, 6.02, 10.65, 11.25)
	if arrow_alpha <= 0.0: return
	# Касательная на сходе продолжает древко. В полёте направление следует
	# производной параболы, после касания вращение идёт вокруг острия.
	var rise := Vector2.UP * (_target.x - _launch.x) * 0.105
	var axis := (_target - _launch + rise).normalized()
	if t < LAUNCH:
		var angle := lerp_angle(1.96, axis.angle(), smoothstep(5.88, NOCKED, t))
		var nock := Vector2(fingers.x, fingers.y) if t < RELEASE else string
		arrow = Transform2D(angle, nock + Vector2.from_angle(angle) * SHAFT)
		return
	var start := _launch + axis * SHAFT
	var u := minf(1, (t - LAUNCH) / (IMPACT - LAUNCH))
	var tip := _target if t >= IMPACT else start.lerp(_target, u) + rise * u * (1.0 - u)
	var tangent := _target - start + rise * (1.0 - 2.0 * u)
	var hit := maxf(t - IMPACT, 0.0)
	var wobble := 0.082 * sin(hit * 69.0) * exp(-8.4 * hit)
	arrow = Transform2D(tangent.angle() + wobble, tip)


func _bend(pull: float) -> void:
	# Поворот у рукояти сближает зарубки. Из неизменной длины каждой
	# половины тетивы получаем положение пальцев, в том числе на спуске.
	var bend := 0.311 * pull * pull
	top = bow * Transform2D(-bend, Vector2(0, -4))
	bottom = bow * Transform2D(bend, Vector2(1, -1), 0.0, Vector2(0, 4))
	var tip := Vector2(0, -4) + NOCK.rotated(-bend)
	var offset := sqrt(maxf(0.0, HALF_STRING * HALF_STRING - tip.y * tip.y))
	string = bow * Vector2(tip.x - signf(pull) * offset, 0)


# Ближний локоть выходит из плоскости картины к зрителю и уходит назад.
# Вращаем его вокруг прямой плечо — кисть, сохраняя обе длины в пространстве.
func _draw_arm_pose(swivel: float) -> void:
	var start := Vector3(draw_shoulder.x, draw_shoulder.y, 0.0)
	var span := fingers - start
	var axis := span.normalized()
	var across := Vector3(-axis.y, axis.x, 0.0).normalized()
	var along := (UPPER * UPPER - LOWER * LOWER + span.length_squared()) / (2.0 * span.length())
	var radius := sqrt(maxf(0.0, UPPER * UPPER - along * along))
	draw_elbow = start + axis * along + across.rotated(axis, swivel) * radius


static func _joint(start: Vector2, end: Vector2, upper: float, lower: float) -> Vector2:
	var span := end - start
	var axis := span.normalized()
	var along := (upper * upper - lower * lower + span.length_squared()) / (2.0 * span.length())
	var bend := sqrt(maxf(0.0, upper * upper - along * along))
	return start + along * axis + Vector2(-axis.y, axis.x) * bend


func _part(rect: Rect2, pivot: Vector2, pose: Transform2D, tint: Color) -> void:
	draw_set_transform_matrix(pose)
	var dst := Rect2((rect.position - pivot) * 0.1, rect.size * 0.1)
	draw_texture_rect_region(ATLAS, dst, rect, tint)


func _shadow(at: Vector2, extent: Vector2) -> void:
	_part(Rect2(0, 660, 440, 120), Vector2(220, 720),
			Transform2D(0.0, extent, 0.0, at), Color.WHITE)


func _leg(ankle: Vector2, side: float, tint: Color) -> void:
	var hip := body.origin + Vector2(2.4 * side, 0)
	# Обратный порядок точек даёт колено, обращённое к мишени.
	var knee := _joint(ankle, hip, SHIN, THIGH)
	_part(Rect2(480, 340, 260, 120), Vector2(532, 400),
			Transform2D(hip.angle_to_point(knee), hip), tint)
	_part(Rect2(480, 460, 130, 240), Vector2(549, 500),
			Transform2D(knee.angle_to_point(ankle) - PI / 2.0, knee), tint)
	_part(Rect2(610, 460, 150, 100), Vector2(665, 516), Transform2D(0, ankle), tint)


func _arm(start: Vector2, hinge: Vector2, end: Vector2, tint: Color) -> void:
	var upper := Vector2(start.distance_to(hinge) / UPPER, 1)
	var lower := Vector2(hinge.distance_to(end) / LOWER, 1)
	_part(Rect2(480, 160, 180, 100), Vector2(520, 210),
			Transform2D(start.angle_to_point(hinge), upper, 0, start), tint)
	_part(Rect2(480, 260, 180, 80), Vector2(512, 300),
			Transform2D(hinge.angle_to_point(end), lower, 0, hinge), tint)


func _weapon() -> void:
	draw_set_transform(Vector2.ZERO)
	var thread := PackedVector2Array([top * NOCK, string, bottom * NOCK])
	draw_polyline(thread, Color("2c1a17", 0.75), 0.78, true)
	draw_polyline(thread, Color("ffe6af") * _tint, 0.38, true)
	for limb: Transform2D in [top, bottom]:
		_part(Rect2(830, 0, 160, 270), Vector2(942, 246), limb, _tint)
	if arrow_alpha > 0.0:
		_draw_arrow()
	_part(Rect2(850, 280, 100, 160), Vector2(900, 360), bow, _tint)
	_part(Rect2(660, 160, 80, 80), Vector2(700, 200), bow, _tint)


func _draw_arrow() -> void:
	draw_set_transform_matrix(arrow)
	var tone := Color(_tint, arrow_alpha)
	var nock := Vector2(-SHAFT, 0)
	var ink := Color("321c1b") * tone
	draw_line(nock, Vector2(-0.8, 0), ink, 1.32, true)
	draw_line(nock, Vector2(-2, 0), Color("efb966") * tone, 0.55, true)
	# Льняное оперение с тем же вырезом, что на стрелах в колчане.
	draw_colored_polygon(PackedVector2Array([nock, Vector2(-27, -1.53), Vector2(-22.8, -1.14),
			Vector2(-21.0, 0), Vector2(-22.8, 1.14), Vector2(-27, 1.53)]), ink)
	draw_colored_polygon(PackedVector2Array([Vector2(-26.6, -1.08), Vector2(-23, -0.82),
			Vector2(-21.9, 0), Vector2(-26.9, -0.22)]), Color("ffedb3") * tone)
	draw_colored_polygon(PackedVector2Array([Vector2(-26.9, 0.22), Vector2(-21.9, 0),
			Vector2(-23, 0.82), Vector2(-26.6, 1.08)]), Color("bf7736") * tone)
	draw_colored_polygon(PackedVector2Array([Vector2(-3.3, -1.24), Vector2.ZERO,
			Vector2(-3.3, 1.24)]), ink)
	draw_colored_polygon(PackedVector2Array([Vector2(-2.9, -0.86), Vector2(-0.45, 0),
			Vector2(-2.9, 0.24)]), Color("e9eef0") * tone)


func _draw() -> void:
	var far := Color("b8a59a") * _tint
	_shadow(Vector2(1, -0.4), Vector2(1, 0.86))
	for ankle: Vector2 in [BACK_ANKLE, FRONT_ANKLE]:
		_shadow(ankle + Vector2(1.8, 3.0), Vector2(0.41, 0.29))
	_part(Rect2(240, 220, 240, 360), Vector2(395, 280), cloak, _tint)
	_leg(FRONT_ANKLE, 1.0, far)
	_leg(BACK_ANKLE, -1.0, _tint)
	_arm(shoulder, elbow, bow.origin, far)
	_part(Rect2(0, 0, 240, 400), Vector2(120, 240), body, _tint)
	_part(Rect2(0, 400, 200, 240), Vector2(105, 505), _quiver(), _tint)
	_part(Rect2(660, 0, 140, 160), Vector2(770, 30), tail, _tint)
	_part(Rect2(480, 0, 180, 160), Vector2(550, 125), head, _tint)
	var joint := Vector2(draw_elbow.x, draw_elbow.y)
	var palm := Vector2(fingers.x, fingers.y)
	_part(Rect2(240, 0, 240, 220), Vector2(360, 80),
			Transform2D(body.get_rotation(), body * Vector2(0, -16.4)), _tint)
	_weapon()
	_arm(draw_shoulder, joint, palm, _tint)
	_part(Rect2(740, 160, 80, 80), Vector2(780, 200),
			Transform2D(joint.angle_to_point(palm), palm), _tint)
	draw_set_transform(Vector2.ZERO)
