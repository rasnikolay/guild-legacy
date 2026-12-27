extends "res://features/actors/actor.gd"

const CLOAK := preload("res://features/actors/cloak.svg")
const CUIRASS := preload("res://features/actors/cuirass.svg")
const MANTLE := preload("res://features/actors/mantle.svg")
const HELM := preload("res://features/actors/helm.svg")
const INK := Color("#121625")
const HIDE := Color("#683b33")
const GOLD := Color("#dfa65b")
const STEEL := Color("#748c98")
const TIP := 37.0

var _wide := false


func set_blade(wide: bool) -> void:
	if _wide != wide:
		_wide = wide
		queue_redraw()


func _draw() -> void:
	var cycle := TAU * _phase
	var walking := _action == "walk"
	var stride := sin(cycle) if walking else 0.0
	var sway := cos(cycle) if walking else 0.0
	var breath := sin(cycle) if _action == "idle" else 0.0
	var stagger := sin(PI * sqrt(_phase)) if _action == "hit" else 0.0
	var fall := smoothstep(0.0, 0.9, _phase) if _action == "fall" else 0.0

	# The front foot holds from the start of the windup through the cut.
	var attack := 0.0
	var swing := 0.0
	var trail := 0.0
	if _action == "windup":
		attack = smoothstep(0.0, 0.56, _phase)
		swing = 0.98 * pow(clampf((_phase - 0.56) / 0.44, 0.0, 1.0), 2.4)
		trail = smoothstep(0.42, 0.93, swing)
	elif _action == "strike":
		attack = 1.0 - smoothstep(0.25, 1.0, _phase)
		var follow := lerpf(0.28, 0.06, smoothstep(0.0, 0.7, -_forward.y))
		swing = 1.0 + follow * (1.0 - pow(1.0 - minf(_phase / 0.32, 1.0), 2.0))
		trail = 1.0 - smoothstep(0.0, 0.32, _phase)

	var drive := attack * smoothstep(0.0, 1.1, swing)
	var load_back := attack - drive
	var weight := _right * (2.1 * sway + 2.8 * load_back - 2.3 * drive)
	weight += _forward * (5.0 * drive - 3.2 * load_back - 4.0 * stagger - 6.0 * fall)
	var hips := weight + Vector2(0, -23 + 2 * absf(stride) + 4 * attack + 15 * fall)
	var lean := _forward * (3.4 * drive - 4.8 * stagger - 14 * fall + (2 if walking else 0))
	var chest := hips + lean + Vector2(0, -18 - breath + 3 * stagger + 13 * fall)
	var twist := 0.22 * stride + 0.62 * load_back - 0.59 * drive + 0.44 * stagger
	# Open the stance in profile so the pale shoulder peeks out behind the helmet.
	var stance := twist - 0.75 * absf(_forward.x) * (1.0 - attack)
	var span := _right.rotated(stance) * Vector2(13.5, 7.5)
	var head := chest + _forward * (2.0 - 8.0 * fall) + Vector2(0, -13 + 11 * fall)
	var guard := chest - span - _right * 4 + _forward * (10 + stride * 5 + load_back * 6)
	guard.y += 12 - load_back * 6
	var hand := chest + span + _right * 6 + _forward * (12 - stride * 6)
	hand.y += 14 + breath - stagger * 10 - 13 * fall
	var angle := _forward.angle() + 0.12 + 0.66 * absf(_forward.y) - stride * 0.14
	angle += stagger * 0.64 + breath * 0.04
	if attack > 0.0:
		hand = hand.lerp(_cut_hand(chest, swing), attack)
		angle = lerp_angle(angle, _cut_angle(swing), attack)

	_shadow(Vector2(4, 2), 24 + 6 * fall, 10, 0.86)
	_shadow(Vector2.ZERO, 15, 6)
	var near := 1.0 if _right.y >= 0.0 else -1.0
	_leg(hips, -near, stride, sway)
	_leg(hips, near, stride, sway)
	var cape_back := _forward.y > -0.32
	var drift := 4 * sway + 7 * drive - 5 * load_back + 1.5 * breath
	if cape_back:
		_cloak(chest, drift, walking, fall)
	if near > 0:
		_arm(chest - span, guard, -1.0)
	else:
		_arm(chest + span, hand, 1.0)
	_detail(CUIRASS, chest.lerp(hips, 0.44), Vector2(29, 34 - 11 * fall), lean.x * 0.035)
	if not cape_back:
		_cloak(chest, drift, walking, fall)
	if near > 0:
		_arm(chest + span, hand, 1.0)
	else:
		_arm(chest - span, guard, -1.0)
	_collar(chest, span)
	_detail(MANTLE, chest - span, Vector2(19, 18), -0.22 * span.x / 13.5)
	if trail > 0.0:
		_wake(chest, swing, trail)
	_sword(hand, angle, trail)
	_glove(hand, angle)
	_helmet(head, _forward.rotated(twist * 0.26))


func _leg(hips: Vector2, side: float, stride: float, sway: float) -> void:
	var lift := maxf(0.0, side * sway)
	var placement := 9 * stride if _action == "walk" else -4.5
	var sole := side * (_right * 7.5 + _forward * placement)
	var ankle := sole + Vector2.UP * (4 + 5 * lift)
	var joint := hips + _right * side * 5
	var knee := joint.lerp(ankle, 0.53) + _forward * (3 + 4 * lift)
	_shadow(sole + Vector2(2, 1), 8, 4, 1.0 - 0.74 * lift)
	_stroke(joint, knee, 12, 9, INK)
	_stroke(joint, knee, 8, 6, Color("#393744"))
	draw_circle(knee, 4.6, INK, true, -1, true)
	_stroke(knee, ankle, 10, 7, INK)
	_stroke(knee, ankle, 7.5, 5, HIDE)
	_stroke(knee + Vector2.UP, knee.lerp(ankle, 0.4), 8, 7, STEEL)
	var toe := ankle + _forward.rotated(side * 0.12) * 5 + Vector2.DOWN
	draw_line(ankle, toe, INK, 9, true)
	draw_circle(ankle, 4.3, INK)
	draw_circle(toe, 3.8, INK)
	draw_line(ankle + Vector2.UP, toe + Vector2.UP, Color("#523631"), 6, true)
	draw_line(toe + Vector2(-2, -2), toe + Vector2(1, -2.5), Color("#bf8a60"), 1.4, true)


func _cloak(chest: Vector2, drift: float, walking: bool, fall: float) -> void:
	var drag := 23.0 if walking else 15.0
	var hem := Vector2(-_forward.x * drag + drift, 32 - _forward.y * 10 - 19 * fall)
	# Shear from the collar so the two weighted tails lag behind the torso.
	var warp := Transform2D(Vector2(0.94, 0.05 * _forward.x), hem / 40, chest + Vector2.UP * 5)
	draw_set_transform_matrix(warp)
	draw_texture_rect(CLOAK, Rect2(-20, 0, 40, 40), false)
	draw_set_transform(Vector2.ZERO)


func _arm(shoulder: Vector2, hand: Vector2, side: float) -> void:
	# Two projected links. The elbow opens as the reach approaches two arm lengths.
	var reach := hand - shoulder
	var bend := sqrt(maxf(0.0, 15.5 * 15.5 - reach.length_squared() * 0.25))
	var outside := _right * side + Vector2.DOWN * 0.8 - _forward * 0.35
	var normal := reach.orthogonal().normalized()
	var elbow := shoulder.lerp(hand, 0.5) + normal * bend * clampf(normal.dot(outside), -1, 1)
	draw_circle(shoulder, 7.2, INK, true, -1, true)
	_stroke(shoulder, elbow, 14, 9, INK)
	_stroke(shoulder, elbow, 11, 6, Color("#483740"))
	draw_circle(elbow, 5.3, INK)
	_stroke(elbow, hand, 11, 7, INK)
	_stroke(elbow, hand, 8.5, 5, HIDE)
	var cuff := elbow.lerp(hand, 0.72)
	_stroke(elbow, cuff, 9, 6.5, Color("#495e71"))
	_stroke(elbow - Vector2.ONE * 1.6, cuff - Vector2.ONE, 4.1, 1.5, STEEL)
	_stroke(cuff, cuff.lerp(hand, 0.38), 8, 7.5, GOLD)
	if side < 0:
		_glove(hand, _forward.angle())
	else:
		draw_circle(shoulder - Vector2.ONE, 6, Color("#455969"), true, -1, true)
		draw_arc(shoulder, 6, 3.3, 5.1, 9, Color("#b3c5c6"), 2, true)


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
	var contact := 0.44 * _forward.x - 0.38 * absf(_forward.y)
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
	draw_set_transform(Vector2.ZERO)


func _glove(at: Vector2, angle: float) -> void:
	draw_set_transform(at, angle)
	draw_circle(Vector2.ZERO, 5.5, INK, true, -1, true)
	draw_circle(Vector2(-0.5, -0.5), 4.3, HIDE, true, -1, true)
	_stroke(Vector2(-3, -2), Vector2(2, -3), 3, 1.6, Color("#cb8961"))
	draw_line(Vector2(0, -1), Vector2(-0.5, 3), INK, 1, true)
	draw_line(Vector2(3, -1), Vector2(1, 1), Color("#cc8757"), 2.5, true)
	draw_set_transform(Vector2.ZERO)
