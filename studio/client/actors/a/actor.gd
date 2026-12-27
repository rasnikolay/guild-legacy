extends "res://features/actors/actor.gd"

const LEFT_FOLD := preload("res://actors/a/fold_l.svg")
const RIGHT_FOLD := preload("res://actors/a/fold_r.svg")
const CUIRASS := preload("res://actors/a/cuirass.svg")
const PLATE := preload("res://actors/a/plate.svg")
const MANTLE := preload("res://actors/a/mantle.svg")
const HELM := preload("res://actors/a/helm.svg")
const TRIM := preload("res://actors/a/trim.svg")
# Anchor positions in the SVG viewBox. Zero selects the original drawing.
const BLADE_TRIM := {
	"a": Vector2(16, 16), "b": Vector2(80, 16),
	"c": Vector2(16, 48), "d": Vector2(80, 48),
	"e": Vector2(16, 80), "f": Vector2(80, 80),
	"g": Vector2(16, 112),
}
const CHEST_TRIM := {"h": Vector2(80, 112), "i": Vector2(112, 112)}
const GLOVES_TRIM := {"j": Vector2(16, 144), "k": Vector2(48, 144)}
const BOOTS_TRIM := {"l": Vector2(80, 144), "m": Vector2(112, 144)}
const INK := Color("#121625")
const HIDE := Color("#683b33")
const GOLD := Color("#dfa65b")
const STEEL := Color("#748c98")
const RIM := Color("#c4d6d3")
const BLUE := Color("#33495c")
const RUST := Color("#a35436")
const GLINT := Color("#e1f3fc")
const LINING := Color("#fff0cf")
const BRASS := Color("#aa6937")
const TIP := 37.0

var _wide := false
var _chest := false
var _gloves := false
var _boots := false
var _blade_trim := Vector2.ZERO
var _chest_trim := Vector2.ZERO
var _gloves_trim := Vector2.ZERO
var _boots_trim := Vector2.ZERO
var contact_adjustment := 0.0
var brace := 0.0


func set_blade(wide: bool) -> void:
	if _wide != wide:
		_wide = wide
		_blade_trim = Vector2.ZERO
		queue_redraw()


func set_gear(chest: bool, gloves: bool, boots: bool) -> void:
	if _chest == chest and _gloves == gloves and _boots == boots:
		return
	_chest = chest
	_gloves = gloves
	_boots = boots
	if not chest:
		_chest_trim = Vector2.ZERO
	if not gloves:
		_gloves_trim = Vector2.ZERO
	if not boots:
		_boots_trim = Vector2.ZERO
	queue_redraw()


func set_shapes(shapes: Dictionary) -> void:
	# Each call replaces the whole snapshot, including absent slots.
	var blade: Vector2 = BLADE_TRIM.get(shapes.get("blade", ""), Vector2.ZERO)
	var chest: Vector2 = CHEST_TRIM.get(shapes.get("chest", ""), Vector2.ZERO) if _chest else Vector2.ZERO
	var gloves: Vector2 = GLOVES_TRIM.get(shapes.get("gloves", ""), Vector2.ZERO) if _gloves else Vector2.ZERO
	var boots: Vector2 = BOOTS_TRIM.get(shapes.get("boots", ""), Vector2.ZERO) if _boots else Vector2.ZERO
	if blade == _blade_trim and chest == _chest_trim and gloves == _gloves_trim and boots == _boots_trim:
		return
	_blade_trim = blade
	_chest_trim = chest
	_gloves_trim = gloves
	_boots_trim = boots
	queue_redraw()


func _trim(anchor: Vector2, rect: Rect2 = Rect2(-14, -14, 28, 28)) -> void:
	var source := Rect2((anchor + rect.position) * 4, rect.size * 4)
	draw_texture_rect_region(TRIM, rect, source)


func _draw() -> void:
	var cycle := TAU * _phase
	var walking := _action == "walk"
	var stride := sin(cycle) if walking else 0.0
	var sway := cos(cycle) if walking else 0.0
	var breath := sin(cycle) * (1.0 - brace) if _action == "idle" else 0.0
	var recoil := 0.0
	var stagger := 0.0
	if _action == "hit":
		recoil = smoothstep(0.0, 0.16, _phase) * (1.0 - smoothstep(0.22, 0.86, _phase))
		stagger = smoothstep(0.03, 0.33, _phase) * (1.0 - smoothstep(0.33, 1.0, _phase))
	var collapse := smoothstep(0.0, 0.66, _phase) if _action == "fall" else 0.0
	var fall := smoothstep(0.13, 0.86, _phase) if _action == "fall" else 0.0
	var settle := smoothstep(0.65, 1.0, _phase) if _action == "fall" else 0.0

	# Feet stay planted. Hips start the cut, the edge catches up last.
	var attack := 0.0
	var swing := 0.0
	var drive := 0.0
	var trail := 0.0
	var drag := 0.0
	if _action == "windup":
		attack = smoothstep(0.0, 0.53, _phase)
		drive = smoothstep(0.48, 0.98, _phase)
		swing = 0.98 * pow(clampf((_phase - 0.52) / 0.48, 0.0, 1.0), 2.4)
		trail = smoothstep(0.4, 0.95, swing)
		drag = smoothstep(0.19, 0.75, _phase) - 1.6 * smoothstep(0.76, 1.0, _phase)
	elif _action == "strike":
		attack = 1.0 - smoothstep(0.25, 1.0, _phase)
		drive = attack
		var follow := lerpf(0.28, 0.06, smoothstep(0.0, 0.7, -_forward.y))
		swing = 1.0 + follow * (1.0 - pow(1.0 - minf(_phase / 0.32, 1.0), 2.0))
		trail = 1.0 - smoothstep(0.08, 0.43, _phase)
		drag = (-0.6 - 0.4 * smoothstep(0.0, 0.24, _phase)) * (1.0 - smoothstep(0.3, 1.0, _phase))

	var load_back := attack - drive
	var weight := _right * (1.9 * sway + 2.8 * load_back - 2.3 * drive)
	weight += _forward * (5.0 * drive - 3.2 * load_back - 4.0 * stagger - 7.0 * collapse)
	var hips := weight + Vector2(0, -23 + 2 * stride * stride + 4 * attack + 3 * stagger + 16 * collapse)
	var lean := _forward * (3.4 * drive - 4.8 * recoil - 16 * fall + (2 if walking else 0))
	var chest := hips + lean + Vector2(0, -18 - breath + 3 * stagger + 15 * fall + 2 * settle)
	var twist := 0.22 * stride + 0.62 * load_back - 0.59 * drive + 0.44 * recoil - 0.25 * fall
	var stance := twist - 0.75 * absf(_forward.x) * (1.0 - attack) * smoothstep(-0.9, 0.0, _forward.y)
	var span := _right.rotated(stance) * Vector2(13.5, 7.5)
	var head := chest + _forward * (2.0 - 13 * fall - 1.7 * stagger) + Vector2(0, -13 + 11 * fall + 2 * settle)
	var guard := chest - span - _right * 4 + _forward * (10 + stride * 5 + load_back * 6)
	guard.y += 12 - load_back * 6 - 5 * recoil
	guard = guard.lerp(chest - _right * 26 + _forward * 9, fall)
	var hand := chest + span + _right * 6 + _forward * (12 - stride * (6 - 3 * maxf(_forward.y, 0.0)))
	# Leave room for the hilt on the far diagonal when the arm swings forward.
	var far_side := smoothstep(0.0, 0.4, -_forward.x) * smoothstep(0.05, 0.55, -_forward.y)
	hand.y += 14 + breath - stagger * 10 + far_side * (8 - stride * 4 + stagger * 8)
	hand = hand.lerp(chest + _right * 30 + _forward * 13 + Vector2.UP * (5 - 5 * settle), fall)
	var angle := _forward.angle() + 0.12 + 0.66 * absf(_forward.y) - stride * 0.14
	angle += stagger * 0.64 + breath * 0.04 + 0.78 * fall + 0.22 * settle
	hand += Vector2(-13, 6) * brace
	angle += 0.45 * brace
	if attack > 0.0:
		hand = hand.lerp(_cut_hand(chest, swing), attack)
		angle = lerpf(angle, _cut_angle(swing), attack)

	_shadow(Vector2(4, 2) - _forward * 14 * fall, 24 + 9 * fall, 10 + 10 * fall, 0.86)
	_shadow(Vector2.ZERO, 15, 6)
	var near := 1.0 if _right.y >= 0.0 else -1.0
	_leg(hips, -near, stride, sway, fall)
	_leg(hips, near, stride, sway, fall)
	var cape_back := _forward.y > -0.32
	var drift := 3 * sway + 2 * stride - 7 * drag + 1.5 * breath + 5 * (stagger - recoil)
	if cape_back:
		_cloak(chest, drift, walking, fall)
	if near > 0:
		_arm(chest - span, guard, -1.0)
	else:
		_arm(chest + span, hand, 1.0)
	var center := chest.lerp(hips, 0.44)
	var size := Vector2(29, 34 - 11 * fall)
	var tilt := lean.x * 0.035 + twist * 0.09
	_detail(CUIRASS, center, size, tilt)
	if _chest:
		_detail(PLATE, center, size, tilt)
	if not cape_back:
		_cloak(chest, drift, walking, fall)
	if near > 0:
		_arm(chest + span, hand, 1.0)
	else:
		_arm(chest - span, guard, -1.0)
	_collar(chest, span)
	_shoulder(chest - span, -0.22 * span.x / 13.5)
	if trail > 0.0:
		_wake(chest, swing, trail)
	_sword(hand, angle, trail)
	_glove(hand, angle)
	_helmet(head, _forward.rotated(twist * 0.26))


func _cloak(chest: Vector2, drift: float, walking: bool, fall: float) -> void:
	var spread := 23.0 if walking else 15.0
	var origin := chest + Vector2.UP * 5
	var hem := Vector2(-_forward.x * spread + drift, 32 - _forward.y * 10)
	hem = hem.lerp(Vector2(8 * _forward.x, 15), fall)
	# Opposite tension at the two seams, shared pin at the collar.
	for side: float in [1.0, -1.0]:
		var pull := Vector2(drift * 0.21, 0.25 * drift + 1.6 * _forward.x) * side
		var warp := Transform2D(Vector2(0.94, 0.05 * _forward.x), (hem + pull) / 40, origin)
		draw_set_transform_matrix(warp)
		if side > 0:
			draw_texture_rect(RIGHT_FOLD, Rect2(-4, 0, 26, 40), false)
		else:
			draw_texture_rect(LEFT_FOLD, Rect2(-22, 0, 26, 40), false)
	draw_set_transform(Vector2.ZERO)


func _shoulder(at: Vector2, angle: float) -> void:
	_stroke(at + Vector2(-6, 6), at + Vector2(6, 9), 5, 2, Color("#0c1327ae"))
	_detail(MANTLE, at, Vector2(19, 18), angle)
	if _chest:
		draw_set_transform(at, angle)
		if _chest_trim != Vector2.ZERO:
			_trim(_chest_trim)
			if _chest_trim == CHEST_TRIM["h"]:
				var roll := PackedVector2Array([
					Vector2(-10, -2), Vector2(-8, -7), Vector2(-3, -4), Vector2(4, -4),
					Vector2(8, -7), Vector2(10, -2), Vector2(6, 1), Vector2(3, 0),
					Vector2(0, 4), Vector2(-5, 0), Vector2(-7, 1)
				])
				draw_polyline(roll, INK, 2.8, true)
				draw_colored_polygon(roll, LINING)
				_stroke(Vector2(-6, -4), Vector2(0, -2), 1.5, 2.5, HIDE)
				_stroke(Vector2(0, -2), Vector2(7, -4), 2.5, 1, HIDE)
			else:
				_stroke(Vector2(-10, -1), Vector2(9, -1), 7, 6, HIDE)
				draw_line(Vector2(-10, -4), Vector2(9, -4), Color("#e39859"), 2, true)
				draw_line(Vector2(-8, 2), Vector2(7, 2), GOLD, 1.5, true)
			draw_set_transform(Vector2.ZERO)
			return
		draw_colored_polygon(PackedVector2Array([
			Vector2(-6, 1), Vector2(0, 3), Vector2(7, -1), Vector2(5, 6),
			Vector2(0, 11), Vector2(-5, 7)
		]), INK)
		_stroke(Vector2(-4, 4), Vector2(0, 8), 3, 4, RUST)
		_stroke(Vector2(0, 8), Vector2(5, 2), 4, 2, GOLD)
		_stroke(Vector2(-4, 2), Vector2(0, 5), 1.5, 1, Color("#f8dda0"))
		draw_circle(Vector2(0, 5), 1.6, BLUE)
		draw_set_transform(Vector2.ZERO)


# Fade the width of edge-on trim instead of flipping it at a foreshortened joint.
func _trim_axis(segment: Vector2) -> Vector2:
	return segment / sqrt(segment.length_squared() + 6.25)


func _cuff_trim(anchor: Vector2, at: Vector2, across: Vector2, axis: Vector2) -> void:
	if axis.is_zero_approx():
		return
	draw_set_transform_matrix(Transform2D(across, axis, at))
	_trim(anchor)
	# Keep the contrasting rim on the elbow / knee side, away from the fingers and toe.
	if anchor == GLOVES_TRIM["j"]:
		var crest := PackedVector2Array([
			Vector2(-7, 0), Vector2(-3, -1), Vector2(-2, -6),
			Vector2(2, -6), Vector2(3, -1), Vector2(7, 0)
		])
		draw_polyline(crest, INK, 4, true)
		draw_colored_polygon(crest, BLUE)
		draw_polyline(crest, GLINT, 1.9, true)
		draw_line(Vector2(-5, 2), Vector2(5, 2), STEEL, 1.8, true)
	elif anchor == GLOVES_TRIM["k"]:
		var crest := PackedVector2Array([
			Vector2(-9, -1), Vector2(-6, -5), Vector2(6, -5), Vector2(9, -1)
		])
		draw_polyline(crest, INK, 4, true)
		draw_colored_polygon(crest, BRASS)
		draw_polyline(crest, LINING, 1.8, true)
		draw_line(Vector2(-7, 1), Vector2(7, 1), Color("#42544e"), 2.5, true)
	elif anchor == BOOTS_TRIM["l"]:
		_stroke(Vector2(-5, 0), Vector2(6, -3), 5, 7, RUST)
		draw_line(Vector2(-6, -2), Vector2(7, -7), GOLD, 1.7, true)
		draw_line(Vector2(-4, 1), Vector2(6, -2), HIDE, 2.3, true)
	else:
		var fold := PackedVector2Array([
			Vector2(-8, 0), Vector2(-7, -3), Vector2(-4, -4), Vector2(0, -2),
			Vector2(5, -6), Vector2(8, -4), Vector2(8, -1), Vector2(5, 1),
			Vector2(2, 0), Vector2(-2, 3), Vector2(-6, 3)
		])
		draw_polyline(fold, INK, 2.6, true)
		draw_colored_polygon(fold, LINING)
		_stroke(Vector2(-6, -2), Vector2(0, 0), 1, 2.5, HIDE)
		_stroke(Vector2(0, 0), Vector2(6, -4), 2.5, 1, HIDE)
	draw_set_transform(Vector2.ZERO)


func _leg(hips: Vector2, side: float, stride: float, sway: float, fall: float) -> void:
	var lift := maxf(0.0, side * sway)
	var placement := 9 * stride if _action == "walk" else -4.5
	var sole := side * (_right * (7.5 + 3 * fall) + _forward * placement) + _forward * 10 * fall
	var ankle := sole + Vector2.UP * (4 + 5 * lift)
	var joint := hips + _right * side * 5
	var knee := joint.lerp(ankle, 0.53) + _forward * (3 + 4 * lift - 3 * fall)
	knee += _right * side * (1.3 + 2.5 * fall)
	_shadow(sole + Vector2(2, 1), 8, 4, 1.0 - 0.74 * lift)
	_stroke(joint, knee, 12, 9, INK)
	_stroke(joint, knee, 8, 6, Color("#393744"))
	_stroke(joint + Vector2.LEFT * 3, knee - Vector2.ONE * 2, 2.4, 1, Color("#63515a"))
	draw_circle(knee, 4.6, INK, true, -1, true)
	_stroke(knee, ankle, 10, 7, INK)
	_stroke(knee, ankle, 7.5, 5, HIDE)
	_stroke(knee + Vector2.UP, knee.lerp(ankle, 0.4), 8, 7, STEEL)
	var toe := ankle + _forward.rotated(side * (0.12 + 0.18 * fall)) * 5 + Vector2.DOWN
	draw_line(ankle, toe, INK, 9, true)
	draw_circle(ankle, 4.3, INK)
	draw_circle(toe, 3.8, INK)
	draw_line(ankle + Vector2.UP, toe + Vector2.UP, Color("#523631"), 6, true)
	if _boots:
		# A flared, notched rim above the shin, a matching cap over the toe.
		var shin := ankle - knee
		var axis := _trim_axis(shin)
		var across := axis.orthogonal() * side
		var cuff := knee + shin * 0.2
		_stroke(knee, ankle, 11, 8, INK)
		_stroke(knee, ankle, 8.5, 6, BLUE)
		_stroke(cuff - Vector2.ONE * 1.5, ankle - Vector2.ONE, 3.7, 1.2, STEEL)
		if _boots_trim != Vector2.ZERO:
			_cuff_trim(_boots_trim, cuff, across, axis)
		else:
			_stroke(cuff - across * 5, cuff + across * 6 - axis * 2, 6, 8, INK)
			_stroke(cuff - across * 5, cuff + across * 5 - axis * 2, 3, 5, RUST)
			_stroke(cuff - across * 4 - axis, cuff + across * 5 - axis * 4, 1, 2, GOLD)
		draw_line(ankle, toe, BLUE, 6.5, true)
		draw_circle(toe, 3.2, STEEL, true, -1, true)
		draw_arc(toe, 2.6, 3.3, 5.2, 7, RIM, 1.5, true)
	else:
		draw_line(toe + Vector2(-2, -2), toe + Vector2(1, -2.5), Color("#bf8a60"), 1.4, true)


func _arm(shoulder: Vector2, hand: Vector2, side: float) -> void:
	var reach := hand - shoulder
	var bend := sqrt(maxf(0.0, 15.5 * 15.5 - reach.length_squared() * 0.25))
	var outside := _right * side + Vector2.DOWN * 0.8 - _forward * 0.35
	# Dampen the projection as the wrist passes over the shoulder in screen space.
	var bend_axis := outside - reach * (outside.dot(reach) / (reach.length_squared() + 25.0))
	var elbow := shoulder.lerp(hand, 0.5) + bend_axis.limit_length(1.0) * bend
	draw_circle(shoulder, 7.2, INK, true, -1, true)
	_stroke(shoulder, elbow, 14, 9, INK)
	_stroke(shoulder, elbow, 11, 6, Color("#483740"))
	_stroke(shoulder - Vector2.ONE, elbow - Vector2.ONE, 6, 2.5, HIDE)
	draw_circle(elbow, 5.3, INK)
	_stroke(elbow, hand, 11, 7, INK)
	_stroke(elbow, hand, 8.5, 5, HIDE)
	var cuff := elbow.lerp(hand, 0.72)
	_stroke(elbow, cuff, 9, 6.5, Color("#495e71"))
	_stroke(elbow - Vector2.ONE * 1.6, cuff - Vector2.ONE, 4.1, 1.5, STEEL)
	if _gloves:
		var flare := elbow.lerp(hand, 0.26)
		var axis := _trim_axis(hand - elbow)
		var lip := axis.orthogonal() * side
		_stroke(flare, hand, 15, 8, INK)
		_stroke(flare, hand, 12, 6, RUST)
		_stroke(flare - Vector2.ONE, cuff - Vector2.ONE, 8, 4, Color("#cb7740"))
		if _gloves_trim != Vector2.ZERO:
			_cuff_trim(_gloves_trim, flare, lip, axis)
		else:
			_stroke(flare - lip * 6, flare + lip * 6, 4.5, 6.0, INK)
			_stroke(flare - lip * 5, flare + lip * 6, 2.4, 3.6, GOLD)
			_stroke(flare + lip * 4, cuff + lip * 2, 2.5, 1, HIDE)
	else:
		_stroke(cuff, cuff.lerp(hand, 0.38), 8, 7.5, GOLD)
	if side < 0:
		_glove(hand, _forward.angle())
	else:
		draw_circle(shoulder - Vector2.ONE, 6, Color("#455969"), true, -1, true)
		draw_arc(shoulder, 6, 3.3, 5.1, 9, RIM, 2, true)
		_stroke(shoulder + Vector2(-5, 1), shoulder + Vector2(4, 3), 1.8, 2.5, BLUE)
		_stroke(shoulder + Vector2(-5, 0), shoulder + Vector2(2, 2), 1.4, 0.8, STEEL)


func _collar(chest: Vector2, span: Vector2) -> void:
	var knot := chest - span * 0.58 + Vector2.DOWN * 4
	draw_line(chest - span * 0.85, chest + span * 0.75, Color("#4c2430"), 13, true)
	_stroke(knot, chest + span * 0.8, 8, 5, Color("#ae4431"))
	_stroke(knot, chest + span * 0.45 + Vector2.DOWN * 3, 4, 1, Color("#e78143"))
	draw_circle(knot, 3.4, INK)
	draw_circle(knot - Vector2.ONE * 0.5, 2.4, GOLD)


func _helmet(at: Vector2, forward: Vector2) -> void:
	_detail(HELM, at, Vector2(23, 23))
	# Rotate the visor and crest around a fixed pool of cool light.
	draw_set_transform(at, forward.angle() - PI * 0.5)
	var depth := 6.8 + 1.6 * forward.y
	_stroke(Vector2(0, -10), Vector2(0, depth), 1.6, 4, Color("#373340"))
	_stroke(Vector2(-0.3, -10), Vector2(-0.3, depth), 1, 2.4, GOLD)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-10, 1), Vector2(0, depth - 3), Vector2(10, 1),
		Vector2(7, depth + 2), Vector2(0, depth + 5), Vector2(-7, depth + 2)
	]), INK)
	for side: float in [-1.0, 1.0]:
		var brow := Vector2(side * 10, 1)
		_stroke(brow, Vector2(0, depth - 2), 1.5, 3.2, Color("#bac7c3"))
		_stroke(brow, Vector2(side * 6, depth + 3), 2, 3.5, Color("#627682"))
		_stroke(Vector2(side * 5, depth), Vector2(side * 1, depth + 1), 1, 1.4, GOLD)
	_stroke(Vector2(0, depth - 3), Vector2(0, depth + 5), 3.6, 1.5, Color("#eac987"))
	draw_set_transform(Vector2.ZERO)


# A single path for the hilt and the dry outer edge of the brush stroke.
# At t = 1 the edge meets the target. Both blade profiles have the same tip.
func _cut_hand(chest: Vector2, t: float) -> Vector2:
	var pulled := _right * 29 - _forward * 5
	var extended := _right * 17 + _forward * 21
	var control := _right * 30 + _forward * 19
	var offset := pulled.lerp(control, t).lerp(control.lerp(extended, t), t)
	# On the far side the hand clears the crown instead of cutting through the visor.
	var low := offset.y * 0.64 + lerpf(-2, 10 - _right.y * 7, t)
	offset.y = lerpf(low, offset.y * 1.13, smoothstep(10.0, 24.0, -offset.y))
	return chest + offset


func _cut_angle(t: float) -> float:
	var contact := 0.44 * _forward.x - 0.38 * absf(_forward.y) + contact_adjustment
	return _forward.angle() + lerpf(1.68, contact, t)


func _wake(chest: Vector2, swing: float, strength: float) -> void:
	var previous := Vector2.ZERO
	for index: int in range(13):
		var fraction := index / 12.0
		var t := swing - 0.44 * (1.0 - fraction)
		var point := _cut_hand(chest, t) + Vector2.from_angle(_cut_angle(t)) * (TIP - 2.5)
		if index > 0:
			var width := fraction * 5.0
			_stroke(previous, point, width - 0.35, width, Color(0.66, 0.89, 1, 0.48 * strength * fraction))
			draw_line(previous, point, Color(1, 0.97, 0.83, fraction * strength), 1.2, true)
		previous = point


func _sword(hand: Vector2, angle: float, shine: float) -> void:
	draw_set_transform(hand, angle)
	if _blade_trim != Vector2.ZERO:
		_shaped_blade(shine)
		_shaped_hilt()
	else:
		_original_sword(shine)
	draw_set_transform(Vector2.ZERO)


# The local x axis joins the fist to the contact point even on a curved edge.
# Follow the lit face with the flash so it never bridges an open bend.
func _shaped_blade(shine: float) -> void:
	var tip := Vector2(TIP, 0)
	var outline: PackedVector2Array
	var face: PackedVector2Array
	var glint: PackedVector2Array
	if _blade_trim == BLADE_TRIM["d"]:
		outline = PackedVector2Array([
			Vector2(5, -3), Vector2(13, 0.5), Vector2(20, 2.8), Vector2(26, 3.5),
			Vector2(32, 2.5), tip, Vector2(33, 5.3), Vector2(27, 8.4),
			Vector2(20, 9), Vector2(13, 7.4), Vector2(5, 3)
		])
		glint = outline.slice(5)
		face = glint + PackedVector2Array([
			Vector2(6, 0), Vector2(14, 4), Vector2(21, 5.6), Vector2(28, 5)
		])
	elif _blade_trim == BLADE_TRIM["e"]:
		outline = PackedVector2Array([
			Vector2(5, -2), Vector2(14, -4), tip, Vector2(30, 10),
			Vector2(19, 8), Vector2(19, 4), Vector2(5, 2)
		])
		glint = outline.slice(0, 3)
		face = glint + PackedVector2Array([Vector2(29, 3), Vector2(6, 0)])
	elif _blade_trim == BLADE_TRIM["f"] or _blade_trim == BLADE_TRIM["g"]:
		outline = PackedVector2Array([
			Vector2(5, -4.4), Vector2(TIP - 2, -4.4), Vector2(TIP, -2.6),
			Vector2(TIP, 2.6), Vector2(TIP - 2, 4.4), Vector2(5, 4.4)
		])
		glint = outline.slice(0, 4)
		face = outline.slice(0, 3) + PackedVector2Array([Vector2(TIP, 1), Vector2(5, 1)])
	else:
		var fork := _blade_trim == BLADE_TRIM["a"]
		var width := 3.4 if fork else (4.5 if _wide else 2.65)
		var heel := 29.0 if fork else (32.0 if _blade_trim == BLADE_TRIM["c"] else 23.0)
		var bevel := 29.0 if fork else 23.0
		outline = PackedVector2Array([
			Vector2(5, -width), Vector2(heel, -width), tip,
			Vector2(bevel, width), Vector2(5, width)
		])
		glint = outline.slice(0, 3)
		face = glint + PackedVector2Array([Vector2(5, 0)])
	draw_polyline(outline, INK, 2.8, true)
	draw_colored_polygon(outline, BLUE)
	draw_colored_polygon(face, Color("#89a5b6"))
	if _blade_trim == BLADE_TRIM["e"]:
		draw_polyline(outline.slice(2, 6), STEEL, 1.4, true)
	draw_polyline(glint, GLINT, 1.5, true)
	if shine > 0.0:
		draw_polyline(glint, Color(1, 1, 0.88, 0.72 * shine), 3.2, true)


func _shaped_hilt() -> void:
	var spine := Vector2(6, 0)
	var end := Vector2(-9, 0)
	draw_line(end, spine, INK, 5, true)
	draw_line(end, spine, HIDE, 3, true)
	if _blade_trim == BLADE_TRIM["a"]:
		var fork := PackedVector2Array([
			Vector2(16, -10), Vector2(9, -10), spine, Vector2(9, 10), Vector2(16, 10)
		])
		draw_polyline(fork, INK, 5.5, true)
		draw_polyline(fork, STEEL, 3.4, true)
		draw_polyline(fork, GLINT, 1.2, true)
		_stroke(end - Vector2.RIGHT * 3, end + Vector2.RIGHT * 3, 1, 6, BRASS)
		draw_line(Vector2(-8, -2.5), Vector2(-8, 2.5), GOLD, 1.6, true)
	elif _blade_trim == BLADE_TRIM["d"]:
		var hook := PackedVector2Array([
			Vector2(6, -6), Vector2(6, 4), Vector2(4, 9), Vector2(0, 12),
			Vector2(-5, 11), Vector2(-8, 6)
		])
		draw_polyline(hook, INK, 5.2, true)
		draw_polyline(hook, BRASS, 3.4, true)
		draw_polyline(hook, LINING, 1.3, true)
		_stroke(Vector2(-11, 0), Vector2(-6, 0), 2, 5, RUST)
		draw_line(Vector2(-9, -2), Vector2(-9, 2), LINING, 1.3, true)
	else:
		var short_bar := _blade_trim == BLADE_TRIM["e"]
		var square := _blade_trim == BLADE_TRIM["f"] or _blade_trim == BLADE_TRIM["g"]
		var span := 6.0 if short_bar else (11.5 if square else 9.5)
		var top := spine + Vector2.UP * span
		var bottom := spine + Vector2.DOWN * span
		draw_line(top, bottom, INK, 5.3, true)
		draw_line(top, bottom, BRASS, 3.4, true)
		draw_line(top + Vector2.RIGHT, bottom + Vector2.RIGHT, LINING, 1.4, true)
		if short_bar:
			draw_rect(Rect2(-11, -3, 4, 6), BRASS)
			draw_line(Vector2(-8, -3), Vector2(-8, 3), GOLD, 1.4, true)
		else:
			# Keep the atlas anchored to the fist. Only these profiles are straight here.
			_trim(_blade_trim, Rect2(-14, -14, 48, 28))
			if _blade_trim == BLADE_TRIM["g"]:
				draw_rect(Rect2(-13, -7, 4, 14), HIDE)
				draw_line(Vector2(-13, -7), Vector2(-13, 7), GOLD, 1.4, true)
	draw_circle(spine, 2.6, INK)
	draw_circle(spine, 1.8, GOLD if _blade_trim == BLADE_TRIM["a"] else LINING)


func _original_sword(shine: float) -> void:
	var width := 4.5 if _wide else 2.65
	var bevel := 23.0 if _wide else 29.0
	var heel := 32.0 if _wide else bevel
	var tip := Vector2(TIP, 0)
	var spine := Vector2(6, 0)
	var edge := PackedVector2Array([
		Vector2(5, -width), Vector2(heel, -width), tip,
		Vector2(bevel, width), Vector2(5, width), Vector2(5, -width)
	])
	draw_polyline(edge, INK, 2.8, true)
	draw_colored_polygon(PackedVector2Array([
		spine, edge[0], edge[1], tip
	]), Color("#e3f4f4"))
	draw_colored_polygon(PackedVector2Array([
		spine, tip, edge[3], edge[4]
	]), Color("#7d9bac"))
	_stroke(spine, Vector2(bevel, 0), 2, 0.2, Color("#304252"))
	_stroke(Vector2(9, -1), Vector2(15, -1), 1.6, 0.2, Color("#889daa"))
	_stroke(Vector2(18, 1), Vector2(22, 1), 1.2, 0.3, Color("#c4d6d3"))
	draw_line(edge[0], edge[1], Color("#fffbda"), 1.2, true)
	draw_line(edge[1], tip, Color.WHITE, 1.3, true)
	if shine > 0:
		_stroke(Vector2(8, 0), tip, 2, 4, Color(1, 1, 0.88, 0.72 * shine))
	draw_line(Vector2(-9, 0), spine, INK, 5, true)
	draw_line(Vector2(-9, 0), spine, HIDE, 3, true)
	draw_circle(Vector2(-9, 0), 3.1, INK)
	draw_circle(Vector2(-9, -0.5), 2.2, GOLD)
	var quillons := PackedVector2Array([Vector2(9, -8), spine, Vector2(4, 8)])
	draw_polyline(quillons, INK, 5, true)
	draw_polyline(quillons, GOLD, 2.9, true)
	draw_circle(spine, 2.6, Color("#fff1b1"))


func _glove(at: Vector2, angle: float) -> void:
	draw_set_transform(at, angle)
	draw_circle(Vector2.ZERO, 5.5, INK, true, -1, true)
	if _gloves:
		draw_circle(Vector2.ZERO, 4.5, RUST, true, -1, true)
		_stroke(Vector2(-3, -1), Vector2(2, -2), 4, 3, GOLD)
		_stroke(Vector2(-3, -2), Vector2(1, -3), 1.5, 1, Color("#ffe4aa"))
		for digit: float in [-2.0, 0.0, 2.0]:
			_stroke(Vector2(digit, 0), Vector2(digit - 1, 3), 1.0, 1.3, HIDE)
		_stroke(Vector2(3, -1), Vector2(2, 2), 2.5, 1.5, Color("#f1ae69"))
		draw_set_transform(Vector2.ZERO)
		return
	draw_circle(Vector2(-0.5, -0.5), 4.3, HIDE, true, -1, true)
	_stroke(Vector2(-3, -2), Vector2(2, -3), 3, 1.6, Color("#cb8961"))
	draw_line(Vector2(0, -1), Vector2(-0.5, 3), INK, 1, true)
	draw_line(Vector2(3, -1), Vector2(1, 1), Color("#cc8757"), 2.5, true)
	draw_set_transform(Vector2.ZERO)
