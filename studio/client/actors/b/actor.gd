extends "res://features/actors/actor.gd"

const HOOD := preload("res://actors/b/layer_01.svg")
const FACE := preload("res://actors/b/layer_02.svg")
const WRAP := preload("res://actors/b/layer_03.svg")
const COAT := preload("res://actors/b/layer_04.svg")
const FINIAL := preload("res://actors/b/layer_05.svg")
const VEIL := preload("res://actors/b/layer_06.svg")
const INK := Color("#121624")
const BRASS := Color("#da8b47")
const RIM := Color("#fff1b7")
const LEATHER := Color("#744036")
const STAFF_LENGTH := 64.0
const KIT := preload("res://actors/b/kit.svg")
# Anchors in the SVG viewBox. Zero means the slot is empty.
const WIDE := Vector2(16, 16)
const BLADES := {
	"a": Vector2(96, 16), "b": Vector2(16, 48), "c": Vector2(96, 48),
	"d": Vector2(16, 80), "e": Vector2(96, 80),
	"f": Vector2(16, 112), "g": Vector2(96, 112),
}
const CHESTS := {"": Vector2(26, 144), "h": Vector2(78, 144), "i": Vector2(130, 144)}
const GLOVES := {"": Vector2(12, 172), "j": Vector2(36, 172), "k": Vector2(60, 172)}
const BOOTS := {"": Vector2(84, 172), "l": Vector2(108, 172), "m": Vector2(132, 172)}

var _wide := false
var _blade := Vector2.ZERO
var _chest := Vector2.ZERO
var _gloves := Vector2.ZERO
var _boots := Vector2.ZERO


class Motion:
	var step := 0.0
	var lift := 0.0
	var air := 0.0
	var brace := 0.0
	var drive := 0.0
	var follow := 0.0
	var light := 0.0
	var recoil := 0.0
	var drop := 0.0
	var roll := 0.0
	var settle := 0.0


func set_blade(wide: bool) -> void:
	if _wide != wide:
		_wide = wide
		_blade = WIDE if wide else Vector2.ZERO
		queue_redraw()


func set_gear(chest: bool, gloves: bool, boots: bool) -> void:
	var worn_chest := _chest != Vector2.ZERO
	var worn_gloves := _gloves != Vector2.ZERO
	var worn_boots := _boots != Vector2.ZERO
	if chest == worn_chest and gloves == worn_gloves and boots == worn_boots:
		return
	if chest != worn_chest:
		_chest = CHESTS[""] if chest else Vector2.ZERO
	if gloves != worn_gloves:
		_gloves = GLOVES[""] if gloves else Vector2.ZERO
	if boots != worn_boots:
		_boots = BOOTS[""] if boots else Vector2.ZERO
	queue_redraw()


func _armor_form(current: Vector2, options: Dictionary, key: Variant) -> Vector2:
	if current == Vector2.ZERO:
		return Vector2.ZERO
	return options.get(key, options[""])


func set_shapes(shapes: Dictionary) -> void:
	var blade: Vector2 = BLADES.get(shapes.get("blade"), WIDE if _wide else Vector2.ZERO)
	var chest := _armor_form(_chest, CHESTS, shapes.get("chest"))
	var gloves := _armor_form(_gloves, GLOVES, shapes.get("gloves"))
	var boots := _armor_form(_boots, BOOTS, shapes.get("boots"))
	if blade == _blade and chest == _chest and gloves == _gloves and boots == _boots:
		return
	_blade = blade
	_chest = chest
	_gloves = gloves
	_boots = boots
	queue_redraw()


func _part(anchor: Vector2, rect: Rect2) -> void:
	draw_texture_rect_region(KIT, rect, Rect2((anchor + rect.position) * 4, rect.size * 4))


# Shorten a foreshortened cuff smoothly as its joints coincide.
func _cuff(anchor: Vector2, at: Vector2, segment: Vector2, limb: float) -> void:
	if anchor == Vector2.ZERO or segment.is_zero_approx():
		return
	var axis := segment / sqrt(segment.length_squared() + 6.25)
	draw_set_transform_matrix(Transform2D(axis.orthogonal() * limb, axis, at))
	_part(anchor, Rect2(-11, -11, 22, 22))
	draw_set_transform(Vector2.ZERO)


func _motion() -> Motion:
	var m := Motion.new()
	match _action:
		"idle":
			m.air = sin(TAU * _phase)
		"walk":
			m.step = -cos(TAU * _phase)
			m.lift = sin(TAU * _phase)
		"windup":
			m.brace = smoothstep(0.0, 0.52, _phase)
			m.drive = pow(clampf((_phase - 0.49) / 0.51, 0.0, 1.0), 2.2)
			m.light = smoothstep(0.13, 1.0, m.drive)
		"strike":
			m.brace = 1.0 - smoothstep(0.22, 1.0, _phase)
			m.drive = 1.0 - smoothstep(0.12, 0.92, _phase)
			m.follow = sin(PI * _phase / 0.48) if _phase < 0.48 else 0.0
			m.light = 1.0 - smoothstep(0.0, 0.39, _phase)
		"hit":
			m.recoil = sin(PI * sqrt(_phase)) if _phase < 1.0 else 0.0
		"fall":
			m.drop = smoothstep(0.0, 0.54, _phase)
			m.roll = smoothstep(0.18, 0.8, _phase)
			m.settle = sin(PI * smoothstep(0.8, 1.0, _phase))
	return m


func _draw() -> void:
	var m := _motion()
	var side := 1.0 if _forward.x >= 0.0 else -1.0
	var load_back := m.brace - m.drive
	var bend := -side * (1.42 * m.roll - 0.12 * m.settle)
	bend += _forward.x * (0.23 * m.drive - 0.25 * m.recoil + 0.05 * m.follow)
	var hips := Vector2(0, -25 - 1.5 * m.lift * m.lift + 4 * m.brace + 19 * m.drop)
	hips += _right * (-1.9 * m.lift - 1.8 * m.drive)
	hips += _forward * (4 * m.drive - 3 * load_back - 5 * m.recoil)
	hips.x -= side * 6 * m.roll
	var chest := hips + Vector2.UP.rotated(bend) * (18 + 0.85 * m.air - 3 * m.recoil)
	chest += _forward * (2 * m.drive + m.follow - 3 * m.recoil)
	var twist := -0.5 * _forward.x + 0.21 * m.step + 0.57 * load_back - 0.32 * m.drive
	var span := _right.rotated(twist) * Vector2(11, 5)
	span = span.lerp(Vector2(0, side * 9), m.roll)
	var head := chest + Vector2.UP.rotated(bend) * (16 - 2 * m.recoil)
	head += _forward * (0.9 + m.drive - 3 * m.recoil)
	var aim := _forward.rotated(0.16 * load_back - 0.13 * m.recoil)
	var guard := chest - span - _right * 4 + _forward * (10 + 5 * m.step + 7 * load_back)
	guard.y += 12 - 9 * m.brace - 6 * m.recoil - 0.6 * m.air
	guard = guard.lerp(chest - Vector2(side * 8, side * 16), m.roll)
	var hand := _grip(chest, m, side)
	var angle := _tilt(m, side)
	var drift := 3 * m.step - 3 * m.lift + 2 * m.air - 6 * load_back + 7 * m.drive
	var back := _forward.y < -0.36 and m.roll < 0.5
	var far_arm := side < 0.0
	_shadow(Vector2(3, 2), 22 + 17 * m.roll, 9 + 3 * m.roll, 0.82)
	_shadow(hips * Vector2(1, 0), 13 + 13 * m.roll, 5)
	_leg(hips, -side, m, side)
	_leg(hips, side, m, side)
	if not back:
		_veil(head, drift, m)
	var far_palm := hand if far_arm else guard
	var near_palm := guard if far_arm else hand
	var far_elbow := _arm(chest - span * side, far_palm, -side)
	_bracer(far_elbow, far_palm, -side)
	if not far_arm:
		_palm(guard, aim.angle(), true)
	var behind := back and m.brace < 0.2
	if behind:
		_weapon(hand, angle, m)
	_dress(hips, chest, drift, bend, m)
	var near_elbow := _arm(chest + span * side, near_palm, side)
	if far_arm and _gloves == Vector2.ZERO:
		_palm(guard, aim.angle(), true)
	_stroke(chest, head, 12, 9, INK)
	_stroke(chest, head, 9, 6, Color("#71303a"))
	var torso := chest.lerp(hips, 0.43)
	var turn := bend + twist * 0.11
	_detail(WRAP, torso, Vector2(33, 26), turn)
	if _chest != Vector2.ZERO:
		draw_set_transform(torso, turn)
		_part(_chest, Rect2(-25, -15, 50, 30))
		draw_set_transform(Vector2.ZERO)
	# Keep the near gauntlet in front of the wrap, even in the resting pose.
	_bracer(near_elbow, near_palm, side)
	if far_arm and _gloves != Vector2.ZERO:
		_palm(guard, aim.angle(), true)
	if back:
		_veil(head, drift, m)
	if not behind:
		_weapon(hand, angle, m)
	_head(head, aim, bend)


func _leg(hips: Vector2, limb: float, m: Motion, side: float) -> void:
	var lift := maxf(0.0, limb * m.lift)
	var stride := 10 * m.step if _action == "walk" else -4.5 - m.brace * 4
	var foot := (_right * 6.5 + _forward * stride) * limb
	foot = foot.lerp(Vector2(16 * side, 5 * limb * side), m.roll)
	var ankle := foot + Vector2.UP * (4 + 6 * lift)
	var joint := hips + _right * limb * 4
	var knee := joint.lerp(ankle, 0.5) + _forward * (3 + 5 * lift + 4 * m.brace)
	knee += Vector2.UP * 8 * m.drop * (1.0 - m.roll)
	var toe := ankle + _forward.rotated(limb * 0.2) * 5 + Vector2.DOWN
	_shadow(foot + Vector2(2, 1), 7, 3, 1.0 - lift * 0.8)
	_stroke(joint, knee, 10, 8, INK)
	_stroke(joint, knee, 7, 6, Color("#374051"))
	draw_circle(knee, 4.5, INK, true, -1, true)
	if _boots != Vector2.ZERO:
		_boot(knee, ankle, toe, limb)
		return
	_stroke(knee, ankle, 10, 6, INK)
	_stroke(knee, ankle, 7, 4, LEATHER)
	_stroke(knee, knee.lerp(ankle, 0.33), 8, 7, Color("#946049"))
	_stroke(knee - Vector2.ONE * 2, ankle - Vector2.ONE, 2.4, 1, Color("#bd845e"))
	draw_line(ankle, toe, INK, 8, true)
	draw_circle(ankle, 4.2, INK, true, -1, true)
	draw_circle(toe, 3.8, INK, true, -1, true)
	draw_line(ankle + Vector2.UP, toe + Vector2.UP, Color("#593536"), 5.6, true)
	draw_line(toe + Vector2(-2, -2), toe + Vector2(1, -2.6), BRASS, 1.25, true)


func _boot(knee: Vector2, ankle: Vector2, toe: Vector2, limb: float) -> void:
	var axis := (toe - ankle).normalized()
	var tip := toe + axis * (3.5 if _boots == BOOTS["l"] else 1.5)
	var width := 5.2 if _boots == BOOTS["m"] else 4.0
	_stroke(knee, ankle, 11, 9, INK)
	_stroke(knee, ankle, 8, 6, Color("#834432"))
	draw_circle(ankle, 4.5, INK, true, -1, true)
	draw_line(ankle, tip, INK, 9, true)
	draw_circle(tip, width, INK, true, -1, true)
	_stroke(ankle, tip, 6.8, width * 1.4, Color("#42576b"))
	draw_circle(tip, width - 1.35, Color("#859eaa"), true, -1, true)
	_stroke(ankle, tip - Vector2.ONE, 2.4, 1.5, RIM)
	_cuff(_boots, knee.lerp(ankle, 0.65), ankle - knee, limb)


func _veil(head: Vector2, drift: float, m: Motion) -> void:
	var origin := head - _forward * 6 + Vector2.DOWN * 2
	var fall_side := 1.0 if _forward.x >= 0.0 else -1.0
	for edge: float in [-1.0, 1.0]:
		var pull := 14.0 + 5 * m.drive + absf(m.lift) * 5
		var hem := Vector2(edge * 8 + drift, 32 + edge * 4) - _forward * pull
		hem = hem.lerp(Vector2(fall_side * 22, edge * 12), m.roll)
		var pin := origin + Vector2(edge * 5, 0)
		var cross_axis := hem.orthogonal().normalized() * (1.1 + 0.12 * edge)
		draw_set_transform_matrix(Transform2D(cross_axis, hem / 34, pin))
		draw_texture_rect(VEIL, Rect2(-6.5, 0, 13, 34), false)
	draw_set_transform(Vector2.ZERO)


func _dress(hips: Vector2, chest: Vector2, drift: float, bend: float, m: Motion) -> void:
	var waist := hips.lerp(chest, 0.28)
	var sweep := Vector2.DOWN.rotated(bend * 0.87) * (25 - 4 * m.brace - 6 * m.drop)
	if _boots != Vector2.ZERO:
		sweep *= 0.78
	sweep.x += 0.59 * drift - 3 * _forward.x
	var cross_axis := Vector2.RIGHT.rotated(bend * 0.8) * (1.0 + 0.08 * absf(m.step))
	draw_set_transform_matrix(Transform2D(cross_axis, sweep / 26, waist))
	draw_texture_rect(COAT, Rect2(-19, 0, 38, 26), false)
	draw_set_transform(Vector2.ZERO)


func _head(head: Vector2, aim: Vector2, bend: float) -> void:
	_detail(HOOD, head, Vector2(26, 26), bend)
	var amount := smoothstep(-0.74, -0.14, aim.y)
	if amount <= 0.0:
		return
	var face := Vector2(aim.x * 4.7, 3.2 + 1.5 * aim.y).rotated(bend)
	var mirror := 1.0 if aim.x >= 0.0 else -1.0
	var width := mirror * (1.0 - absf(aim.x) * 0.17) * amount
	draw_set_transform(head + face, bend - 0.09 * aim.x, Vector2(width, 1))
	draw_texture_rect(FACE, Rect2(-9, -9.5, 18, 19), false)
	draw_set_transform(Vector2.ZERO)


func _arm(shoulder: Vector2, palm: Vector2, limb: float) -> Vector2:
	var line := palm - shoulder
	var normal := line.orthogonal().normalized()
	var bend := sqrt(maxf(0.0, 17 * 17 - line.length_squared() * 0.25))
	var outside := _right * limb + Vector2.DOWN * 0.83 - _forward * 0.5
	var elbow := shoulder.lerp(palm, 0.5) + normal * bend * clampf(normal.dot(outside), -1, 1)
	draw_circle(shoulder, 6, INK, true, -1, true)
	_stroke(shoulder, elbow, 12, 9.5, INK)
	_stroke(shoulder, elbow, 9.8, 7, Color("#295361"))
	_stroke(shoulder - Vector2.ONE * 2, elbow - Vector2.ONE, 4, 1, Color("#749595"))
	draw_circle(elbow, 5, INK, true, -1, true)
	var cuff := elbow.lerp(palm, 0.72)
	_stroke(elbow, palm, 11, 6, INK)
	_stroke(elbow, palm, 8, 4, LEATHER)
	_stroke(elbow, cuff, 9, 7.5, Color("#444859"))
	_stroke(elbow - Vector2.ONE, cuff - Vector2.ONE, 6, 3, Color("#929e9f"))
	_stroke(elbow - Vector2.ONE * 2, cuff - Vector2.ONE, 2, 0.5, Color("#efe3b8"))
	_stroke(cuff, cuff.lerp(palm, 0.52), 9, 7, BRASS)
	draw_circle(cuff - Vector2.ONE * 2, 1.15, RIM, true, -1, true)
	return elbow


func _bracer(elbow: Vector2, palm: Vector2, limb: float) -> void:
	if _gloves == Vector2.ZERO:
		return
	var edge := elbow.lerp(palm, 0.42)
	_stroke(edge, palm, 13, 8, INK)
	_stroke(edge, palm, 10, 6, LEATHER)
	_stroke(edge - Vector2.ONE, palm - Vector2.ONE, 6, 3, BRASS)
	_cuff(_gloves, edge, palm - elbow, limb)


func _palm(at: Vector2, angle: float, opened: bool) -> void:
	draw_set_transform(at, angle)
	if _gloves != Vector2.ZERO:
		draw_circle(Vector2.ZERO, 5.4, INK, true, -1, true)
		draw_circle(Vector2.ZERO, 4.1, Color("#974432"), true, -1, true)
		_stroke(Vector2(-3, -1), Vector2(2, -2), 3.8, 3, BRASS)
		_stroke(Vector2(-3, -2), Vector2(2, -3), 1.6, 1, RIM)
		for x: float in [-2.0, 0.0, 2.0]:
			_stroke(Vector2(x, 0), Vector2(x - 0.5, 3), 1.2, 1, LEATHER)
	else:
		draw_circle(Vector2.ZERO, 4.7, INK, true, -1, true)
		draw_circle(Vector2(-0.2, -0.5), 3.6, LEATHER, true, -1, true)
		_stroke(Vector2(-3, -2), Vector2(2, -3), 2.8, 1.3, Color("#ea9b68"))
		_stroke(Vector2(0, -0.8), Vector2(2, 2), 1.3, 0.8, INK)
	if opened:
		for i: int in range(3):
			var base := Vector2(2, i * 2 - 2)
			var finger := Vector2(7 - i, i * 3 - 3)
			_stroke(base, finger, 3, 2, INK)
			_stroke(base, finger, 1.8, 1, BRASS if _gloves != Vector2.ZERO else Color("#e8a375"))
	else:
		_stroke(Vector2(3, -1), Vector2(1, 2), 2.2, 1, RIM if _gloves != Vector2.ZERO else Color("#ffa972"))
	draw_set_transform(Vector2.ZERO)


func _axis() -> Vector2:
	var lateral := 10 + 4 * maxf(-_forward.y, 0.0)
	return (_forward * 40 + Vector2.DOWN * 14 - _right * lateral).normalized()


func _reach(m: Motion) -> float:
	return 39.0 + m.drive * (2.0 + 5.0 * maxf(_forward.y, 0.0))


func _grip(chest: Vector2, m: Motion, side: float) -> Vector2:
	var offset := _forward * (14 - 5 * m.step) + _right * 17
	offset.y = offset.y * 0.31 + 12 - m.lift - 0.5 * m.air
	offset += (_right * 3 + _forward * 4 + Vector2.UP * 8) * m.recoil
	var raised := _forward * 7 + _right * 23
	raised.y = raised.y * 0.38 + 6
	var hand := chest + offset.lerp(raised, m.brace)
	var contact := _forward * Vector2(66, 60) + Vector2.UP * 13
	contact += (Vector2.UP * 14 + _right * 4) * maxf(-_forward.y, 0.0)
	hand = hand.lerp(contact - _axis() * _reach(m), m.drive)
	hand += Vector2.DOWN * 3 * m.follow
	return hand.lerp(Vector2(5 * side, 6 * side), m.roll)


func _loaded_angle() -> float:
	var flank := 7 * _forward.x + 23 * _right.x
	return -PI * 0.5 + lerpf(-0.83, 0.83, smoothstep(-7.0, 7.0, flank))


func _tilt(m: Motion, side: float) -> float:
	var flank := 14 * _forward.x + 17 * _right.x
	var carry := -PI * 0.5 + lerpf(-0.8, 0.8, smoothstep(-7.0, 7.0, flank)) - 0.012 * flank
	carry += 0.045 * m.air - 0.12 * m.step + 0.24 * m.recoil
	var load_angle := _loaded_angle()
	var angle := lerp_angle(carry, load_angle, m.brace)
	angle = lerp_angle(angle, _axis().angle(), m.drive) + 0.16 * side * m.follow
	return lerp_angle(angle, 0.05 if side > 0 else PI - 0.05, m.roll)


func _weapon(hand: Vector2, angle: float, m: Motion) -> void:
	var reach := _reach(m)
	if m.light > 0.0:
		_wake(hand, angle, reach, m.light)
	draw_set_transform(hand, angle)
	if _blade == Vector2.ZERO:
		_staff(hand, angle, reach, m.light)
	else:
		_sword(reach, m.light)
		draw_set_transform(Vector2.ZERO)
	_palm(hand, angle, false)


func _sword(reach: float, light: float) -> void:
	# Map just the cutting edge to the original contact, keeping the hilt rigid.
	var half_height := 12.0
	if _blade == BLADES["b"] or _blade == BLADES["c"]:
		half_height *= 1.2 if _wide else 0.85
	var source := Rect2((_blade + Vector2(20, -12)) * 4, Vector2(34, 24) * 4)
	draw_texture_rect_region(KIT, Rect2(5, -half_height, reach - 5, half_height * 2), source)
	_part(_blade, Rect2(-16, -15, 34, 30))
	if light > 0:
		draw_circle(Vector2(reach - 2, 0), 5, Color(0.55, 1, 1, 0.32 * light), true, -1, true)
		draw_circle(Vector2(reach, 0), 1.8, Color(1, 1, 0.9, light), true, -1, true)


func _staff(hand: Vector2, angle: float, reach: float, light: float) -> void:
	var end := reach - STAFF_LENGTH
	var foot := Vector2(end, 0)
	var joint := Vector2(reach - 18, 0)
	draw_line(foot, joint, INK, 5, true)
	draw_line(foot, joint, Color("#81402c"), 3, true)
	_stroke(foot + Vector2.UP, joint + Vector2.UP, 0.9, 1.3, Color("#e79d52"))
	for x: float in [end, end + 4, end + 15, end + 33, end + 39]:
		_stroke(Vector2(x, 0), Vector2(x + 2, 0), 4, 4, BRASS)
		_stroke(Vector2(x, -1), Vector2(x + 1, -1), 1.5, 1, RIM)
	draw_circle(foot, 2.65, INK, true, -1, true)
	draw_circle(foot, 1.7, BRASS, true, -1, true)
	var axis := Vector2.from_angle(angle)
	_detail(FINIAL, hand + axis * (reach - 12), Vector2(18, 24), angle + PI * 0.5)
	var focus := hand + axis * (reach - 7)
	draw_circle(focus, 9, Color(0.48, 0.94, 1, 0.08 + 0.17 * light), true, -1, true)
	if light > 0.0:
		_stroke(focus - axis * 5, focus + axis * 7, 4, 0.6, Color(1, 1, 0.9, light))


func _wake(hand: Vector2, angle: float, reach: float, light: float) -> void:
	var loaded := _loaded_angle()
	var previous := Vector2.ZERO
	for i: int in range(11):
		var t := i * 0.1
		var point := hand + Vector2.from_angle(lerp_angle(angle, loaded, 0.41 * (1.0 - t))) * (reach - 3)
		point -= _forward * (14 * (1.0 - t))
		if i > 0:
			_stroke(previous, point, t * 5, t * 5 + 0.5, Color(0.46, 0.94, 1, 0.48 * t * light))
			draw_line(previous, point, Color(1, 0.99, 0.8, t * light), 1.4, true)
		previous = point
