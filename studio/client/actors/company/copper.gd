extends "res://actors/company/hood.gd"

# Собственные рисунки Guild Legacy. Сменные предметы и привязки кистей
# из модели B, силуэт и механика движения независимы от неё.
const PORTRAIT := preload("copper.svg")
const FLEECE := preload("fleece.svg")
const RAISED := -2.22
const EDGE := Vector2(39, 13)


func _motion() -> Motion:
	var m := Motion.new()
	match _action:
		"idle":
			m.air = sin(TAU * _phase)
		"walk":
			# Ступня проходит опорную часть шага равномерно, в воздухе
			# догоняет корпус. Начинает шаг с другой ноги, чем спутник в капюшоне.
			m.step = 1.0 - 4.0 * minf(_phase, 1.0 - _phase)
			m.lift = -sin(TAU * _phase)
		"windup":
			m.brace = smoothstep(0.0, 0.53, _phase)
			m.drive = smoothstep(0.55, 1.0, _phase)
			m.light = smoothstep(0.77, 1.0, _phase)
		"strike":
			m.brace = 1.0 - smoothstep(0.27, 1.0, _phase)
			m.drive = 1.0 - smoothstep(0.15, 0.83, _phase)
			m.follow = sin(PI * smoothstep(0.0, 0.49, _phase))
			m.light = 1.0 - smoothstep(0.0, 0.25, _phase)
		"hit":
			m.recoil = sin(PI * sqrt(_phase))
		"fall":
			m.drop = smoothstep(0.0, 0.58, _phase)
			m.roll = smoothstep(0.24, 0.86, _phase)
			m.settle = sin(PI * smoothstep(0.86, 1.0, _phase))
	return m


func _reach(_m: Motion) -> float:
	return EDGE.length()


func _loaded_angle() -> float:
	return RAISED if _forward.x >= 0 else PI - RAISED


func _draw() -> void:
	var m := _motion()
	var side := 1.0 if _forward.x >= 0 else -1.0
	# Сначала садится на заднюю ногу, затем таз ведёт плечо вперёд.
	var prepare := m.brace if _action == "windup" else 0.0
	var load_back := prepare * (1.0 - m.drive)
	var shift := -5 * load_back + 6 * m.drive - 5 * m.recoil - 8 * m.roll
	var squat := 3 * m.brace + 2 * m.follow + 2 * m.recoil + 14 * m.drop
	var hips := Vector2(0, -21 + squat - 2 * m.lift * m.lift)
	hips += _forward * shift - _right * 1.4 * m.lift
	var lean := side * (0.13 - 0.33 * load_back + 0.15 * m.drive - 0.39 * m.recoil)
	lean += side * (0.09 * m.follow - 1.56 * m.roll + 0.13 * m.settle)
	var up := Vector2.UP.rotated(lean)
	var chest := hips + up * (16 + 0.8 * m.air - 3 * m.drop)
	var head := chest + up * (15 - 2 * m.recoil) + _forward * (2 - 3 * m.recoil)
	var turn := lean * 0.8 - side * (0.11 * m.step + 0.13 * load_back)
	var span := Vector2(side * (10 + 3 * m.step - 17 * load_back), 4).rotated(turn)
	var guard := chest + _forward * (20 + 4 * m.step + 5 * load_back - 8 * m.drive)
	guard.y += 1 - 7 * load_back - 9 * m.recoil + 5 * m.drive
	guard = guard.lerp(chest - up * 12, m.roll)
	var hand := chest + _forward * (12 - 8 * m.step) + Vector2.DOWN * (10 - m.lift)
	hand += (_forward * 3 + Vector2.UP * 8) * m.recoil
	hand = hand.lerp(chest - _forward * 16 + Vector2.UP * 4, prepare)
	# Остриё приходит в ту же точку (66, -13), что у B на поле глав.
	hand = hand.lerp(_forward * 27 + Vector2.UP * 26, m.drive)
	hand += Vector2.DOWN * 3 * m.follow
	hand = hand.lerp(Vector2(5 * side, 4), m.roll)
	var angle := 0.19 + 0.08 * m.step - 0.05 * m.air - 1.41 * m.recoil
	angle = lerpf(angle, RAISED, prepare)
	angle = lerpf(angle, EDGE.angle(), m.drive) + 0.25 * m.follow
	angle = lerpf(angle, -0.07, m.roll)
	if side < 0: angle = PI - angle

	_shadow(Vector2(1, 1), 23 + 16 * m.roll, 8 + 4 * m.roll)
	_shadow(Vector2(hips.x, 0), 16, 5)
	_leg(hips, -side, m, side)
	_leg(hips, side, m, side)
	var elbow := _arm(chest - span, guard, -side)
	_bracer(elbow, guard, -side)
	_palm(guard, _forward.angle(), false)
	var body := chest.lerp(hips, 0.35)
	_detail(FLEECE, body, Vector2(48, 36), turn)
	if _chest != Vector2.ZERO:
		draw_set_transform(body, turn)
		_part(_chest, Rect2(-25, -15, 50, 30))
		draw_set_transform(Vector2.ZERO)
	draw_set_transform(head, lean * 0.74, Vector2(side, 1))
	draw_texture_rect(PORTRAIT, Rect2(-19, -17, 35, 37), false)
	draw_set_transform(Vector2.ZERO)
	# Ближняя рука проводит клинок перед лицом, иначе он исчезает в замахе.
	elbow = _arm(chest + span, hand, side)
	_bracer(elbow, hand, side)
	_weapon(hand, angle, m)


func _leg(hips: Vector2, limb: float, m: Motion, side: float) -> void:
	var lift := maxf(0.0, limb * m.lift)
	var stride := -9.0 * side
	var plant := 0.0
	if _action == "walk":
		stride = 12 * m.step
	elif limb != side:
		plant = smoothstep(0.0, 0.72, m.drive)
		stride -= side * (10 * plant + 3 * m.recoil)
		lift = 1.6 * plant * (1.0 - plant)
	var foot := (_right * 5 + _forward * stride) * limb
	foot.y += 4 * plant
	foot = foot.lerp(Vector2(side * 14, limb * side * 4), m.roll)
	var ankle := foot - Vector2.DOWN * (4 + 8 * lift)
	var joint := hips + _right * limb * 4
	var knee := joint.lerp(ankle, 0.46) + _forward * (5 + 6 * lift + 3 * m.brace)
	knee.y -= 9 * m.drop * (1.0 - m.roll)
	var toe := ankle + _forward.rotated(limb * 0.15) * 7 + Vector2.DOWN
	_shadow(foot, 8, 3, 1.0 - 0.8 * lift)
	_stroke(joint, knee, 15, 11, INK)
	_stroke(joint, knee, 12, 9, Color("344053"))
	draw_circle(knee, 6, INK, true, -1, true)
	if _boots != Vector2.ZERO:
		_boot(knee, ankle, toe, limb)
		return
	_stroke(knee, ankle, 12, 8, INK)
	_stroke(knee, ankle, 9, 6, LEATHER)
	_stroke(knee, knee.lerp(ankle, 0.32), 10, 9, BRASS)
	draw_line(ankle, toe, INK, 9, true)
	for point in [ankle, toe]:
		draw_circle(point, 4.5, INK, true, -1, true)
		draw_circle(point, 3, LEATHER, true, -1, true)
	draw_line(ankle, toe, LEATHER, 6, true)
	draw_line(ankle + Vector2.UP * 2, toe + Vector2.UP * 2, BRASS, 1.4, true)
