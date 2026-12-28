extends Node2D

# Fixed to the clipped 1280 × 540 field, outside the formation.
const CISTERN := preload("res://r02/landscapes/cistern.svg")
const SLUICE := preload("res://r02/field/beast/sluice.svg")
const VAULT := preload("res://r02/landscapes/vault.svg")
const CROOK := preload("res://r02/landscapes/crook.svg")
const SAMARA := preload("res://r02/field/beast/samara.svg")
const THICKET := preload("res://r02/landscapes/thicket.svg")
const TENDRIL := preload("res://r02/landscapes/tendril.svg")
const HALO := preload("res://features/room_details/light.svg")
const DARK := Color("#101d28")
const BRONZE := Color("#b17a50")
const RIM := Color("#efd092")
const SEALS := {
	"escort": preload("res://r02/insignia/escort.svg"),
	"escort_failed": preload("res://r02/insignia/escort_failed.svg"),
	"mining": preload("res://r02/insignia/mining.svg"),
	"blueprint": preload("res://r02/insignia/blueprint.svg"),
}
const SECURED := preload("res://r02/insignia/secured.svg")
const Landmark := preload("res://r02/landscapes/landmark.gd")
const Ledger := preload("res://r02/insignia/ledger.gd")
var _sign := Node2D.new()
var _assigned := false
var _task := -1
var _seal := ""
var _secured := false
var _scene := 0
var _hard := false
var _time := 0.0
var _opacity := 1.0
var _light := 0.0


func _ready() -> void:
	_sign.position = Vector2(248,80)
	_sign.hide()
	_sign.draw.connect(_harbor)
	add_child(_sign)


func place(scene_id: int, reinforced: bool, view: Dictionary = {}) -> void:
	_seal = ""
	_secured = false
	_scene = scene_id
	_hard = reinforced
	_assigned = false
	_task = -1
	_sign.visible = _harbor_run(view)
	if _sign.visible:
		_assigned = view.run.get("goal_selected") == true
		_swing()
		_sign.queue_redraw()
	visible = scene_id != 1 or reinforced
	queue_redraw()


func _harbor_run(view: Dictionary) -> bool:
	var run: Variant = view.get("run")
	if _scene not in [3,4] or not run is Dictionary:
		return false
	if not run.get("id") is String or run.id.is_empty():
		return false
	var cycle: Variant = run.get("cycle")
	if not (cycle is int or cycle is float) or cycle < 1 or cycle != int(cycle):
		return false
	if run.get("room") != 1 and run.get("room") != 2 and run.get("room") != 3:
		return false
	# The arena supplies the condition; older run headers may omit it.
	# Never infer the condition from the number on a scenery asset.
	var condition: Variant = view.get("condition", run.get("condition"))
	if condition != ("fortified" if _hard else "normal"):
		return false
	var route: Variant = run.get("route_id")
	if route == Landmark.BUNDLE_ROUTE:
		if (_hard or _scene != Landmark.BUNDLE_FIELDS.scene_id or view.get("route_id") != route
				or view.get("room") != run.room or view.get("order") != null or run.get("order") != null
				or not Landmark.matches_bundle(view, run)):
			return false
		_task = Landmark.BUNDLE_ROUTE
		return true
	var expected := {"location_id":10, "scene_id":_scene, "route_id":_scene,
			"condition":condition, "difficulty":1 if _hard else 0}
	for key: String in expected:
		if view.get(key,run.get(key)) != expected[key] or run.get(key,expected[key]) != expected[key]:
			return false
	_task = _scene
	return true


func show_order(key: String, secured: bool) -> void:
	if key == _seal and secured == _secured:
		return
	_seal = key
	_secured = secured
	queue_redraw()


func seek(seconds: float, light: float, passage: float) -> void:
	# Limit ambient work to 30 Hz, preserve smooth camera fades.
	var sample_time := floorf(seconds * 30.0) / 30.0
	if _time == sample_time and _opacity == 1.0 - passage and _light == light:
		return
	_time = sample_time
	_light = light
	_opacity = 1.0 - passage
	if _sign.visible:
		_swing()
	queue_redraw()


func _swing() -> void:
	_sign.rotation = 0.026 * sin(_time * 1.5)
	_sign.modulate.a = _opacity


func _draw() -> void:
	if _scene != 1 and _opacity > 0.0:
		for side in 2:
			var anchor := Vector2(0 if side == 0 else 1280, 0)
			var direction := Vector2(1 if side == 0 else -1, 1)
			draw_set_transform(anchor, 0.0, direction)
			var t := _time + 2.2 * side
			match _scene:
				0: _vault(t, side)
				2: _thicket(t, side)
				3: _mooring(t)
				4: _pulley(t, side)
				5: _grass(t)
				6: _silk(t)
				7: _willow(t)
				8, 9: _tassels(t)
			draw_set_transform(Vector2.ZERO)
	if _hard and not _sign.visible:
		_standard()
	elif SEALS.has(_seal) and _opacity > 0.0:
		_commission()


func _harbor() -> void:
	# The entire pendant swings from the same pin. Keep the existing order
	# to the left and the rear fighter's head and health clear to the right.
	var hub := Vector2(0,62)
	for side: int in [-1,1]:
		var foot := Vector2(24 * side,36)
		_sign.draw_line(Vector2.ZERO,foot,DARK,7,true)
		_sign.draw_line(Vector2.ZERO,foot,BRONZE,3,true)
		_sign.draw_line(Vector2.ZERO,foot,RIM,1,true)
	_sign.draw_circle(hub,40,DARK,true,-1,true)
	_sign.draw_arc(hub,38,0,TAU,48,BRONZE,2,true)
	Landmark.harbor_seal(_sign,hub,_task,1 if _hard else 0)
	if _hard:
		Ledger.mark(_sign,Vector2(0,13),"shield",false)
	if _assigned:
		_sign.draw_line(Vector2(0,99),Vector2(0,109),BRONZE,5,true)
		Ledger.mark(_sign,Vector2(0,117),"focus",false)


func _commission() -> void:
	var at := Vector2(181 + 3 * sin(_time * 1.4), 194)
	var cord := Color(RIM, _opacity)
	var iron := Color(DARK, _opacity)
	for x in [-17, 17]:
		var start := Vector2(181 + x, 145)
		var end := at + Vector2(x, -19)
		draw_line(start, end, iron, 5, true)
		draw_line(start, end, cord, 1.6, true)
	draw_set_transform(at, 0.04 * cos(_time * 1.4))
	var cloth := PackedVector2Array([Vector2(-23, -22), Vector2(23, -22),
			Vector2(23, 16), Vector2(0, 29), Vector2(-23, 16), Vector2(-23, -22)])
	draw_colored_polygon(cloth, iron)
	draw_polyline(cloth, cord, 2.0, true)
	draw_texture_rect(SEALS[_seal], Rect2(-18, -18, 36, 36), false, Color(Color.WHITE, _opacity))
	draw_set_transform(Vector2.ZERO)


func _mooring(t: float) -> void:
	var last := Vector2(52, 69)
	for i in 19:
		var point := Vector2(52 + sin(t * 0.89) * i * 0.74, 80 + i * 12)
		var width := 5.0 if i % 2 == 0 else 2.2
		draw_line(last, point, Color(DARK, _opacity), 7.0, true)
		draw_arc(point, width, 0.0, TAU, 8, Color(BRONZE, _opacity), 2.8, true)
		draw_arc(point, width, PI, 1.62 * PI, 6, Color(RIM, _opacity), 1.2, true)
		last = point
	draw_arc(last + Vector2(6, 14), 14, -0.35, PI * 1.39, 20, Color(DARK, _opacity), 8.0, true)
	draw_arc(last + Vector2(6, 14), 14, 0.25, PI, 12, Color(RIM, _opacity), 2.0, true)


func _pulley(t: float, side: int) -> void:
	var center := Vector2(84 + 6.0 * sin(t * 1.6), 320 + 43.0 * sin(t * 0.74))
	for sign_x: float in [-1.0, 1.0]:
		var root := Vector2(80 + 60 * sign_x, 72)
		var end := center + Vector2(sign_x * 27.0, 0.0)
		draw_line(root, end, Color(DARK, _opacity), 11.0, true)
		draw_line(root, end, Color(BRONZE, _opacity), 6.0, true)
		for i in 18:
			var point := root.lerp(end, i / 18.0)
			draw_line(point - Vector2(3, 2), point + Vector2(3, 2), Color(RIM, _opacity), 1.6)
	draw_circle(center, 32, Color(DARK, _opacity))
	draw_arc(center, 26, 0.0, TAU, 36, Color(BRONZE, _opacity), 6, true)
	var axis := Vector2.from_angle(center.y / 26.0)
	draw_line(center - 22 * axis, center + 22 * axis, Color(RIM, _opacity), 5, true)
	draw_circle(center, 8, Color(BRONZE, _opacity))
	if _secured and side == 1:
		# A drafting compass, without the wax seal of a delivered drawing.
		draw_set_transform(center + Vector2(0, 29), sin(t * 0.74) * 0.06)
		var sky := Color("#a5e5e3", _opacity)
		var leg := 20.0 + 5.0 * sin(t * 0.88)
		for foot in [Vector2(-leg, 63), Vector2(leg, 63)]:
			draw_line(Vector2.ZERO, foot, Color(DARK, _opacity), 10, true)
			draw_line(Vector2.ZERO, foot * 0.84, Color(RIM, _opacity), 6, true)
			draw_line(foot * 0.84, foot, sky, 3, true)
		draw_arc(Vector2.ZERO, 37, 0.98, 2.16, 16, sky, 3, true)
		draw_circle(Vector2.ZERO, 8, Color(BRONZE, _opacity))
		draw_circle(Vector2.ZERO, 4, sky)
	if _secured and side == 0:
		# The first delivery stays on the hoist. The plan is still only a goal.
		for dx in [-22, 22]:
			draw_line(center + Vector2(0, 31), center + Vector2(dx, 54),
					Color(RIM, _opacity), 3.0, true)
		draw_texture_rect(SECURED, Rect2(center + Vector2(-30, 43), Vector2(60, 60)),
				false, Color(Color.WHITE, _opacity))


func _grass(t: float) -> void:
	for i in 24:
		var root := Vector2(8 + i * 8, 632)
		var length := 48.0 + fmod(23.0 * i, 96.0)
		var lean := 12.0 * sin(t * 2.0 + i * 0.32) + 31.0
		var tip := root + Vector2(lean, -length)
		var shade := Color("#534b35").lerp(Color("#283e52"), _light * 0.5)
		draw_colored_polygon(PackedVector2Array([root - Vector2(5, 0),
				root + Vector2(6, -length * 0.58), tip, root + Vector2(6, 0)]), Color(shade, _opacity))
		draw_line(tip, root.lerp(tip, 0.69), Color(RIM, _opacity * 0.69), 1.6, true)


func _standard() -> void:
	# Two metal bars also appear on strengthened enemy gauges.
	draw_set_transform(Vector2(227, 80))
	var plate := PackedVector2Array([Vector2(-19, 0), Vector2(19, 0), Vector2(19, 48),
			Vector2(0, 63), Vector2(-19, 48)])
	draw_colored_polygon(plate, DARK)
	draw_polyline(plate, RIM, 2.5, true)
	for y in [24, 37]:
		draw_polyline(PackedVector2Array([Vector2(-12, y), Vector2(0, y - 7), Vector2(12, y)]),
				Color("#ffa566"), 5.0, true)
	draw_set_transform(Vector2.ZERO)


func _vault(t: float, side: int) -> void:
	if _light <= 0.0:
		# У ближнего камня свет от воды и углей ложится на разные края листа.
		var stem := Vector2(18,607) if side == 0 else Vector2(24,636)
		var edge := Color("78b6a6") if side == 0 else Color("daa65e")
		for i in 6:
			var span := 63 + i*11
			var tip := stem + Vector2.UP.rotated(0.17+i*0.23+0.026*sin(t*1.6+i))*span
			var mid := stem.lerp(tip,0.55) + Vector2(-2,-3)
			var rib := (tip-stem).normalized().orthogonal()*7
			draw_colored_polygon(PackedVector2Array([stem,mid+rib,tip,mid-rib]),Color("0a1a1e",_opacity))
			draw_line(mid+rib,tip,Color(edge,0.62*_opacity),1.2,true)
		return
	var fire := 0.5 + 0.3 * sin(4.0 * t) + 0.2 * sin(7.7 * t)
	var shade := Color("#a5c9d9").lerp(Color("#ffcc8f"), _light * 0.5)
	draw_texture(VAULT, Vector2(0, 80), Color(shade, _opacity))
	# Lantern pivots under the top bracket. Glass and light share one centre.
	var hook := Vector2(91, 106)
	var pivot := hook
	var axis := Vector2.DOWN.rotated(0.083 * sin(1.7 * t))
	var links := 11 if side == 0 else 17
	for i in links:
		var end := pivot + axis * 8
		draw_line(pivot, end, Color(DARK, _opacity), 5, true)
		draw_arc(end, 2.8 if i % 2 == 0 else 1.4, 0, TAU, 8, Color(BRONZE, _opacity), 1.5)
		pivot = end
	var center := pivot + Vector2(0, 21)
	var glow := Color("#ffad55") if side == 0 else Color("#81dfd9")
	draw_texture_rect(HALO, Rect2(center - Vector2(84, 99), Vector2(168, 198)), false,
			Color(glow, _opacity * (0.39 + 0.31 * fire)))
	var cage := PackedVector2Array([pivot, center + Vector2(16, -9), center + Vector2(11, 14),
			center + Vector2(0, 23), center + Vector2(-11, 14), center + Vector2(-16, -9), pivot])
	draw_colored_polygon(cage.slice(0, 6), Color(DARK, _opacity))
	draw_polyline(cage, Color(BRONZE, _opacity), 3, true)
	for x in range(-1, 2):
		var pane := center + Vector2(x * 7, 0)
		draw_line(pane - Vector2(x, 8), pane + Vector2(0, 10),
				Color(glow.lightened(fire * 0.5), _opacity), 5, true)
	# The moving lantern casts a broken reflection in the stationary basin.
	draw_texture(CISTERN, Vector2(0, 466), Color(shade, _opacity))
	draw_texture_rect(SLUICE, Rect2(27, 134, 40, 35), false, Color(shade, _opacity))
	for i in 4:
		var glint := Vector2(68 + 0.36 * (center.x - 91) + 2 * sin(t * 3.2 + i), 491 + 3 * i)
		var length := 3.5 + 2.5 * sin(i * 2.1 + t * 1.8)
		draw_line(glint - Vector2(length, 0), glint + Vector2(length, 0),
				Color(glow, _opacity * (0.34 + 0.42 * fire)), 1.5)
	var drop := fposmod(t * 0.47, 1.0)
	var pool := Vector2(47, 495)
	if drop < 0.57:
		var at := Vector2(47, 166 + 329 * pow(drop / 0.57, 2))
		draw_line(at, at + Vector2(0, 8), Color(0.69, 0.93, 1.0, _opacity), 2)
	else:
		var age := (drop - 0.57) / 0.43
		draw_set_transform_matrix(_side_transform(side, pool, 0.0, Vector2(1, 0.34)))
		draw_arc(Vector2.ZERO, 3 + age * 23, 0, TAU, 20, Color(0.61, 0.89, 0.95,
				(1.0 - age) * _opacity), 1.6, true)


func _side_transform(side: int, origin: Vector2, angle: float, size: Vector2) -> Transform2D:
	var mirror := Transform2D.IDENTITY
	if side == 1:
		mirror = Transform2D(Vector2.LEFT, Vector2.DOWN, Vector2(1280, 0))
	return mirror * Transform2D(angle, size, 0.0, origin)


func _thicket(t: float, side: int) -> void:
	var shade := Color("#fffbd7").lerp(Color("#77a7ca"), _light * 0.5)
	draw_texture(THICKET, Vector2(0, 80), Color(shade, _opacity))
	for i in 3:
		var point := Vector2(39 + i * 18, 467 + i * 17)
		var pulse := 0.5 + 0.5 * sin(t * 1.55 - i * 0.81)
		draw_texture_rect(HALO, Rect2(point - Vector2(49, 39), Vector2(98, 78)), false,
				Color(0.36, 1.0, 0.85, _opacity * (0.19 + 0.25 * pulse + 0.15 * _light)))
	# The insect clings to the moving stem. Both wings share the same hinge.
	var bend := 0.047 * sin(1.17 * t)
	var stem := _side_transform(side, Vector2(51, 607), bend, Vector2.ONE)
	draw_set_transform_matrix(stem)
	draw_texture(CROOK, Vector2(-12, -168), Color(shade, _opacity))
	var rest := Vector2(102, -160)
	var flutter := pow(maxf(0.0, sin(1.03 * t)), 8) * sin(10.0 * t)
	for wing: float in [-1, 1]:
		var tilt := -1.32 + wing * (0.60 + 0.33 * flutter)
		draw_set_transform_matrix(stem * Transform2D(tilt, Vector2(1, wing), 0.0, rest))
		draw_texture_rect(SAMARA, Rect2(0, -6, 21, 12), false, Color(shade, _opacity))
	for i in 3:
		var branch := Vector2(51 + 42 * i, 86 + 9 * i)
		var scale_factor := 1.28 - 0.21 * i
		var sway := sin(1.24 * t - i) * 0.13 + 0.04 * sin(3.13 * t)
		draw_set_transform_matrix(_side_transform(side, branch, sway, Vector2.ONE * scale_factor))
		draw_texture(TENDRIL, Vector2(-16, 0), Color(shade, _opacity))


func _silk(t: float) -> void:
	# Two hems on the harder course. The ring and ties remain outside
	# the far bells and fade together when the camera travels.
	var cord := Vector2(29, 172)
	draw_line(Vector2(75, 77), cord, Color(DARK, _opacity), 11, true)
	draw_line(Vector2(75, 77), cord, Color(BRONZE, _opacity), 5, true)
	draw_arc(cord, 15, 0, TAU, 24, Color(RIM, _opacity), 5, true)
	var red := Color(0.63, 0.17, 0.12, _opacity)
	var last := cord + Vector2(0, 12)
	for i in range(1, 10):
		var sway := sin(0.74 * i - t * 1.52) * i * 1.62
		var point := cord + Vector2(2 * i + sway, 12 + i * 29)
		var a := last + Vector2(-17, 0)
		var b := point + Vector2(-17, 0)
		var width := Vector2(36, 0)
		draw_colored_polygon(PackedVector2Array([a, b, b + width, a + width]), red)
		draw_line(a, b, Color(DARK, _opacity), 6)
		draw_line(a + width, b + width, Color(BRONZE, _opacity), 4)
		if i == 8 or (_hard and i == 7):
			draw_line(b, b + width, Color(RIM, _opacity), 7)
		last = point


func _willow(t: float) -> void:
	var shade := Color(0.07, 0.14, 0.18, _opacity)
	var rim := Color(0.47, 0.59, 0.36, _opacity * (0.96 - _light * 0.19))
	for i in 4:
		var root := Vector2(12 + i * 27, 636)
		var tip := root + Vector2(14 + 10 * sin(t * 1.36 + i), -149 + i * 23)
		var bend := root.lerp(tip, 0.6) + Vector2(-23, 0)
		draw_polyline(PackedVector2Array([root, bend, tip]), shade, 5, true)
		for j in 4:
			var point := tip.lerp(bend, j * 0.25)
			var leaf := point + Vector2((21 + 3 * j) * (-1 if j % 2 == 0 else 1),
					-30 + 6 * cos(t * 1.36 + j))
			var rib := point.lerp(leaf, 0.67) + Vector2(7, -4)
			draw_colored_polygon(PackedVector2Array([point, rib, leaf, rib - Vector2(13, 0)]), shade)
			draw_line(point, rib, rim, 2, true)


func _tassels(t: float) -> void:
	var dye := Color("#4c9588") if _scene == 8 else Color("#bc4e2f")
	for i in 3:
		var root := Vector2(14 + i * 22, 72)
		var pin := root + Vector2(5 * sin(t * 1.43 + i), 120 - 26 * i)
		var tail := pin + Vector2(13 * sin(t * 1.43 + i - 0.4), 62 - i * 7)
		draw_line(root, pin, Color(DARK, _opacity), 6, true)
		draw_line(root, pin, Color(RIM, _opacity), 2, true)
		draw_colored_polygon(PackedVector2Array([pin - Vector2(7, 0), pin + Vector2(7, 0),
				tail + Vector2(13, 0), tail - Vector2(0, 10), tail - Vector2(12, 0)]), Color(dye, _opacity))
		draw_line(pin, tail - Vector2(0, 12), Color(RIM, _opacity), 2, true)
		draw_arc(pin, 7, 0, TAU, 12, Color(BRONZE, _opacity), 4, true)
