extends Node2D

## Веста у ворот. Время и свет приходят от общего неба двора.
## Анатомические привязки даны в координатах исходной стойки на рисунке.
const ART := preload("warden.svg")
const UNIT := 0.085
const SOLES := Vector2(208, 866)
const MODEL := Transform2D(Vector2.RIGHT * UNIT, Vector2.DOWN * UNIT, -SOLES * UNIT)
const CYCLE := 26.0
const HIP := Vector2(229, 390)
const NECK := Vector2(202, 229)
const SHIELD_TIP := Vector2(73, 866)
const SHOULDER := Vector2(132, 274)
const ELBOW := Vector2(82, 362)
const WRIST := Vector2(156, 388)
const FAR_SHOULDER := Vector2(274, 298)
const FAR_ELBOW := Vector2(320, 407)
const FAR_WRIST := Vector2(346, 493)
const KNUCKLE := Vector2(347, 520)

var _body := Transform2D.IDENTITY
var _head := Transform2D.IDENTITY
var _face := Transform2D.IDENTITY
var _cape := Transform2D.IDENTITY
var _skirt := Transform2D.IDENTITY
var _ribbon := Transform2D.IDENTITY
var _earring := Transform2D.IDENTITY
var _shield := Transform2D.IDENTITY
var _upper := Transform2D.IDENTITY
var _forearm := Transform2D.IDENTITY
var _sleeve := Transform2D.IDENTITY
var _bracer := Transform2D.IDENTITY
var _palm := Transform2D.IDENTITY
var _fingers := Transform2D.IDENTITY
var _hand_in_front := false
var _eyes := 1.0
var _light := Color.WHITE
var _last_time := -1.0
var _last_sky := Vector3.INF


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func sample(seconds: float, sky: Vector3, reduced: bool) -> void:
	var time := 0.0 if reduced else seconds
	if time == _last_time and sky == _last_sky:
		return
	_last_time = time
	_last_sky = sky
	# sky.x — дневной свет, y — осадки, z — ветер. В сумерках тёплая
	# кромка от жаровен остаётся на лице и металле.
	var day := sky.x * (1.0 - 0.54 * sky.y)
	_light = Color("99a4c0").lerp(Color.WHITE, day)
	_pose(fposmod(time, CYCLE), 0.0 if reduced else sky.z, 0.0 if reduced else sky.y)
	queue_redraw()


static func _hold(t: float, start: float, rise: float, fall: float, end: float) -> float:
	return smoothstep(start, rise, t) * (1.0 - smoothstep(fall, end, t))


# Совместить точку крепления на детали с её положением в текущей позе.
static func _at(pin: Vector2, target: Vector2, angle: float) -> Transform2D:
	return Transform2D(angle, target - pin.rotated(angle))


func _pose(t: float, wind: float, rain: float) -> void:
	var phase := TAU * t / CYCLE
	var breath := sin(6.0 * phase) + 0.13 * sin(12.0 * phase)
	var breeze := wind * (0.68 * sin(9.0 * phase) + 0.32 * sin(17.0 * phase))
	var look := _hold(t, 2.7, 3.4, 4.65, 5.4) + _hold(t, 16.4, 17.0, 18.5, 19.35)
	var lift := _hold(t, 6.7, 7.7, 10.9, 11.9)
	var shift := _hold(t, 17.6, 18.55, 19.6, 20.6)
	var reach := _hold(t, 7.5, 8.5, 10.15, 11.0)
	var curl := _hold(t, 8.5, 8.83, 8.91, 9.25) + _hold(t, 9.31, 9.65, 9.76, 10.1)
	# Сначала вес переходит на ногу со стороны щита, затем свободная
	# рука указывает на ворота. Подошвы остаются на камнях.
	var load_side := _hold(t, 6.35, 7.15, 7.75, 8.6) + _hold(t, 17.35, 18.0, 19.8, 20.75)
	var step := Vector2(7.0 * reach - 9.0 * load_side - 3.0 * look,
			-3.1 * breath + 4.5 * load_side + 1.7 * curl)
	var lean := 0.035 * reach - 0.031 * load_side - 0.032 * look + 0.007 * breath
	# Щит уже снова стоит на камнях. Сначала ветер подхватывает плащ,
	# затем Веста подаётся навстречу порыву и стирает воду со лба.
	var wet := smoothstep(0.2, 0.7, rain)
	var pressure := smoothstep(0.25, 0.9, wind)
	var gust := wet * pressure * _hold(t, 20.95, 21.96, 23.26, 25.18)
	gust *= 0.92 + 0.08 * sin(14.0 * phase)
	var duck := wet * (0.85 + 0.15 * pressure) * _hold(t, 21.02, 22.38, 24.26, 25.24)
	var cover := wet * _hold(t, 21.30, 22.70, 24.20, 25.50)
	step += Vector2(5, 14) * duck
	lean += 0.14 * duck
	_body = _at(HIP, HIP + step, lean)
	_skirt = _at(HIP, HIP + step, -0.015 * breeze - 0.3 * lean)
	_cape = _at(NECK, _body * NECK, 0.031 * breeze - 0.44 * lean + 0.49 * gust)
	_carry(lift, shift)
	_signal(reach, curl, breath, cover, smoothstep(23.38, 24.06, t))
	_watch(t, look, reach, breath, breeze, duck, gust)


func _carry(lift: float, shift: float) -> void:
	var tip := SHIELD_TIP + Vector2(25.0 * lift - 18.0 * shift, -32.0 * lift - 42.0 * shift)
	_shield = _at(SHIELD_TIP, tip, -0.072 * lift + 0.077 * shift)
	var shoulder := _body * SHOULDER
	var wrist := _shield * WRIST
	# Две кости постоянной длины. Локоть остаётся снаружи щита.
	var arm := ELBOW - SHOULDER
	var fore := WRIST - ELBOW
	var span := wrist - shoulder
	var along := (arm.length_squared() - fore.length_squared() + span.length_squared()) / (2.0 * span.length())
	var high := sqrt(maxf(0.0, arm.length_squared() - along * along))
	var joint := shoulder + span.normalized() * along + Vector2(-span.y, span.x).normalized() * high
	_upper = _at(SHOULDER, shoulder, arm.angle_to(joint - shoulder))
	_forearm = _at(ELBOW, joint, fore.angle_to(wrist - joint))


func _signal(reach: float, curl: float, breath: float, cover: float, wipe: float) -> void:
	# Локоть сгибается раньше, чем поднимается плечо. При обратном
	# движении кисть отходит от щеки и лишь затем распрямляется рука.
	var swing := cover * (0.4 + 0.6 * cover)
	var bend := cover * (1.55 - 0.55 * cover)
	var upper := -0.84 * reach + 0.013 * breath - (1.87 - 0.42 * wipe) * swing
	var fore := -1.39 * reach - 0.37 * curl - (3.93 - 0.25 * wipe) * bend
	var palm := -1.75 * reach - 0.52 * curl - (4.23 - 0.13 * wipe) * bend
	var fingers := 0.22 - 2.04 * reach - 1.47 * curl - (4.64 - 0.04 * wipe) * bend
	_sleeve = _at(FAR_SHOULDER, _body * FAR_SHOULDER, upper)
	_bracer = _at(FAR_ELBOW, _sleeve * FAR_ELBOW, fore)
	_palm = _at(FAR_WRIST, _bracer * FAR_WRIST, palm)
	_fingers = _at(KNUCKLE, _palm * KNUCKLE, fingers)
	# Меняем порядок рисования, когда предплечье целиком за силуэтом сбоку.
	_hand_in_front = cover > 0.55


func _watch(t: float, look: float, reach: float, breath: float, breeze: float,
		duck: float, gust: float) -> void:
	# Взгляд уходит к площади. При повороте нос и линия глаз смещаются
	# по лицу, а серьга качается относительно мочки уха.
	var turn := look + 0.52 * reach
	var nod := -0.105 * turn + 0.063 * reach + 0.018 * breath + 0.39 * duck
	_head = _at(NECK, _body * NECK + Vector2(-5.0 * turn, 0.0), nod)
	_face = _head * Transform2D(0.0, Vector2(-10.0 * turn, 2.8 * turn))
	var pin := Vector2(180, 192)
	_earring = _at(pin, _head * pin, 0.17 * breeze - 0.7 * nod + 0.46 * gust)
	pin = Vector2(158, 166)
	_ribbon = _at(pin, _head * pin, 0.28 * breeze + 0.4 * nod + 0.65 * gust)
	_eyes = 1.0
	for blink in [2.95, 5.02, 11.63, 16.61, 19.1, 23.73]:
		_eyes -= _hold(t - blink, 0.0, 0.054, 0.088, 0.17)
	_eyes *= 1.0 - 0.57 * duck


# region — прямоугольник атласа, corner — его левый верхний угол в стойке.
func _part(region: Rect2, corner: Vector2, pose: Transform2D, tint := Color.WHITE) -> void:
	draw_set_transform_matrix(MODEL * pose)
	draw_texture_rect_region(ART, Rect2(corner, region.size), region, _light * tint)


func _shadow(center: Vector2, radius: Vector2, strength: float) -> void:
	draw_set_transform_matrix(MODEL)
	draw_texture_rect_region(ART, Rect2(center - radius, 2.0 * radius),
			Rect2(0, 900, 480, 118), Color(Color.WHITE, strength))


func _draw_free_hand() -> void:
	_part(Rect2(1112, 208, 156, 132), Vector2(266, 380), _bracer)
	_part(Rect2(1112, 452, 112, 112), Vector2(304, 468), _fingers)
	_part(Rect2(1112, 340, 112, 112), Vector2(304, 468), _palm)


func _draw() -> void:
	var tip := _shield * SHIELD_TIP
	_shadow(Vector2(201, 856), Vector2(220, 37), 0.66)
	_shadow(Vector2(140, 864), Vector2(69, 13), 0.93)
	_shadow(Vector2(298, 855), Vector2(94, 13), 0.82)
	_shadow(Vector2(tip.x, 866), Vector2(35, 10), 0.86 * smoothstep(820, 866, tip.y))
	_part(Rect2(0, 0, 320, 600), Vector2(64, 200), _cape)
	_part(Rect2(476, 400, 144, 224), Vector2(208, 530), Transform2D.IDENTITY)
	_part(Rect2(476, 624, 164, 180), Vector2(208, 696), Transform2D.IDENTITY)
	_part(Rect2(320, 400, 156, 224), Vector2(78, 532), Transform2D.IDENTITY)
	_part(Rect2(320, 624, 156, 180), Vector2(64, 700), Transform2D.IDENTITY)
	_part(Rect2(1112, 0, 168, 208), Vector2(236, 250), _sleeve)
	if not _hand_in_front:
		_draw_free_hand()
	_part(Rect2(320, 0, 300, 400), Vector2(80, 352), _skirt)
	_part(Rect2(620, 0, 300, 300), Vector2(60, 170), _body)
	_part(Rect2(704, 736, 112, 112), Vector2(68, 126), _ribbon)
	_part(Rect2(620, 300, 184, 160), Vector2(90, 78), _head)
	_part(Rect2(804, 300, 116, 100), Vector2(164, 128), _face)
	_part(Rect2(804, 400, 116, 100), Vector2(164, 128), _face, Color(Color.WHITE, _eyes))
	_part(Rect2(640, 728, 64, 72), Vector2(130, 178), _earring)
	_part(Rect2(640, 512, 274, 210), Vector2(96, 190), _body)
	_part(Rect2(0, 600, 192, 204), Vector2(34, 198), _upper)
	_part(Rect2(192, 600, 128, 120), Vector2(35, 310), _forearm)
	if _hand_in_front:
		_draw_free_hand()
	_part(Rect2(920, 0, 192, 520), Vector2(8, 370), _shield)
	# Пальцы лежат поверх обода, поэтому у кисти и щита одна привязка.
	_part(Rect2(192, 720, 112, 90), Vector2(119, 362), _shield)
