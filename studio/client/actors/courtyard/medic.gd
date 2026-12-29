extends Node2D

## Марта. Положение задаёт двор, суставы работают в координатах рисунка.
const ART := preload("medic.svg")
const UNIT := 0.096
const SOLES := Vector2(814, 866)
const MODEL := Transform2D(Vector2.RIGHT * UNIT, Vector2.DOWN * UNIT, -SOLES * UNIT)
const CYCLE := 32.0
const WAIST := Vector2(834, 451)
const NECK := Vector2(814, 308)
const STRAP := Vector2(815, 482)
const POCKET := Vector2(747, 551)
const SHOULDER := Vector2(768, 352)
const ELBOW := Vector2(758, 436)
const FOREARM := 100.0
const HOLD := Vector2(32, -23)
const FAR_SHOULDER := Vector2(880, 348)
const FAR_ELBOW := Vector2(944, 420)
const RIM := Vector2(857, 251)
const PALM_EDGE := Vector2(-25, -35)

var _body := Transform2D.IDENTITY
var _head := Transform2D.IDENTITY
var _specs := Transform2D.IDENTITY
var _scarf := Transform2D.IDENTITY
var _skirt := Transform2D.IDENTITY
var _bag := Transform2D.IDENTITY
var _roll := Transform2D.IDENTITY
var _upper := Transform2D.IDENTITY
var _forearm := Transform2D.IDENTITY
var _hand := Transform2D.IDENTITY
var _sleeve := Transform2D.IDENTITY
var _far_arm := Transform2D.IDENTITY
var _palm := Transform2D.IDENTITY
var _eyes := 1.0
var _light := Color.WHITE
var _last_time := -1.0
var _last_sky := Vector3.INF


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sample(0, Vector3(1, 0, 0), true)


func sample(seconds: float, sky: Vector3, reduced: bool) -> void:
	var time := 0.0 if reduced else seconds
	if reduced:
		sky.z = 0.0
	if _last_time == time and _last_sky == sky:
		return
	_last_time = time
	_last_sky = sky
	var day := sky.x * (1.0 - 0.54 * sky.y)
	_light = Color("99a4c0").lerp(Color.WHITE, day)
	_pose(fposmod(time, CYCLE), sky.z)
	queue_redraw()


static func _hold(t: float, start: float, rise: float, fall: float, end: float) -> float:
	return smoothstep(start, rise, t) * (1.0 - smoothstep(fall, end, t))


static func _at(pin: Vector2, target: Vector2, angle: float) -> Transform2D:
	return Transform2D(angle, target - pin.rotated(angle))


func _pose(t: float, wind: float) -> void:
	var phase := TAU * t / CYCLE
	var breath := sin(7.0 * phase) + 0.16 * sin(14.0 * phase)
	var breeze := wind * (0.68 * sin(11.0 * phase) + 0.32 * sin(18.0 * phase))
	# Три перевязочных свёртка за цикл. Очки поправляет лишь в первой
	# паузе, когда обе руки закончили работу с бинтом.
	var beat := t
	if t >= 21.3:
		beat -= 21.3
	elif t >= 11.2:
		beat -= 11.2
	var check := _hold(beat, 1.18, 2.0, 2.65, 3.75)
	var stow := _hold(beat, 3.0, 4.65, 7.4, 8.95)
	var touch := _hold(t, 5.05, 5.94, 6.56, 7.32)
	var adjust := _hold(t, 5.94, 6.19, 6.57, 6.99)
	var bend := 4.0 * stow * (1.0 - stow)
	var weight := Vector2(-7.0 * stow + 3.0 * touch, -3.4 * breath + 5.0 * bend)
	_body = _at(WAIST, WAIST + weight, 0.05 * check - 0.048 * stow + 0.009 * breath)
	_skirt = _at(WAIST, WAIST + weight * 0.4, -0.014 * breeze + 0.01 * stow)
	_bag = _at(STRAP, _body * STRAP, 0.045 * stow - 0.025 * bend)
	_look(t, check, bend, stow, adjust, breeze)
	_linen(check, stow, bend)
	_free_hand(stow, touch)


func _look(t: float, check: float, bend: float, stow: float, adjust: float, breeze: float) -> void:
	var nod := 0.32 * check + 0.27 * bend + 0.085 * stow - 0.075 * adjust
	_head = _at(NECK, _body * NECK + Vector2(0, 3.0 * bend), nod)
	_specs = _head * Transform2D(0.0, Vector2(-1, -4) * adjust)
	var knot := Vector2(774, 289)
	_scarf = _at(knot, _head * knot, 0.2 * breeze + 0.41 * nod)
	_eyes = 1.0
	for blink in [1.32, 4.56, 6.12, 10.1, 12.64, 15.9, 20.25, 22.65, 26.0, 30.65]:
		_eyes -= _hold(t - blink, 0.0, 0.055, 0.09, 0.17)


func _linen(check: float, stow: float, bend: float) -> void:
	# Пока пальцы поворачивают свёрток к свету, ребро ладони поддерживает
	# его снизу. Для укладки кисть заходит сверху, локоть уходит в сторону.
	var table := _body * (Vector2(881, 370) + Vector2(-13, -27) * check)
	var center := table.lerp(_bag * POCKET, stow) + Vector2(-15, -20) * bend
	var angle := lerpf(-0.15 + 0.34 * check, _bag.get_rotation(), stow)
	_roll = Transform2D(angle, center)
	var turn := angle + 1.46 * stow
	var wrist := center - HOLD.rotated(turn)
	_hand = Transform2D(turn, wrist)
	# Постоянные длины плеча и предплечья задают сгиб локтя.
	var shoulder := _body * SHOULDER
	var arm := ELBOW - SHOULDER
	var span := wrist - shoulder
	var along := (arm.length_squared() - FOREARM * FOREARM + span.length_squared()) / (2.0 * span.length())
	var high := sqrt(maxf(0.0, arm.length_squared() - along * along))
	var joint := shoulder + span.normalized() * along + Vector2(-span.y, span.x).normalized() * high
	_upper = _at(SHOULDER, shoulder, arm.angle_to(joint - shoulder))
	_forearm = Transform2D(joint.angle_to_point(wrist), joint)


func _free_hand(stow: float, touch: float) -> void:
	# Отпустив второй конец бинта, Марта кладёт руку на пояс. Ребро
	# ладони приподнимает правую дужку вместе с оправой.
	var release := smoothstep(0.0, 0.34, stow)
	var angle := lerpf(lerpf(0.71, -1.09, release), -0.05, touch)
	var rest := _body * Vector2(872, 435)
	var support := _roll * Vector2(13, 26)
	var rim := _specs * RIM - PALM_EDGE.rotated(angle)
	var wrist := support.lerp(rest, release).lerp(rim, touch)
	_palm = Transform2D(angle, wrist)
	var swing := -0.18 * release - 0.57 * touch
	_sleeve = _at(FAR_SHOULDER, _body * FAR_SHOULDER, swing)
	# При движении к лицу предплечье выходит из глубины кадра.
	var elbow := _sleeve * FAR_ELBOW
	var projected := Vector2(wrist.distance_to(elbow) / FOREARM, 1.0)
	_far_arm = Transform2D(wrist.angle_to_point(elbow), projected, 0.0, wrist)


func _part(region: Rect2, corner: Vector2, pose: Transform2D, tint := Color.WHITE) -> void:
	draw_set_transform_matrix(MODEL * pose)
	draw_texture_rect_region(ART, Rect2(corner, region.size), region, _light * tint)


func _shadow(center: Vector2, radius: Vector2, strength: float) -> void:
	draw_set_transform_matrix(MODEL)
	draw_texture_rect_region(ART, Rect2(center - radius, 2.0 * radius),
			Rect2(460, 646, 432, 120), Color(Color.WHITE, strength))


func _draw() -> void:
	_shadow(Vector2(813, 855), Vector2(205, 34), 0.68)
	_shadow(Vector2(735, 864), Vector2(65, 13), 0.93)
	_shadow(Vector2(892, 853), Vector2(83, 13), 0.84)
	_part(Rect2(780, 140, 146, 130), Vector2(809, 754), Transform2D.IDENTITY)
	_part(Rect2(650, 140, 130, 130), Vector2(680, 754), Transform2D.IDENTITY)
	_part(Rect2(0, 0, 350, 380), Vector2(640, 430), _skirt)
	_part(Rect2(596, 390, 156, 202), Vector2(836, 290), _sleeve)
	_part(Rect2(1070, 0, 150, 178), Vector2(673, 260), _scarf)
	_part(Rect2(350, 0, 300, 390), Vector2(675, 280), _body)
	_part(Rect2(650, 0, 180, 132), Vector2(700, 185), _head)
	_part(Rect2(830, 0, 120, 110), Vector2(765, 215), _head, Color(Color.WHITE, _eyes))
	_part(Rect2(950, 0, 120, 108), Vector2(765, 215), _specs)
	_part(Rect2(0, 380, 212, 214), Vector2(650, 425), _bag)
	_part(Rect2(440, 390, 150, 204), Vector2(695, 285), _upper)
	_part(Rect2(944, 390, 185, 122), Vector2(-34, -60), _far_arm)
	_part(Rect2(1030, 180, 100, 110), Vector2(-50, -70), _palm)
	_part(Rect2(0, 640, 140, 122), Vector2(-70, -61), _roll)
	_part(Rect2(760, 390, 174, 122), Vector2(-36, -60), _forearm)
	_part(Rect2(930, 160, 100, 100), Vector2(-35, -57), _hand)
	# Горловина закрывает свёрток и пальцы на глубине сумки. На обратном
	# пути видна та же кромка ткани, без переключения спрайтов.
	_part(Rect2(212, 390, 220, 260), Vector2(650, 424), _bag)
