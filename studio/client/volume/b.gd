extends Node3D

const Form := preload("res://volume/form.gd")
const INK := Color("181423")
const PLUM := Color("412637")
const SHELL := Color("654051")
const RUSSET := Color("a45137")
const LIGHT := Color("c38c77")
const FIRE := Color("fc7639")
const HONEY := Color("ffe5a0")
const REACH := [Vector2(0.52, 0.771), Vector2(0.791, 0.295), Vector2(0.777, -0.293), Vector2(0.509, -0.746)]
const KNEE := [Vector2(0.386, 0.497), Vector2(0.616, 0.191), Vector2(0.587, -0.178), Vector2(0.407, -0.49)]

# Shared by both sides. XYZ are segment lengths, W is the chord across the last two.
const LENGTHS := [
	Vector4(0.42, 0.465, 0.15, 0.592),
	Vector4(0.54, 0.46, 0.13, 0.57),
	Vector4(0.53, 0.47, 0.13, 0.58),
	Vector4(0.51, 0.48, 0.15, 0.60),
]

var _rig := Node3D.new()
var _core: Node3D
var _back: Node3D
var _jaw: Array[Node3D] = []
var _upper: Array[Node3D] = []
var _lower: Array[Node3D] = []
var _tip: Array[Node3D] = []


func _init() -> void:
	_rig.name = "Rig"
	add_child(_rig)
	_build_shell()
	for s: float in [-1, 1]:
		_build_jaw(s)
		for pair: int in 4:
			_build_leg(pair)
	pose("idle", 0.0, Vector2.LEFT)


func _build_shell() -> void:
	var m := Form.new()
	m.loft([
		Vector4(0.133, -0.153, 0.154, 0.055), Vector4(0.219, -0.063, 0.225, 0.064),
		Vector4(0.234, 0.025, 0.245, 0.065), Vector4(0.207, 0.103, 0.21, 0.061),
		Vector4(0.156, 0.149, 0.151, 0.033), Vector4(0.066, 0.164, 0.074, 0.013)
	], [INK, PLUM, SHELL, PLUM, SHELL], 12)
	for s: float in [-1, 1]:
		for i: int in 3:
			var at := Vector3(s * (0.054 + 0.055 * i), 0.055 + 0.019 * i, 0.28 - 0.043 * i)
			var radius := 0.053 - 0.011 * i
			m.bulb(at, Vector3.ONE * radius * 1.22, INK)
			m.bulb(at + Vector3(0, 0.009, 0.011), Vector3.ONE * radius, FIRE)
			m.bulb(at + Vector3(-0.25, 0.69, 0.86) * radius, Vector3.ONE * radius * 0.41, HONEY, 6)
		m.rod(Vector3(s * 0.14, 0.121, 0.145), Vector3(s * 0.039, 0.166, -0.066), 0.025, 0.008, LIGHT)
		m.rod(Vector3(s * 0.168, -0.049, 0.182), Vector3(s * 0.226, -0.085, 0.378), 0.044, 0.009, RUSSET)
	_core = m.attach(_rig, "Core")
	m = Form.new()
	m.loft([
		Vector4(0.116, -0.216, 0.174, 0), Vector4(0.258, -0.116, 0.291, 0.019),
		Vector4(0.299, 0.014, 0.329, 0), Vector4(0.291, 0.034, 0.33, 0),
		Vector4(0.258, 0.143, 0.289, -0.02), Vector4(0.164, 0.213, 0.193, -0.036),
		Vector4(0.076, 0.24, 0.084, -0.047)
	], [INK, PLUM, RUSSET, SHELL, Color("795364"), SHELL], 12)
	# Broken chevrons run over the curvature of the dorsal plates.
	for s: float in [-1, 1]:
		for i: int in 3:
			var depth := 0.121 - 0.114 * i
			var start := Vector3(0.025 * s, 0.235 - 0.018 * absf(i - 1), depth)
			var corner := Vector3(0.156 * s, 0.213 - 0.025 * absf(i - 1), depth - 0.083)
			var end := Vector3(0.243 * s, 0.138 - 0.04 * absf(i - 1), depth - 0.061)
			m.rod(start, corner, 0.023, 0.032, PLUM)
			m.rod(corner, end, 0.032, 0.007, PLUM)
			m.rod(start + Vector3.UP * 0.021, corner + Vector3.UP * 0.026, 0.008, 0.014, FIRE if i == 1 else LIGHT)
			m.rod(corner, end + Vector3.UP * 0.022, 0.02, 0.003, RUSSET)
		m.rod(Vector3(0.157 * s, 0.126, -0.213), Vector3(0.106 * s, 0.099, -0.383), 0.06, 0.008, PLUM)
	_back = m.attach(_core, "Back")
	_back.position = Vector3(0, 0.085, -0.322)


func _build_jaw(s: float) -> void:
	var m := Form.new()
	m.bulb(Vector3.ZERO, Vector3(0.074, 0.079, 0.084), PLUM)
	var elbow := Vector3(s * 0.034, -0.013, 0.106)
	var hook := Vector3(s * 0.023, -0.065, 0.172)
	m.rod(Vector3.ZERO, elbow, 0.069, 0.051, RUSSET)
	m.rod(elbow, hook, 0.051, 0.029, LIGHT)
	m.rod(hook, Vector3(-s * 0.058, -0.121, 0.211), 0.03, 0.001, HONEY)
	var jaw := m.attach(_core, "Hinge")
	jaw.position = Vector3(0.099 * s, -0.055, 0.239)
	_jaw.append(jaw)


func _build_leg(pair: int) -> void:
	var m := Form.new()
	m.bulb(Vector3.ZERO, Vector3(0.064, 0.183, 0.068), INK)
	m.loft([
		Vector4(0.048, 0, 0.055, 0), Vector4(0.07, 0.257, 0.063, 0),
		Vector4(0.068, 0.32, 0.062, 0), Vector4(0.043, 0.813, 0.047, 0),
		Vector4(0.056, 1, 0.056, 0)
	], [PLUM, RUSSET, SHELL, INK], 7)
	m.rod(Vector3(0, 0.306, 0.057), Vector3(0, 0.821, 0.045), 0.014, 0.004, LIGHT)
	m.bulb(Vector3(0, 1, 0), Vector3(0.065, 0.126, 0.073), PLUM)
	m.bulb(Vector3(0, 1, 0.045), Vector3(0.045, 0.087, 0.034), RUSSET)
	m.rod(Vector3(0, 0.989, 0.067), Vector3(0, 1.15, 0.097), 0.018, 0.002, LIGHT)
	_upper.append(m.attach(_rig, "Link"))
	m = Form.new()
	m.loft([
		Vector4(0.051, 0, 0.05, 0), Vector4(0.061, 0.138, 0.057, 0),
		Vector4(0.057, 0.207, 0.052, 0), Vector4(0.031, 0.907, 0.029, 0),
		Vector4(0.034, 1.044, 0.034, 0)
	], [PLUM, RUSSET if pair == 0 else SHELL, PLUM, INK], 7)
	m.rod(Vector3(0, 0.179, 0.051), Vector3(0, 0.771, 0.029), 0.011, 0.003, SHELL)
	m.rod(Vector3(0, 0.352, 0.03), Vector3(0, 0.21, 0.092), 0.018, 0.001, INK)
	_lower.append(m.attach(_rig, "Shank"))
	m = Form.new()
	m.rod(Vector3(0, -0.074, 0), Vector3(0, 0.78, 0), 0.033, 0.016, INK)
	m.rod(Vector3(0, 0.71, 0), Vector3(0, 1, 0), 0.019, 0.002, RUSSET)
	_tip.append(m.attach(_rig, "Point"))


func pose(action: String, phase: float, facing: Vector2) -> void:
	Form.turn(_rig, facing)
	var p := clampf(phase, 0, 1)
	var breath := sin(TAU * p) if action == "idle" else 0.0
	var walk := action == "walk"
	var stride := sin(TAU * p) if walk else 0.0
	var hit := sin(PI * sqrt(p)) if action == "hit" else 0.0
	var fold := smoothstep(0.05, 0.81, p) if action == "fall" else 0.0
	var prepare := 0.0
	var drive := 0.0
	if action == "windup":
		drive = smoothstep(0.62, 1, p)
		prepare = smoothstep(0, 0.57, p) * (1 - drive)
	elif action == "strike":
		drive = 1 - smoothstep(0.1, 1, p)
	var size := 1 - smoothstep(0.59, 1, p) if action == "fall" else 1.0
	_rig.visible = size > 0.001
	_rig.scale = Vector3.ONE * maxf(size, 0.001)
	_core.position = Vector3(0.025 * stride + 0.063 * hit - 0.172 * drive,
		0.337 + 0.017 * breath + 0.021 * absf(stride) + 0.063 * prepare - 0.077 * hit - 0.161 * fold,
		0.210 * drive - 0.104 * prepare - 0.139 * hit)
	_core.rotation = Vector3(-0.22 * prepare + 0.115 * drive - 0.15 * hit, 0.075 * stride + 0.31 * hit, -0.34 * hit)
	_back.rotation = Vector3(0.113 * breath + 0.18 * prepare - 0.21 * hit, -0.18 * stride, 0.12 * stride)
	for i: int in 2:
		var s := float(i * 2 - 1)
		_jaw[i].rotation = Vector3(0.165 * breath - 0.33 * prepare - 0.11 * drive, s * (0.16 + 0.447 * prepare + 0.02 * drive), 0)
		for pair: int in 4:
			var n := i * 4 + pair
			var step := fposmod(p + 0.5 * ((i + pair) % 2), 1.0)
			var lift := maxf(0, -sin(TAU * step)) if walk else 0.0
			var advance := 0.23 * (absf(step * 2 - 1) - 0.5) if walk else (0.115 if (i + pair) % 2 == 0 else -0.115)
			var base := _core.transform * Vector3(s * 0.146, -0.041, 0.194 - 0.108 * pair)
			var reach: Vector2 = REACH[pair]
			var ridge: Vector2 = KNEE[pair]
			var foot := Vector3(s * reach.x, 0.002 + 0.133 * lift, reach.y + advance)
			var guide := Vector3(s * ridge.x, 0.536 + 0.079 * lift + 0.019 * breath, ridge.y + 0.5 * advance)
			guide += Vector3(0, 0.047 * prepare - 0.1 * hit, 0.122 * drive - 0.065 * hit)
			if pair == 0:
				foot += Vector3(s * (0.115 * prepare - 0.156 * drive), 0.252 * prepare, 0.193 * drive - 0.114 * prepare)
				guide += Vector3(s * 0.094 * prepare, 0.12 * prepare, 0.115 * drive)
			var curl := fold + 0.22 * hit
			guide = guide.lerp(base + Vector3(0.154 * s, 0.149, ridge.y * 0.356), curl)
			foot = foot.lerp(base + Vector3(-0.068 * s, -0.079, ridge.y * 0.447), curl)
			var lengths: Vector4 = LENGTHS[pair]
			var knee := Form.bend(base, foot, guide - base, lengths.x, lengths.w)
			var joint := Form.bend(knee, foot, Vector3(0.058 * s, -0.037, 0), lengths.y, lengths.z)
			Form.span(_upper[n], base, knee, Vector3.UP)
			Form.span(_lower[n], knee, joint, Vector3.RIGHT * s)
			Form.span(_tip[n], joint, foot)
