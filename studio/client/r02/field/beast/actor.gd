extends Node2D

const Mantle := preload("res://r02/field/mantle.gd")
const SAMARA := preload("res://r02/field/beast/samara.svg")
const SLUICE := preload("res://r02/field/beast/sluice.svg")
const BASALT := preload("res://r02/field/beast/basalt.svg")
const COPPER := preload("res://r02/field/beast/copper.svg")
const BACK := preload("res://r02/field/beast/back.svg")
const COLLAR := preload("res://r02/field/beast/collar.svg")
const FACE := preload("res://r02/field/beast/face.svg")
const CLAW := preload("res://r02/field/beast/claw.svg")
const THIGH := preload("res://r02/field/beast/thigh.svg")
const SHIN := preload("res://r02/field/beast/shin.svg")
const CAP := preload("res://r02/field/beast/joint.svg")

const SIZE := 1.82
const BEARING := Vector2(-201, 110)
const CONTACT := Vector2(-14, -18) / SIZE
const COUNTER := Vector2(-51, 4) / SIZE
const STRIDE := 80.0 / SIZE
const STANCE := 0.56
const LIGHT := [Color(1.05, 1.07, 1.03), Color(1.04, 0.96, 0.93), Color(0.73, 0.92, 1.16)]
const FEET := [Vector2(16, 32), Vector2(35, 13), Vector2(37, -11), Vector2(23, -33)]
const KNEES := [Vector2(15, 26), Vector2(28, 10), Vector2(28, -7), Vector2(17, -26)]
const HIPS := [Vector2(7, 8), Vector2(9, 3), Vector2(9, -3), Vector2(7, -9)]
const DELAY := [0.026, 0.009, -0.009, -0.026]
# Clearance for the far shins foreshortened by the camera.
const FAR_RISE := [0.0, 1.2, 4.2, 1.7]
const INK := Color("#090d16")


class Motion:
	var breath := 0.0
	var roll := 0.0
	var gather := 0.0
	var raise := 0.0
	var reach := 0.0
	var recoil := 0.0
	var lag := 0.0
	var settle := 0.0
	var fold := 0.0
	var chip := 0.0
	var ground := Vector2.ZERO
	var chest := Vector2.ZERO
	var turn := 0.0
	var vane_angle: float = 0.0
	var shoulder := 0.0
	var hook: float = 0.0
	var back := Vector2.ZERO
	var tilt := 0.0


# The floor can draw before the actor. Resolve the last submitted pose
# only once, regardless of draw order or how many ticks arrived together.
var _current: Motion
var _action := "idle"
var _phase := 0.0
var _forward := BEARING.normalized()
var _across := Vector2(_forward.y, -_forward.x)
var _light := 1
var habitat := 0
var crested := false
var mineral := false
var pair_side := 0.0
var rank_lift := 0.0
var gait := 1.0
var dash := Vector2.ZERO
var sidestep := 0.0
var impact_weight := 1.0


func _ready() -> void:
	_tint()


func pose(action: String, phase: float, facing: Vector2) -> void:
	_current = null
	_action = action
	_phase = clampf(phase, 0.0, 1.0)
	_forward = BEARING.normalized() if facing.is_zero_approx() else facing.normalized()
	_across = Vector2(_forward.y, -_forward.x)
	_tint()
	queue_redraw()


func set_light(mode: int) -> void:
	_light = clampi(mode, 0, 2)
	_tint()


func _tint() -> void:
	var color: Color = LIGHT[_light]
	if _action == "fall":
		color.a = 1.0 - smoothstep(0.72, 1.0, _phase)
	self_modulate = color


func _motion() -> Motion:
	if _current != null:
		return _current
	var m := Motion.new()
	var t := _phase
	match _action:
		"idle":
			m.breath = sin(t * TAU)
			m.roll = 0.28 * sin(t * TAU * 2.0)
		"walk":
			m.breath = 0.76 * sin(t * TAU * 2.0)
			m.roll = sin(t * TAU)
		"windup":
			m.gather = smoothstep(0.0, 0.57, t) * (1.0 - smoothstep(0.65, 1.0, t))
			m.raise = smoothstep(0.12, 0.61, t) * (1.0 - 0.67 * smoothstep(0.72, 1.0, t))
			m.reach = smoothstep(0.66, 1.0, t)
			m.lag = smoothstep(0.64, 1.0, t)
		"strike":
			m.reach = 1.0 - smoothstep(0.04, 0.84, t)
			m.raise = 0.33 * (1.0 - smoothstep(0.0, 0.22, t))
			m.lag = 1.0 - smoothstep(0.13, 0.91, t)
			m.settle = smoothstep(0.34, 0.75, t) * (1.0 - smoothstep(0.75, 1.0, t))
		"cover":
			m.settle = 1.0 - smoothstep(0.07, 0.71, t)
			m.roll = -0.80 * m.settle
		"hit", "fall":
			m.lag = smoothstep(0.04, 0.24, t) * (1.0 - smoothstep(0.27, 0.84, t))
			m.chip = smoothstep(0.0, 0.047, t) * (1.0 - smoothstep(0.53, 0.96, t))
			if _action == "fall":
				m.recoil = smoothstep(0.0, 0.105, t) * (1.0 - smoothstep(0.17, 0.69, t))
				m.fold = smoothstep(0.11, 0.67, t)
			else:
				# At ×4 the first visible pose is t=0 and the next may be
				# halfway through recovery. Load the joints on contact.
				m.recoil = impact_weight * (0.36 + 0.64 * smoothstep(0.0, 0.14, t))
				m.recoil *= 1.0 - smoothstep(0.24, 0.81, t)
				m.settle = smoothstep(0.39, 0.66, t) * (1.0 - smoothstep(0.66, 1.0, t))

	# Rear limbs coil asymmetrically, then close on the same contact
	# as the front row. No movement anticipates a future event.
	if crested:
		m.roll += 1.45 * m.gather - 0.64 * m.settle
		m.raise += 0.42 * m.gather
		m.turn += 0.23 * m.gather
	if habitat == 9 and pair_side != 0.0:
		# The outside shoulder stays loaded until contact, even as the claws
		# close. Recovery starts at exactly the last windup pose.
		if _action == "windup":
			m.shoulder = pair_side * smoothstep(0.0, 0.40, t)
		elif _action == "strike":
			m.shoulder = pair_side * (1.0 - smoothstep(0.02, 0.58, t))
		m.turn += 0.115 * m.shoulder
		m.vane_angle = 0.31 * m.shoulder
	elif pair_side != 0.0:
		# Only a real windup opens the outer claw. At the contact both
		# gather and lateral bias are zero, including on a resumed stroke.
		m.turn -= pair_side * 0.26 * m.gather
		m.roll += pair_side * 1.32 * m.gather
		if habitat == 2 and _action == "strike":
			# The outer claw trails the returning shoulder, clear of the contact key.
			m.turn += pair_side * 0.18 * m.settle
			m.roll -= pair_side * 0.96 * m.settle
		elif habitat == 8 and _action in ["windup", "strike"]:
			# Counterbalance the open claw with the tail. It trails the snap,
			# then swings back as the legs take the weight.
			m.vane_angle = -pair_side * (0.96 * m.gather + 0.38 * m.lag - 0.18 * m.settle)
			m.hook = m.gather + m.reach + 0.52 * m.settle
	var drive := 4.7 * m.reach - 5.8 * m.gather - 8.3 * m.recoil + 1.25 * m.settle
	var sway := 1.25 * m.roll + 2.3 * m.recoil - 1.1 * m.gather + 3.2 * m.fold
	m.ground = _forward * drive + _across * sway
	var height := 10.0 + 0.87 * m.breath + 4.7 * m.gather - 2.2 * m.reach
	height += 2.4 * m.recoil - 1.45 * m.lag - 0.8 * m.settle
	# Only the raised shell changes level. At contact gather is zero.
	height += 6.0 * rank_lift * m.gather
	m.chest = m.ground + Vector2.UP * lerpf(height, 2.5, m.fold)
	m.turn += 0.049 * m.roll + 0.13 * m.gather + 0.26 * m.recoil - 0.09 * m.lag
	m.turn += 0.46 * m.fold - 0.06 * m.settle
	var axis := _forward.rotated(m.turn)
	m.back = m.chest - axis * (11.4 - 1.8 * m.fold)
	m.back += _forward * (3.4 * m.recoil - 2.8 * m.lag + 1.5 * m.gather)
	m.back += _across * (0.65 * m.breath - 1.8 * m.lag)
	m.back += Vector2.UP * (0.6 * m.breath - 2.3 * m.gather + 1.3 * m.lag)
	m.tilt = 0.065 * m.breath + 0.13 * m.lag - 0.19 * m.recoil
	_current = m
	return m


# Cast only the raised shell. The eight feet already shade their own
# contact points and must not slide when the shoulders turn or recoil.
func cast_on(layer: CanvasItem, at: Vector2, shear: Vector2, ink: Color, wet: float) -> void:
	var m := _motion()
	var height := m.ground.y - m.chest.y
	var ground := at + position + m.ground * scale.x
	var shell := Transform2D(_across.angle() + m.turn + m.tilt, m.back - m.chest)
	var extent := Vector2(40, 45) * (1.0 + 0.024 * m.breath)
	var rect := Rect2(-extent * 0.5, extent)
	var floor_pose := Transform2D(Vector2.RIGHT * scale.x, Vector2.DOWN * scale.x * 0.77,
			ground + shear * height * scale.x)
	# The floor transform starts below the chest. Keep the tip in the
	# same local frame as the shell, fading with the loaded shoulder.
	var load_weight := maxf(absf(m.shoulder), m.hook)
	if habitat in [8, 9] and pair_side != 0.0 and load_weight > 0.0:
		var axis := _forward.rotated(m.turn + m.vane_angle)
		Mantle.blades(layer, m.back - m.chest, axis, m.gather - 0.5 * m.reach, m.fold,
				crested, m.shoulder, floor_pose, Color(ink, ink.a * 0.65 * minf(load_weight, 1.0)))
	layer.draw_set_transform_matrix(floor_pose * shell)
	layer.draw_texture_rect(BACK, rect, false, ink)
	if wet > 0.0:
		var mirror := Transform2D(Vector2.RIGHT * scale.x, Vector2.UP * scale.x * 0.52,
				ground + Vector2.DOWN * height * scale.x * 0.6)
		layer.draw_set_transform_matrix(mirror * shell)
		layer.draw_texture_rect(BACK, rect, false, Color(0.63, 0.75, 0.86, wet))
	layer.draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	var m := _motion()
	# All eight legs fit behind the flared rim. Draw the far fan first.
	for side: float in [-1.0, 1.0]:
		for pair: int in range(3, -1, -1):
			_leg(m, pair, side)

	var angle := _across.angle() + m.turn
	var axis := _forward.rotated(m.turn)
	var back := m.back
	var tilt := m.tilt
	var tail: Vector2 = axis.rotated(m.vane_angle) if m.vane_angle != 0.0 else axis
	Mantle.paint(self, habitat, back, tail, m.gather - 0.5 * m.reach, m.fold, crested, m.shoulder)
	if habitat == 2:
		_wings(back, axis, m)
	_plate(BACK, back, Vector2(40, 45) * (1.0 + 0.024 * m.breath), angle + tilt)
	if habitat == 0:
		# The metal louvres open with the shoulders, never on a timer.
		var gap := 10.0 + 5.0 * m.gather - 4.0 * m.reach
		if mineral:
			_plate(SLUICE, back, Vector2(47, 42 - 12 * m.fold), angle + tilt)
		else:
			for side: float in [-1, 1]:
				_plate(SLUICE, back + _across * side * gap, Vector2(23, 36 - 10 * m.fold),
						angle + tilt + side * (0.32 + m.gather * 0.31))
	elif habitat == 3:
		var breadth := 43.0 if mineral else 32.0
		_plate(Mantle.SPAR, back, Vector2(breadth, 32 + 6 * m.gather), angle + tilt)
	elif habitat == 4 and mineral:
		_plate(Mantle.SPINDLE, back, Vector2(32, 32), angle - 0.6 * m.gather + 0.3 * m.reach)
	elif habitat == 5:
		var brow := Vector2(46, 34) if mineral else Vector2(28, 38)
		_plate(Mantle.FLINT, back, brow * (1.0 - 0.51 * m.fold), angle - 0.26 * m.gather)
	elif habitat == 6:
		# Opposing strips follow the outer shoulder of each announced stroke.
		var edge := pair_side if pair_side != 0.0 else (1.0 if crested else -1.0)
		var pin := back + _across * edge * 13.0
		var hem := pin - axis * (22 + 7 * m.gather - 5 * m.reach)
		var cord := PackedVector2Array([pin, hem + _across * edge * 6.0,
				hem - axis * 8 + _across * edge * (5.0 + 5.0 * m.gather)])
		draw_polyline(cord, INK, 7.0, true)
		draw_polyline(cord, Color("#f0af58") if edge > 0 else Color("#86d5ce"), 3.8, true)
	elif habitat == 7:
		var breadth := 35.0 if mineral else 27.0
		_plate(Mantle.KEEL, back, Vector2(breadth, 32 - 9 * m.fold),
				angle + PI * 0.5 - pair_side * 0.35 * m.gather)
	elif habitat == 1:
		# The broad carapace closes forward. The divided pair opens sideways.
		var size := Vector2(42 + 7 * m.gather, 36) if mineral else Vector2(36, 41 + 4 * m.gather)
		size.y *= 1.0 - 0.6 * m.fold
		_plate(BASALT if mineral else COPPER, back, size, angle + tilt)

	var head := m.chest + axis * (11.2 + 0.55 * m.reach - 1.6 * m.recoil)
	head += Vector2.UP * (1.5 * m.gather - 0.65 * m.lag + 1.15 * m.reach)
	for side: float in [-1.0, 1.0]:
		_claw(m, head, side)
	_plate(FACE, head, Vector2(30, 24), angle + 0.06 * m.roll - 0.08 * m.lag)
	_plate(COLLAR, m.chest, Vector2(40, 26), angle)
	if m.chip > 0.0:
		_fracture(m)


# Broader, paired wings on the rear and upper positions. Fit the wing
# tips inside the span already swept by the legs. Fold with the body.
func _wings(back: Vector2, axis: Vector2, m: Motion) -> void:
	var spread := 0.53 + 0.38 * m.gather - 0.22 * m.reach
	var span := 39.0 if mineral else 32.0
	for side: float in [-1, 1]:
		var root := back + _across * side * (9.0 if mineral else 7.0)
		var angle := (-axis).angle() + side * (spread if mineral else spread * 0.55)
		var size := Vector2(span, 22.0 if mineral else 17.0) * (1.0 - 0.82 * m.fold)
		draw_set_transform(root, angle, Vector2(1, side))
		draw_texture_rect(SAMARA, Rect2(-size.x * 0.05, -size.y * 0.5, size.x, size.y),
				false, Color.WHITE if mineral else Color("#d3aaa3"))
	draw_set_transform(Vector2.ZERO)


func _claw(m: Motion, head: Vector2, side: float) -> void:
	var axis := _forward.rotated(m.turn)
	var lateral := _across.rotated(m.turn) * side
	var palm := head + lateral * 7.6
	var spread := 3.5 + 0.7 * m.breath + 10.5 * m.gather + 4.8 * m.recoil
	var length := 14.0 - 4.5 * m.gather - 2.4 * m.lag + side * m.roll
	if habitat == 9:
		spread += 6.0 * side * m.shoulder * m.gather
	elif pair_side != 0.0:
		var outer := pair_side * side
		spread += outer * 7.0 * m.gather
		length += outer * 3.2 * m.gather
	var tip := head + lateral * spread + axis * length
	tip += Vector2.UP * (4.1 * m.gather + 3.1 * m.recoil)
	var width: float = 0.177
	if habitat != 9 and pair_side == side:
		width += 0.075 * m.hook
		tip.y -= 7.0 * m.gather
		# Open from the wrist before locking the point to the shared contact.
		tip += axis * (6.0 * m.hook) + lateral * (4.0 * m.hook)
	var mark := COUNTER.rotated(BEARING.angle_to(_forward))
	if side > 0.0:
		mark += _across * 8.4 - _forward * 2.0
	tip = tip.lerp(mark, m.reach)
	tip = tip.lerp(head + lateral * 2.6 + axis * 7.2, m.fold)
	var delta := tip - palm
	# The base and point in the SVG are (21,9) and (21,77).
	draw_set_transform(palm, delta.angle() - PI * 0.5, Vector2(side * width, delta.length() / 68.0))
	var tint := Color.WHITE if side < 0.0 else Color(0.77, 0.82, 0.89)
	draw_texture_rect(CLAW, Rect2(-21, -9, 68, 84), false, tint)
	draw_set_transform(Vector2.ZERO)


func _plane(point: Vector2, side: float) -> Vector2:
	return _across * (point.x * side) + _forward * point.y


func _leg(m: Motion, pair: int, side: float) -> void:
	var base := _plane(FEET[pair], side)
	var foot := base
	var lift := 0.0
	if _action == "walk":
		# Opposite feet are half a cycle apart. During stance the derivative
		# exactly cancels the caller's translation. The swing joins at equal speed.
		var offset: float = DELAY[pair] + 0.28 + 0.5 * (pair % 2)
		if side > 0.0:
			offset += 0.5
		var cycle := fposmod(_phase + offset, 1.0)
		var swing := clampf((cycle - STANCE) / (1.0 - STANCE), 0.0, 1.0)
		var travel := STANCE * 0.5 - cycle + smoothstep(0.0, 1.0, swing)
		var arc := sin(PI * swing)
		lift = arc * arc * (5.4 - 0.43 * pair) * gait
		foot += _forward * (travel * STRIDE * gait) + _across * (side * lift * 0.5)
	elif _action == "windup" or _action == "strike":
		var out := _action == "windup"
		var root := smoothstep(0.18,1.0,_phase) if out else smoothstep(0.08,1.0,_phase)
		var early := ((pair % 2 == 0) == (side < 0)) == out
		var offset := 0.0 if early else 0.18
		var s := smoothstep((0.16 if out else 0.06)+offset,0.82+offset,_phase)
		foot += dash * (s - root) * (1.0 if out else -1.0)
		if out and sidestep != 0.0:
			# Cancel the body's lateral drift until this leg actually lifts.
			# The outside pair opens wider, then plants before the claw lands.
			foot.y += sidestep * ((1.0 + 0.24 * side * signf(sidestep)) * sin(PI * s) - sin(PI * _phase))
		lift += 5.9 * sin(PI * s)
	if pair == 0:
		lift += 13.0 * m.raise + 6.0 * m.recoil
		foot += _across * (side * (6.4 * m.raise + 4.0 * m.recoil))
		foot += _forward * (5.2 * m.raise - 10.0 * m.gather - 7.7 * m.recoil)
	elif pair == 1:
		lift += 3.8 * m.recoil
		foot += _forward * (2.1 * m.recoil)
	var delay := 0.063 * pair + (0.09 if side > 0.0 else 0.0)
	var curl := smoothstep(delay, 0.72 + delay, m.fold)
	var hip_base := _plane(HIPS[pair], side)
	var hip := m.chest + hip_base.rotated(m.turn)
	foot = foot.lerp(m.ground + hip_base.rotated(m.turn) * 1.12, curl)
	lift *= 1.0 - curl
	var toe := foot + Vector2.UP * lift
	var knee := _plane(KNEES[pair], side) + m.ground * 0.51 + (foot - base) * 0.43
	var extension := foot.distance_to(m.ground + hip_base) - base.distance_to(hip_base)
	var rise := 17.7 - 1.8 * side + 0.48 * m.breath + 0.58 * lift - 0.46 * extension
	if side < 0.0:
		rise += FAR_RISE[pair]
	knee += Vector2.UP * rise
	# On the lower attacker the far spur nearly grazes the intent dial.
	# Tuck only the joint as the shoulder loads, keeping the planted toe.
	if pair == 3 and side < 0.0 and m.shoulder > 0.0:
		knee.x -= 4.5 * m.shoulder
	knee = knee.lerp(hip + _plane(Vector2(8, 4 - 2 * pair), side).rotated(m.turn), curl)
	var ankle := knee.lerp(toe, 0.69) + _across * (side * 1.55)
	if side > 0.0:
		ankle += Vector2.UP
	_foot_shadow(foot, lift)
	var width := 1.0 - 0.047 * pair
	var shade := Color(0.86, 0.87, 0.93) if side < 0.0 else Color.WHITE
	var mirror := -1.0 if pair >= 2 or (pair == 1 and side < 0.0) else 1.0
	_segment(THIGH, hip, knee, width * mirror * 0.23, shade)
	_spur(ankle, toe, width * 1.44, Color("#6a4c40"))
	_segment(SHIN, knee, ankle, width * 0.21, shade)
	var point := knee + (knee - hip).normalized() * (6.2 - pair * 0.35)
	_spur(knee, point, 2.6 * width, Color("#d0a76e"))
	_plate(CAP, knee, Vector2(7.5, 7.5) * width, 0.0)


func _plate(art: Texture2D, at: Vector2, size: Vector2, angle: float) -> void:
	draw_set_transform(at, angle)
	draw_texture_rect(art, Rect2(-size * 0.5, size), false)
	draw_set_transform(Vector2.ZERO)


func _segment(art: Texture2D, a: Vector2, b: Vector2, width: float, shade: Color) -> void:
	var delta := b - a
	var span := delta.length()
	if span < 0.8:
		return
	var half := art.get_width() * 0.25
	draw_set_transform(a, delta.angle() - PI * 0.5, Vector2(width, span / 68.0))
	draw_texture_rect(art, Rect2(-half, -6.0, half * 2.0, 80.0), false, shade)
	draw_set_transform(Vector2.ZERO)


func _spur(base: Vector2, tip: Vector2, width: float, highlight: Color) -> void:
	var direction := tip - base
	if direction.length_squared() < 0.1:
		return
	var edge := direction.orthogonal().normalized() * width
	if edge.dot(Vector2(-1, -1)) < 0.0:
		edge = -edge
	draw_colored_polygon(PackedVector2Array([base - edge, base + edge, tip]), INK)
	draw_colored_polygon(PackedVector2Array([base, base + edge * 0.81, base + direction * 0.88]), highlight)


func _foot_shadow(at: Vector2, lift: float) -> void:
	var density := 0.32 / (1.0 + lift * lift)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.49))
	draw_circle(Vector2.ZERO, 3.8, Color(0.03, 0.02, 0.06, density * 0.5), true, -1, true)
	draw_circle(Vector2.ZERO, 2.1, Color(0.03, 0.02, 0.06, density), true, -1, true)
	draw_set_transform(Vector2.ZERO)


func _fracture(m: Motion) -> void:
	var local := (CONTACT + Vector2.DOWN * 10.0).rotated(BEARING.angle_to(_forward) + m.turn)
	var rim := m.chest + local
	draw_set_transform(rim, _across.angle() + m.turn)
	var dark := Color(0.06, 0.04, 0.09, m.chip)
	var pale := Color(1.0, 0.96, 0.77, m.chip)
	draw_colored_polygon(PackedVector2Array([Vector2(-2.2, -0.6), Vector2(-0.2, -2.6),
		Vector2(2.2, 0.7), Vector2(0.2, 1.1)]), dark)
	draw_polyline(PackedVector2Array([Vector2(-2.4, -0.7), Vector2(-0.2, -2.6),
		Vector2(0.2, -4.4), Vector2(1.2, -5.3)]), dark, 0.74, true)
	draw_line(Vector2(-0.3, -2.8), Vector2(2.4, 0.6), pale, 0.86, true)
	var t := smoothstep(0.0, 0.57, _phase)
	var piece := rim + Vector2(-11.0 * t, 14.0 * t * t - 10.0 * t)
	draw_set_transform(piece, 4.8 * t)
	pale.a *= 1.0 - smoothstep(0.29, 0.56, _phase)
	var facet := PackedVector2Array([Vector2(-2, -0.6), Vector2(0.3, -1.7), Vector2(1.6, 1.2)])
	draw_colored_polygon(facet, pale)
	draw_line(facet[0], facet[2], Color(0.54, 0.29, 0.16, pale.a), 0.9, true)
	draw_set_transform(Vector2.ZERO)
