extends Node2D

## Один такт дворовых часов. Начало координат на земле между подошвами.
## В атласе десять точек на единицу позы. У лука два упругих плеча,
## тетива натянута даже в покое. Стрелы остаются в колчане.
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
var _tint := Color.WHITE
var _seconds := -1.0
var _wind := 0.0


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sample(0, Vector3.RIGHT, true)


func sample(seconds: float, sky: Vector3, reduced: bool) -> void:
	var t := 0.0 if reduced else fposmod(seconds, CYCLE)
	var wind := 0.0 if reduced else sky.z
	var day := sky.x * (1.0 - 0.54 * sky.y)
	var tint := Color("6582a6").lerp(Color.WHITE, day).lerp(Color.WHITE, 0.54)
	if _seconds == t and _tint == tint and _wind == wind:
		return
	_seconds = t
	_wind = wind
	_tint = tint
	_pose(t)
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
	elbow = _joint(shoulder, bow.origin, UPPER, LOWER)
	_bend(feel + 0.12 * _hold(t, 5.5, 6.18, 11.18, 11.25) + 0.88 * pow(aim, 1.5))
	var rest := draw_shoulder + Vector2(0.45 + 0.58 * breath, 20.05)
	var hand := rest.lerp(string, reach) + Vector2(2.2, 1.0) * sin(PI * reach)
	fingers = Vector3(hand.x, hand.y, 4.8 * aim)
	_draw_arm_pose(2.77 * aim)


func _bend(pull: float) -> void:
	# Поворот у рукояти сближает зарубки. Из неизменной длины каждой
	# половины тетивы получаем положение пальцев, в том числе на спуске.
	var bend := 0.311 * pull * pull
	top = bow * Transform2D(-bend, Vector2(0, -4))
	bottom = bow * Transform2D(bend, Vector2(1, -1), 0.0, Vector2(0, 4))
	var tip := Vector2(0, -4) + NOCK.rotated(-bend)
	var offset := sqrt(maxf(0.0, HALF_STRING * HALF_STRING - tip.y * tip.y))
	string = bow * Vector2(tip.x - offset, 0)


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
	_part(Rect2(850, 280, 100, 160), Vector2(900, 360), bow, _tint)
	_part(Rect2(660, 160, 80, 80), Vector2(700, 200), bow, _tint)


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
	_part(Rect2(0, 400, 200, 240), Vector2(105, 505),
			Transform2D(0.04 - 0.6 * cloak.get_rotation(), body * Vector2(-7.3, -0.1)), _tint)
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
