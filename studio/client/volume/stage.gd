extends Node3D

const Form := preload("res://volume/form.gd")
const DURATION := 4.8
const AXIS := Vector2(0.96, 0.28)
const LINE := Vector3(AXIS.x, 0.0, AXIS.y)

var _time := 0.0


func _ready() -> void:
	_floor()
	_contact($A, Vector2(0.405, 0.39))
	_contact($B, Vector2(0.542, 0.497))
	set_time(_time)


func set_time(seconds: float) -> void:
	_time = fposmod(seconds, DURATION)
	var t := _time
	var approach := smoothstep(0, 1.1, t)
	var close_in := smoothstep(1.96, 2.53, t)
	var reset := smoothstep(3.43, DURATION, t)
	var retreat := sin(PI * smoothstep(1.5, 1.96, t))
	var recoil := sin(PI * smoothstep(2.93, 3.43, t))
	$A.position = LINE * (-1.96 + 0.98 * (approach - reset) - 0.143 * recoil)
	$B.position = LINE * (1.42 - 0.46 * approach + 0.132 * retreat - 0.92 * close_in + 1.38 * reset)
	if t < 1.1:
		$A.pose("walk", approach, AXIS)
		$B.pose("walk", approach, -AXIS)
	elif t < 1.5:
		$A.pose("windup", (t - 1.1) / 0.4, AXIS)
		$B.pose("idle", (t - 1.1) / 0.4, -AXIS)
	elif t < 1.96:
		$A.pose("strike", (t - 1.5) / 0.46, AXIS)
		$B.pose("hit", (t - 1.5) / 0.46, -AXIS)
	elif t < 2.93:
		$A.pose("guard", (t - 1.96) / 0.97, AXIS)
		if t < 2.53:
			$B.pose("walk", fposmod(close_in * 2, 1.0), -AXIS)
		else:
			$B.pose("windup", (t - 2.53) / 0.4, -AXIS)
	elif t < 3.43:
		$B.pose("strike", (t - 2.93) / 0.5, -AXIS)
		$A.pose("recoil", (t - 2.93) / 0.5, AXIS)
	else:
		$A.pose("backstep", 1.0 - reset, AXIS)
		$B.pose("walk", fposmod(3 * (1 - reset), 1.0), -AXIS)


func _contact(actor: Node3D, radius: Vector2) -> void:
	var m := Form.new()
	for i: int in 24:
		var u := TAU * i / 24
		var v := TAU * (i + 1) / 24
		var a := Vector3(radius.x * sin(u), 0, radius.y * cos(u))
		var b := Vector3(radius.x * sin(v), 0, radius.y * cos(v))
		m.fade_triangle(a, b)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(0.015, 0.019, 0.035, 0.73)
	var patch := m.attach(actor, "Contact", material)
	patch.position.y = 0.007
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _floor() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 31845
	var stone := Form.new()
	var wet := Form.new()
	var slate := Color("45565b")
	stone.quad(Vector3(-5, -0.05, 4), Vector3(5, -0.05, 4),
		Vector3(5, -0.05, -4), Vector3(-5, -0.05, -4), Color("19232c"))
	for j: int in range(-4, 5):
		var x := -4.7 - random.randf() * 0.81
		while x < 4.2:
			var width := random.randf_range(0.76, 1.43)
			var pos := Vector3(x + width * 0.5, 0, 0.748 * j + 0.18)
			var shade := slate.darkened(random.randf_range(0, 0.128) + smoothstep(1.3, 3.7, pos.length()) * 0.44)
			_slab(stone, pos, width * 0.5 - 0.009, shade, random)
			x += width
	for pos: Vector3 in [Vector3(-1.44, 0.002, 1.058), Vector3(1.29, 0.002, -1.54), Vector3(2.74, 0.002, 0.201)]:
		_pool(wet, pos, random)
	for i: int in 46:
		var pos := Vector3(random.randf_range(-3.3, 3.3), 0, random.randf_range(-2.51, 2.2))
		if pos.length() < 1.57 or absf(pos.z) < 0.74:
			continue
		for n: int in random.randi_range(2, 6):
			var size := random.randf_range(0.016, 0.081)
			var offset := Vector3(random.randf_range(-0.18, 0.18), 0, random.randf_range(-0.136, 0.136))
			stone.bulb(pos + offset, Vector3(1.33, 0.73, 1) * size, Color("514443") if n == 1 else slate.darkened(0.35), 5)
	stone.attach(self, "Ground", Form.MATTE)
	wet.attach(self, "Water")


func _slab(m: Form, center: Vector3, w: float, tint: Color, random: RandomNumberGenerator) -> void:
	var h := 0.365
	var corners := PackedVector3Array()
	for sign_pair: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)]:
		var corner := Vector3(sign_pair.x * w, 0, sign_pair.y * h)
		var chip := random.randf_range(0.024, 0.105)
		var x := corner - Vector3(sign_pair.x * chip, 0, 0)
		var z := corner - Vector3(0, 0, sign_pair.y * chip * 0.72)
		var swap := sign_pair.x != sign_pair.y
		corners.append(z if swap else x)
		corners.append(x if swap else z)
	var patch := center + Vector3(random.randf_range(-0.135, 0.135), 0, 0.04)
	for i: int in 8:
		var a := corners[i]
		var b := corners[(i + 1) % 8]
		var u := center + a * 0.952
		var v := center + b * 0.952
		m.tri(patch, u, v, tint.darkened(random.randf() * 0.064))
		m.quad(u, center + a + Vector3.DOWN * 0.047,
			center + b + Vector3.DOWN * 0.047, v, tint.lightened(random.randf() * 0.052))
	# Short, discontinuous mineral streaks on the top surface.
	for i: int in 11:
		var p := center + Vector3(random.randf_range(-0.6, 0.46) * w, 0.001, random.randf_range(-0.28, 0.27))
		var q := p + Vector3(random.randf_range(0.024, 0.121), 0, random.randf_range(-0.037, 0.024))
		m.tri(p, q, p + Vector3.FORWARD * random.randf_range(0.004, 0.032), tint.lightened(0.052) if i % 2 else tint.darkened(0.155))


func _pool(m: Form, center: Vector3, random: RandomNumberGenerator) -> void:
	var boundary := PackedVector3Array()
	for i: int in 24:
		var angle := TAU * i / 24
		boundary.append(Vector3(0.78 * sin(angle), 0, 0.33 * cos(angle)) * random.randf_range(0.59, 1.19))
	for i: int in 24:
		var a := boundary[i]
		var b := boundary[(i + 1) % 24]
		m.tri(center, center + a, center + b, Color("273e4d"))
		var tint := Color("729398") if i in [3, 4, 12, 14, 15, 16, 20] else Color("213139")
		m.quad(center + a, center + a * 1.041, center + b * 1.041, center + b, tint)
