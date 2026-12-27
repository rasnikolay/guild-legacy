extends "res://features/actors/actor.gd"

const BASE := preload("res://actors/c/layer_01.svg")
const COVER := preload("res://actors/c/layer_02.svg")
const FACE := preload("res://actors/c/layer_03.svg")
const JOINT := preload("res://actors/c/layer_04.svg")
const HAND := preload("res://actors/c/layer_05.svg")
const INK := Color("#0e101d")
const SLATE := Color("#383b50")
const RUST := Color("#9b5034")
const SKY := Color("#9fb8c3")
const WARM := Color("#ffd085")
const PLANE := Vector2(1.0, 0.285)

var _guard := true
var contact_offset := Vector2.ZERO
var _step_travel := Vector2.ZERO
var _body_progress := 0.0
var _near_step := 0.0
var _far_step := 0.0


class Motion:
	var breath := 0.0
	var stride := 0.0
	var step := 0.0
	var gather := 0.0
	var drive := 0.0
	var press := 0.0
	var trace := 0.0
	var recoil := 0.0
	var rattle := 0.0
	var buckle := 0.0
	var drop := 0.0
	var rest := 0.0


func set_guard(active: bool) -> void:
	if _guard != active:
		_guard = active
		queue_redraw()


func set_footwork(travel: Vector2, body: float, near_step: float, far_step: float) -> void:
	if (_step_travel == travel and _body_progress == body
			and _near_step == near_step and _far_step == far_step):
		return
	_step_travel = travel
	_body_progress = body
	_near_step = near_step
	_far_step = far_step
	queue_redraw()


func _motion() -> Motion:
	var m := Motion.new()
	var t := _phase
	match _action:
		"idle":
			m.breath = sin(TAU * t)
		"walk":
			m.stride = sin(TAU * t)
			m.step = cos(TAU * t)
		"windup":
			m.drive = pow(smoothstep(0.61, 1.0, t), 1.6)
			m.gather = smoothstep(0.0, 0.53, t) * (1.0 - m.drive)
			m.trace = smoothstep(0.45, 1.0, m.drive)
		"strike":
			m.drive = 1.0 - smoothstep(0.15, 0.96, t)
			m.press = sin(PI * minf(t / 0.52, 1.0))
			m.trace = 1.0 - smoothstep(0.05, 0.38, t)
		"hit":
			m.recoil = sin(PI * sqrt(t))
			m.rattle = sin(TAU * t * 1.8) * (1.0 - t) * (1.0 - t)
		"fall":
			m.recoil = sin(PI * minf(t / 0.46, 1.0))
			m.buckle = smoothstep(0.06, 0.54, t)
			m.rest = smoothstep(0.47, 0.86, t)
			m.drop = smoothstep(0.24, 0.64, t) - 0.09 * sin(PI * smoothstep(0.64, 0.88, t))
	return m


func _draw() -> void:
	var m := _motion()
	var near := 1.0 if _right.y >= 0.0 else -1.0
	var lean := -4.0 * m.gather + 8.0 * m.drive - 6.0 * m.recoil - 3.0 * m.buckle
	var shift := near * (-3.5 * m.gather + 2.0 * m.drive + 5.0 * m.drop) - 2.4 * m.step
	var weight := (_forward * lean + _right * shift) * PLANE
	var height := 36.0 + 1.05 * m.breath - 2.0 * m.stride * m.stride
	height -= 2.6 * m.gather + 4.0 * m.drive + 2.2 * m.press + 5.0 * m.buckle + 19.0 * m.drop
	var chest := weight + Vector2.UP * height
	var roll := 0.06 * m.stride + near * (0.13 * m.gather - 0.1 * m.drive + 0.21 * m.drop)
	roll += 0.13 * m.rattle
	_shadow(weight * 0.5 + Vector2(2, 1), 33.0 + 4.0 * m.buckle, 12.0, 0.95)
	_shadow(weight, 21.0, 8.0 + m.drop * 4.0)

	var hips := chest - _forward * PLANE * 11.0 + Vector2.DOWN * (15.0 - 10.0 * m.drop)
	_leg(hips, -near, m)
	_leg(hips, near, m)
	_arm(chest, -near, false, m)
	_detail(BASE, chest, Vector2(50, 40 - 17 * m.drop), roll)
	_head(chest, m, roll)
	if _guard:
		var lock := chest - _forward * Vector2(6.5, 2.0) + Vector2.UP * (2.5 - 1.5 * m.drop)
		lock += Vector2(m.rattle * 2.0, m.press + 0.6 * m.stride)
		_detail(COVER, lock, Vector2(56, 38 - 18 * m.drop), roll * 0.75)
	_arm(chest, near, true, m)


func _leg(hips: Vector2, side: float, m: Motion) -> void:
	var socket := hips + _right * PLANE * (side * 9.0)
	var lift := maxf(0.0, -side * m.step)
	var track := _forward * (-14.0 - side * 6.5 * m.stride - 3.0 * m.buckle)
	track += _right * side * (11.0 + 5.0 * m.buckle)
	var sole := track * PLANE
	if 0.0 < _body_progress and _body_progress < 1.0:
		# Компенсируем движение корпуса, пока стопа стоит на земле.
		var progress := _near_step if side * _right.y >= 0.0 else _far_step
		sole += _step_travel * (progress - _body_progress)
		lift += 0.85 * 4.0 * progress * (1.0 - progress)
	var heel := sole + Vector2.UP * (4.0 + 4.3 * lift)
	var knee := socket.lerp(heel, 0.4) + (_right * side * 6.5 + _forward * 4.0) * PLANE
	knee.y -= 2.5 * lift
	_shadow(sole, 8.5, 3.5, 0.88 - lift * 0.4)
	_link(socket, knee, 15.0, 13.0)
	_link(knee, heel, 11.0, 8.0)
	_detail(JOINT, knee, Vector2(15, 15), 0.2 * side)
	var toes := _forward.rotated(0.41 * side)
	draw_circle(heel, 5.5, INK)
	for digit: float in [-1.0, 0.0, 1.0]:
		var toe := heel + toes.orthogonal() * PLANE * (digit * 3.5)
		var tip := toe + toes * PLANE * (9.0 - absf(digit)) + Vector2.DOWN * 2.0
		_stroke(toe, tip, 6, 2, INK)
		_stroke(toe + Vector2.UP, tip, 4, 1, Color("#6a6470"))
		_stroke(toe.lerp(tip, 0.56), tip, 2.5, 0.55, Color("#c1926c"))


func _link(a: Vector2, b: Vector2, width: float, end: float) -> void:
	_stroke(a, b, width + 2.5, end + 2.5, INK)
	_stroke(a, b, width, end, SLATE)
	var light := (b - a).orthogonal().normalized()
	if light.dot(Vector2(-0.45, -1.0)) < 0:
		light = -light
	var ridge := a + light * (width * 0.38)
	_stroke(ridge, b + light * (end * 0.34), 2.5, 1.3, SKY)
	_stroke(a, b - light * (end * 0.24), width * 0.45, end * 0.35, Color("#252336"))
	_stroke(a.lerp(b, 0.57), a.lerp(b, 0.76), width * 0.92, end, RUST)
	_stroke(a.lerp(b, 0.57), a.lerp(b, 0.63), width * 0.93, end, Color("#d48b52"))


func _head(chest: Vector2, m: Motion, roll: float) -> void:
	var reach := 22.0 + 1.5 * m.drive - 3.0 * m.gather - 3.0 * m.recoil
	var depth := 11.0 + 6.25 * maxf(0.0, -_forward.y)
	var at := chest + _forward * Vector2(reach, depth)
	at.y += 6.0 + 0.45 * m.breath + m.stride - 2.0 * m.recoil - 5.0 * m.drop
	at = at.lerp(chest + _forward * Vector2(23, 8) + Vector2.DOWN * 4.0, m.rest)
	var angle := _forward.angle() - PI * 0.5 + roll + 0.09 * m.rattle
	var opening := 1.0 + m.breath * 0.5 + m.gather * 4.0 + m.recoil * 2.0
	var chin := at + Vector2.DOWN * (opening + 3.0) + _forward * 6.0
	_link(chest, at, 21.0, 19.0)
	draw_circle(chin, 8.0, INK)
	_stroke(chin + _right * 6.5, chin - _right * 6.5, 6, 6, Color("#802f26"))
	_stroke(chin + _right * 4.0, chin - _right * 4.0, 3, 3, Color("#ec7831"))
	_detail(FACE, at, Vector2(34, 28 - 3 * m.rest), angle)


func _arm(chest: Vector2, side: float, lead: bool, m: Motion) -> void:
	var spread := 19.0 + m.breath * 0.6 + 5.0 * m.buckle
	var socket := chest + (_right * side * spread + _forward * (5.0 + side * m.stride * 2.0)) * PLANE
	socket.y += 6.0 - 4.0 * m.drop
	var lift := maxf(0.0, side * m.step)
	var track := 14.0 + side * m.stride * 6.5 + (4.0 if lead else -3.0) * absf(_forward.x)
	var ground := (_forward * track + _right * side * (23.0 + m.buckle * 11.0)) * PLANE
	var palm := ground + Vector2.UP * (11.5 + lift * 6.5)
	var twist := side * (0.18 + 0.49 * m.buckle) - _forward.x * 0.27
	var contact := 1.0 - 0.55 * lift
	if lead:
		var high := _right * side * Vector2(33, 0) + _forward * Vector2(23, 2)
		high.y -= 48.0 + 8.0 * absf(_forward.x) + 3.0 * smoothstep(0.0, 1.0, _forward.y)
		var point := _forward * Vector2(42, 18 + 26 * maxf(0.0, -_forward.y))
		point += _right * side * Vector2(10, 4) + Vector2.UP * 9.0
		var floor_point := point
		point += contact_offset
		var arc := 4.0 * m.drive * m.gather
		palm += (high - palm) * m.gather + (point - palm) * m.drive
		palm += (Vector2.UP * 8.0 + _forward * 5.0) * arc + Vector2.DOWN * m.press
		contact *= 1.0 - m.gather
		ground = ground.lerp(floor_point + Vector2.DOWN * 9.0, m.drive)
		contact *= 1.0 - clampf(-contact_offset.y / 30.0, 0.0, 1.0) * m.drive
		twist *= 1.0 - m.gather - m.drive
		twist -= side * (2.34 * m.gather + acos(clampf(_forward.y, -1.0, 1.0)) * m.drive)
		socket += _forward * PLANE * (4.0 * m.drive)
		socket.y -= m.gather * 6.5
		if m.trace > 0.0:
			_trail(palm, high, side, m.trace)
	else:
		socket.y += m.gather * 4.0
	var elbow := socket.lerp(palm, 0.48) + (_right * side * 10.0 - _forward * 8.0) * PLANE
	elbow.y -= 2.5 * lift + 3.0 * m.recoil
	if lead:
		var span := palm - socket
		var normal := Vector2(-span.y, span.x) * side / maxf(18.0, span.length())
		var bend := sqrt(maxf(4.0, 19.5 * 19.5 - 0.25 * span.length_squared()))
		var turn := 1.0 - 2.0 * m.gather * smoothstep(0.25, 0.85, _forward.y)
		var joint := socket.lerp(palm, 0.5) + normal * bend * turn
		elbow = elbow.lerp(joint, m.gather + m.drive)
	_shadow(ground, 10.0, 4.5, 0.9 * contact)
	_link(socket, elbow, 16.0, 14.0)
	_detail(JOINT, socket, Vector2(21, 21), side * 0.24 + 0.15 * m.stride)
	_detail(JOINT, elbow, Vector2(17, 16), -side * 0.53)
	_link(elbow, palm, 12.5, 14.0)
	_detail(HAND, palm, Vector2(20, 22), twist)


func _trail(palm: Vector2, high: Vector2, side: float, strength: float) -> void:
	var bend := _forward * 5.0 + Vector2.UP * 8.0
	for lane: float in [-1.0, 1.0]:
		var start := palm + _right * side * lane * 5.0
		var previous := start
		for i: int in range(1, 7):
			var t := float(i) / 8.0
			var at := start.lerp(high, t) + bend * (4.0 * t * (1.0 - t))
			var tint := WARM if lane < 0 else SKY
			tint.a = strength * (1.0 - t)
			_stroke(previous, at, 4.0 * (1.13 - t), 4.0 * (1.0 - t), tint)
			previous = at
