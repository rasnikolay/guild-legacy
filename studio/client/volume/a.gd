extends Node3D

const Form := preload("res://volume/form.gd")
const INK := Color("171b2b")
const STEEL := Color("708999")
const PALE := Color("c3d6d3")
const GOLD := Color("e1ad60")
const BRASS := Color("a0663f")
const HIDE := Color("723e33")
const RUST := Color("a05134")
const JOINT := Color("373544")
const BOOT := Color("482e2b")
const SEA := Color("266072")

var _rig := Node3D.new()
var _body: Node3D
var _head: Node3D
var _cape: Node3D
var _grip: Node3D
var _narrow: Node3D
var _wide: Node3D
var _reflection: Node3D
var _thigh: Array[Node3D] = []
var _shin: Array[Node3D] = []
var _foot: Array[Node3D] = []
var _sleeve: Array[Node3D] = []
var _cuff: Array[Node3D] = []
var _cap: Array[Node3D] = []
var _fist: Array[Node3D] = []


func _init() -> void:
	_rig.name = "Rig"
	add_child(_rig)
	_build_body()
	_build_helm()
	_build_cloth()
	_build_weapon()
	for side: int in [-1, 1]:
		_build_leg(side)
		_build_arm(side)
	set_blade(false)
	pose("idle", 0.0, Vector2.RIGHT)


func _build_body() -> void:
	var m := Form.new()
	m.loft([
		Vector4(0.237, -0.162, 0.171, -0.012), Vector4(0.24, -0.145, 0.174, -0.012),
		Vector4(0.185, 0.08, 0.141, 0), Vector4(0.184, 0.17, 0.14, 0)
	], [BRASS, HIDE, INK], 12)
	# Overlapping lames and the rolled upper lip of the breastplate.
	m.loft([
		Vector4(0.179, 0.081, 0.15, 0), Vector4(0.192, 0.12, 0.156, 0),
		Vector4(0.182, 0.186, 0.148, 0), Vector4(0.204, 0.196, 0.161, 0),
		Vector4(0.201, 0.261, 0.165, 0), Vector4(0.224, 0.27, 0.179, 0),
		Vector4(0.26, 0.447, 0.2, 0.018), Vector4(0.246, 0.523, 0.179, 0.01),
		Vector4(0.126, 0.591, 0.121, 0.008)
	], [INK, STEEL, INK, STEEL, INK, STEEL, Color("99b1b8"), PALE], 12)
	m.loft([Vector4(0.211, 0.005, 0.16, 0), Vector4(0.202, 0.086, 0.165, 0)], [BOOT], 12)
	m.bulb(Vector3(0, 0.048, 0.165), Vector3(0.066, 0.051, 0.022), GOLD)
	m.bulb(Vector3(0, 0.048, 0.182), Vector3(0.04, 0.028, 0.016), BOOT)
	m.rod(Vector3(0, 0.257, 0.178), Vector3(0, 0.497, 0.223), 0.011, 0.021, PALE)
	for s: float in [-1, 1]:
		m.rod(Vector3(0, 0.338, 0.209), Vector3(s * 0.19, 0.495, 0.135), 0.011, 0.021, GOLD)
		m.rod(Vector3(s * 0.15, -0.15, 0.131), Vector3(s * 0.117, 0.02, 0.122), 0.015, 0.008, RUST)
		for y: float in [0.127, 0.204, 0.284]:
			m.bulb(Vector3(s * 0.099, y, 0.143 + (y - 0.12) * 0.15), Vector3.ONE * 0.012, GOLD, 6)
	m.bulb(Vector3(0.205, 0.003, 0.022), Vector3(0.084, 0.102, 0.097), HIDE)
	m.bulb(Vector3(0.218, 0.045, 0.031), Vector3(0.086, 0.053, 0.1), RUST)
	m.bulb(Vector3(0.301, 0.028, 0.041), Vector3.ONE * 0.016, GOLD)
	m.loft([
		Vector4(0.157, 0.52, 0.153, 0.034), Vector4(0.201, 0.58, 0.17, 0.023),
		Vector4(0.162, 0.66, 0.14, 0.001)
	], [Color("153141"), SEA])
	m.bulb(Vector3(0.144, 0.539, 0.135), Vector3(0.047, 0.054, 0.028), GOLD)
	m.bulb(Vector3(0.144, 0.539, 0.155), Vector3(0.029, 0.035, 0.02), SEA)
	_body = m.attach(_rig, "Core")


func _build_helm() -> void:
	var m := Form.new()
	m.loft([
		Vector4(0.108, -0.167, 0.111, 0.046), Vector4(0.144, -0.092, 0.155, 0.023),
		Vector4(0.149, -0.034, 0.167, 0.013), Vector4(0.158, 0.014, 0.177, 0.014),
		Vector4(0.176, 0.026, 0.193, 0.016), Vector4(0.17, 0.053, 0.183, 0.007),
		Vector4(0.147, 0.111, 0.149, 0), Vector4(0.093, 0.156, 0.104, -0.009),
		Vector4(0.036, 0.177, 0.04, -0.013)
	], [STEEL, Color("516979"), INK, BRASS, PALE, STEEL, Color("96aeb7"), PALE], 12)
	var ridge := [
		Vector3(0, -0.105, 0.191), Vector3(0, 0.044, 0.213), Vector3(0, 0.143, 0.13),
		Vector3(0, 0.183, 0), Vector3(0, 0.135, -0.113), Vector3(0, 0.04, -0.18)
	]
	for i: int in ridge.size() - 1:
		m.rod(ridge[i], ridge[i + 1], 0.014, 0.017, GOLD if i < 2 else PALE)
	for s: float in [-1, 1]:
		m.bulb(Vector3(s * 0.145, -0.028, 0.015), Vector3(0.028, 0.076, 0.069), INK)
		m.bulb(Vector3(s * 0.161, -0.019, 0.021), Vector3(0.022, 0.039, 0.04), GOLD)
		m.rod(Vector3(s * 0.134, 0.034, 0.131), Vector3(s * 0.018, 0.016, 0.207), 0.013, 0.019, PALE)
		for i: int in 3:
			var x := s * (0.034 + 0.027 * i)
			m.rod(Vector3(x, -0.104, 0.181 - i * 0.012), Vector3(x, -0.062, 0.184 - i * 0.012), 0.005, 0.009, INK)
	_head = m.attach(_body, "Head")
	_head.position = Vector3(0, 0.755, 0.048)


func _build_cloth() -> void:
	var m := Form.new()
	var folds := [Color("18364b"), SEA, Color("357581"), Color("21465f")]
	for s: float in [-1, 1]:
		var last := PackedVector3Array()
		for t: float in [0, 0.33, 0.81, 0.9, 0.922, 1]:
			var row := PackedVector3Array()
			for i: int in 7:
				var u := i / 6.0
				var split := maxf(t - 0.62, 0.0) * (1 - u) * 0.24
				var x := s * (u * (0.225 + 0.125 * t) + split)
				var y := -t * (0.89 - u * 0.13 - (0.086 if i == 0 else 0.0) + (i % 2) * 0.035)
				var z := -0.09 * t - (i % 2) * (0.028 + 0.066 * t) + u * u * 0.085 * (1 - t)
				row.append(Vector3(x, y, z))
			if not last.is_empty():
				for i: int in 6:
					var cloth: Color = GOLD if t == 0.922 else folds[i % 4]
					m.quad(last[i], last[i+1], row[i+1], row[i], cloth)
					m.quad(last[i], row[i], row[i+1], last[i+1], cloth)
				m.rod(last[6], row[6], 0.01, 0.01, Color("699797"))
			last = row
	_cape = m.attach(_body, "Cloth", Form.MATTE)
	_cape.position = Vector3(0, 0.582, -0.144)


func _build_leg(side: int) -> void:
	var m := Form.new()
	m.loft([
		Vector4(0.107, -0.1, 0.125, 0), Vector4(0.125, 0.27, 0.133, 0),
		Vector4(0.084, 0.82, 0.095, 0), Vector4(0.088, 1, 0.091, 0)
	], [JOINT, JOINT, BOOT])
	m.rod(Vector3(-side * 0.11, 0.09, 0), Vector3(-side * 0.09, 0.7, 0), 0.019, 0.012, HIDE)
	_thigh.append(m.attach(_rig, "UpperLeg", Form.MATTE))
	m = Form.new()
	m.loft([
		Vector4(0.095, 0.01, 0.095, 0), Vector4(0.109, 0.16, 0.118, -0.008),
		Vector4(0.104, 0.21, 0.116, -0.007), Vector4(0.074, 0.75, 0.086, 0),
		Vector4(0.08, 0.81, 0.09, 0), Vector4(0.079, 1.04, 0.081, 0)
	], [INK, BRASS, STEEL, HIDE, BOOT], 8)
	m.bulb(Vector3(0, 0.019, 0.051), Vector3(0.111, 0.25, 0.101), STEEL)
	m.rod(Vector3(0, 0, 0.151), Vector3(0, 0.73, 0.09), 0.018, 0.008, PALE)
	_shin.append(m.attach(_rig, "LowerLeg"))
	m = Form.new()
	m.loft([
		Vector4(0.104, -0.1, 0.177, 0.064), Vector4(0.11, -0.059, 0.181, 0.064),
		Vector4(0.103, 0.015, 0.168, 0.061), Vector4(0.082, 0.085, 0.094, 0)
	], [INK, BOOT, HIDE])
	m.rod(Vector3(-0.09, 0.019, 0.145), Vector3(0.09, 0.019, 0.145), 0.018, 0.018, BRASS)
	_foot.append(m.attach(_rig, "Foot", Form.MATTE))


func _build_arm(side: int) -> void:
	var m := Form.new()
	m.loft([
		Vector4(0.105, 0, 0.121, 0), Vector4(0.097, 0.57, 0.102, 0),
		Vector4(0.099, 0.64, 0.108, 0), Vector4(0.081, 1.11, 0.084, 0)
	], [JOINT, BRASS, HIDE], 8)
	_sleeve.append(m.attach(_rig, "UpperArm", Form.MATTE))
	m = Form.new()
	m.loft([
		Vector4(0.078, -0.12, 0.081, 0), Vector4(0.104, 0.16, 0.107, 0),
		Vector4(0.104, 0.23, 0.107, 0), Vector4(0.072, 0.76, 0.076, 0),
		Vector4(0.07, 0.82, 0.075, 0), Vector4(0.065, 1, 0.067, 0)
	], [BOOT, GOLD, STEEL, BRASS, BOOT], 8)
	_cuff.append(m.attach(_rig, "LowerArm"))
	m = Form.new()
	var tint := PALE if side == 1 else STEEL
	m.loft([
		Vector4(0.148, -0.151, 0.164, 0), Vector4(0.158, -0.132, 0.171, 0),
		Vector4(0.143, -0.071, 0.165, 0), Vector4(0.19, -0.062, 0.201, 0),
		Vector4(0.189, -0.039, 0.202, 0), Vector4(0.15, 0.069, 0.163, 0),
		Vector4(0.071, 0.128, 0.09, 0)
	], [BRASS, tint.darkened(0.26), INK, GOLD, tint, tint.lightened(0.09)])
	for i: int in 5:
		var angle := PI * i / 5
		m.bulb(Vector3(side * 0.179 * sin(angle), -0.021, 0.19 * cos(angle)), Vector3.ONE * 0.015, GOLD, 6)
	var cap := m.attach(_rig, "Shoulder")
	cap.scale = Vector3.ONE * (1.09 if side == 1 else 0.84)
	_cap.append(cap)
	m = Form.new()
	m.bulb(Vector3.ZERO, Vector3(0.087, 0.098, 0.086), BOOT)
	for i: int in 4:
		m.bulb(Vector3(0, 0.049 - i * 0.034, 0.048), Vector3(0.075, 0.023, 0.051), HIDE, 6)
	m.bulb(Vector3(-side * 0.068, 0.039, 0.043), Vector3(0.036, 0.042, 0.05), RUST, 6)
	_fist.append(m.attach(_rig, "Hand", Form.MATTE))


func _build_weapon() -> void:
	var m := Form.new()
	m.rod(Vector3(0, -0.162, 0), Vector3(0, 0.161, 0), 0.029, 0.03, INK)
	m.bulb(Vector3(0, -0.174, 0), Vector3(0.054, 0.062, 0.054), GOLD)
	m.bulb(Vector3(0, 0.134, 0), Vector3(0.064, 0.071, 0.054), GOLD)
	m.bulb(Vector3(0, 0.134, 0.046), Vector3(0.032, 0.036, 0.019), SEA)
	for s: float in [-1, 1]:
		var quillon := Vector3(s * 0.183, 0.108, 0)
		m.rod(Vector3(0, 0.136, 0), quillon, 0.038, 0.019, BRASS)
		m.rod(quillon, quillon + Vector3(s * 0.035, -0.046, 0), 0.029, 0.016, GOLD)
	_grip = m.attach(_rig, "Grip")
	_narrow = _edge(false)
	_wide = _edge(true)
	m = Form.new()
	for face: float in [-1, 1]:
		var a := Vector3(-0.044 * face, -0.084, 0.004 * face)
		var b := Vector3(0, -0.014, 0.024 * face)
		var c := Vector3(0.044 * face, 0.084, 0.004 * face)
		var d := Vector3(0, 0.018, 0.024 * face)
		m.tri(a, b, d, Color.WHITE)
		m.tri(b, c, d, Color.WHITE)
	var shine := StandardMaterial3D.new()
	shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shine.albedo_color = Color("fff7de")
	_reflection = m.attach(_grip, "Highlight", shine)
	_reflection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _edge(wide: bool) -> Node3D:
	var m := Form.new()
	var width := 0.106 if wide else 0.054
	var rows := [
		Vector3(0, 0.146, width * 0.82), Vector3(0, 0.27, width),
		Vector3(0, 0.885, width * 0.84), Vector3(width * 0.73 if wide else 0, 1.07, 0.002)
	]
	for face: float in [-1, 1]:
		var last := PackedVector3Array()
		for row: Vector3 in rows:
			var strip := PackedVector3Array()
			for k: float in [-1, -0.66, 0, 0.66, 1]:
				var depth := minf(0.021, row.z) * (1.0 - absf(k))
				strip.append(Vector3(row.x + k * row.z * face, row.y, depth * face))
			if not last.is_empty():
				var colors := [PALE, Color("708999"), Color("aac4cd"), Color("eefaff")]
				for i: int in 4:
					m.quad(last[i], last[i+1], strip[i+1], strip[i], colors[i])
			last = strip
		m.rod(Vector3(0, 0.208, face * 0.022), Vector3(0, 0.704, face * 0.022), 0.009, 0.002, STEEL)
	return m.attach(_grip, "Wide" if wide else "Narrow")


func set_blade(wide: bool) -> void:
	_narrow.visible = not wide
	_wide.visible = wide
	_reflection.scale.x = 1.94 if wide else 1.0


func pose(action: String, phase: float, facing: Vector2) -> void:
	Form.turn(_rig, facing)
	var p := clampf(phase, 0, 1)
	# The stage can enter and leave the guard without depending on the last frame.
	var guard := 0.0
	if action == "guard":
		guard = smoothstep(0.47, 0.86, p)
	elif action == "recoil":
		guard = 1.0 - smoothstep(0.14, 0.92, p)
	var retreat := sin(PI * p) if action == "backstep" else 0.0
	var breath := sin(TAU * p) if action in ["idle", "guard"] else 0.0
	var walk := action in ["walk", "backstep"]
	var stride := sin(TAU * p) if walk else 0.0
	var hit := sin(PI * sqrt(p)) if action in ["hit", "recoil"] else 0.0
	var down := smoothstep(0.0, 0.93, p) if action == "fall" else 0.0
	var load_back := 0.0
	var cut := 0.0
	var follow := 0.0
	if action == "windup":
		cut = smoothstep(0.59, 1, p)
		load_back = smoothstep(0, 0.57, p) * (1 - cut)
	elif action == "strike":
		cut = 1 - smoothstep(0.24, 1, p)
		follow = sin(PI * minf(1, p / 0.52))
	var glint := 0.0
	if action == "windup":
		glint = 0.86 * cut
	elif action == "strike":
		glint = 0.86 + 0.14 * smoothstep(0, 0.13, p)
	_reflection.visible = glint > 0.001 and glint < 0.999
	_reflection.position.y = 0.266 + 0.554 * glint
	_reflection.scale.y = maxf(0.001, sin(glint * PI))
	var hips := Vector3(
		0.036 * stride + 0.05 * (cut - load_back),
		0.866 + 0.009 * breath - 0.032 * absf(stride) - 0.082 * cut - 0.052 * hit,
		0.127 * cut - 0.055 * load_back - 0.072 * hit)
	hips = hips.lerp(Vector3(0, 0.216, -0.32), down)
	var twist := -0.19 * stride - 0.63 * load_back + 0.49 * cut + 0.22 * follow - 0.31 * hit
	_body.position = hips
	_body.rotation = Vector3(0.22 * cut - 0.21 * hit - 1.53 * down - 0.17 * retreat, twist, -0.083 * stride + 0.13 * hit)
	_head.rotation = Vector3(-0.125 * cut + 0.19 * down, -twist * 0.72, 0.067 * breath)
	_cape.rotation = Vector3((0.06 + 0.175 * absf(stride)) + 0.088 * stride + 0.12 * cut - 0.30 * down, -0.42 * twist, 0.16 * stride + 0.05 * breath)
	for i: int in 2:
		var s := float(i * 2 - 1)
		var step := fposmod(p + 0.5 + 0.5 * i, 1.0)
		var lift := maxf(0, -sin(TAU * step)) if walk else 0.0
		var advance := 0.49 * (absf(step * 2 - 1) - 0.5) if walk else 0.245 * s
		var ankle := Vector3(0.161 * s, 0.10 + lift * 0.122, advance)
		ankle = ankle.lerp(Vector3(0.226 * s, 0.103, 0.478 + s * 0.023), down)
		var top := hips + Vector3(0.106 * s, 0, 0)
		var knee := Form.bend(top, ankle, Vector3(0.14 * s, down, 1 - down), 0.432, 0.414)
		Form.span(_thigh[i], top, knee)
		Form.span(_shin[i], knee, ankle, Vector3(0, down, 1 - down))
		_foot[i].position = ankle
		_foot[i].rotation.y = s * (0.13 + down * 0.43)
		var shoulder := _body.transform * Vector3(s * 0.267, 0.507, 0)
		var hand := shoulder + Vector3(0.11 * s, -0.467 + hit * 0.139, 0.221 - 0.16 * s * stride)
		if i == 0:
			hand = hand.lerp(shoulder + Vector3(-0.296, 0.227, 0.268), load_back)
			hand = hand.lerp(shoulder + Vector3(0.133, -0.237, 0.401), cut)
			hand += Vector3(0.25, -0.049, -0.024) * follow
			hand += Vector3(-0.22, 0.206, -0.26) * guard
			_grip.rotation = Vector3(1.05 - 0.9 * load_back + 1.16 * cut + 0.107 * follow + 0.13 * stride + 0.52 * down + 0.18 * guard,
				-0.64 - 0.51 * load_back + 0.665 * cut + 0.614 * follow - 0.7 * down - 1.08 * guard, 0)
			_grip.rotate_object_local(Vector3.UP, 0.81 - 0.65 * down - 0.15 * cut)
		else:
			hand += Vector3(0.078, 0.22, 0.186) * load_back + Vector3(0.125, 0.112, -0.427) * cut
			hand += Vector3(0.148, 0.12, 0) * retreat
		hand = hand.lerp(shoulder + Vector3(s * 0.381, -0.112, 0.35), down)
		var pole := Vector3(0.63 * s, -0.45 + 0.66 * down, -1.0 + down)
		var elbow := Form.bend(shoulder, hand, pole, 0.314, 0.303)
		Form.span(_sleeve[i], shoulder, elbow)
		Form.span(_cuff[i], elbow, hand)
		_cap[i].position = shoulder.lerp(elbow, 0.096)
		_cap[i].rotation = Vector3(-1.5 * down, twist, s * (0.123 + 0.41 * load_back))
		_fist[i].position = hand
		_fist[i].basis = _grip.basis if i == 0 else Basis(Vector3.RIGHT, -0.41 + 0.34 * cut)
	_grip.position = _fist[0].position
