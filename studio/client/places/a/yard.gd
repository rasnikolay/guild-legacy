extends Node2D

# The parent supplies the same time and weather as the surrounding buildings.
const PAVING := preload("res://places/a/paving.svg")
const BASIN := preload("res://places/a/basin.svg")
const AID := preload("res://places/a/aid.svg")
const POST := preload("res://places/a/post.svg")
# World-space origin. The working face sits below the last repeat button
# and left of both contribution rows, clear of the returning rear hero.
const TRAINING := Vector2(620, 351)
# Single-stroke chalk versions of the role insignia, centred on the board.
const CHALK := {
	"swordsman": [[-8,8, -4,4, -3,0, 6,-9, 9,-9, 9,-6, 0,3, -4,4], [-8,0, 0,8]],
	"sweeper": [[-5,9, 2,-7], [-9,-9, 7,-5, 11,-1, 7,5, 0,-1, -9,-4, -9,-9]],
	"defender": [[-9,-8, 9,-8, 7,3, 0,9, -7,3, -9,-8], [0,-5, 0,5]],
	"guard": [[0,9, 0,-9, -4,-4, 4,-4, 0,-9], [-6,0, 6,0], [-9,-5, -8,4], [9,-5, 8,4]],
	"breaker": [[-6,9, 1,-4], [-5,-9, 10,-2, 7,3, -8,-4, -5,-9]],
	"healer": [[-3,-9, 3,-9, 3,-3, 9,-3, 9,3, 3,3, 3,9, -3,9, -3,3, -9,3, -9,-3, -3,-3, -3,-9]],
}
const SHUTTER := preload("res://places/a/shutter.svg")
const DRILL := preload("res://r02/insignia/guild_drill.svg")
const SHOP := preload("res://places/a/workshop.svg")
const GLOW := preload("res://features/room_details/light.svg")
# At 100% the two party rows begin at y=302. Keep the hammer strike at
# y=284.5, with the shop foundation, chimney and light in one world frame.
const ORIGIN := Vector2(922, 174)
const HEARTH := ORIGIN + Vector2(149, 129)
const IRON := Color("#20242b")
const EMBER := Color("#ff9a42")
const ANVIL := Vector2(88, 136)
const Smith := preload("smith.gd")
const STATION := preload("res://places/a/bench.svg")
const DRAWINGS := [preload("res://r02/insignia/plan_escort.svg"),
		preload("res://r02/insignia/plan_mining.svg")]
# Packed leather, narrow at the suspension and rounded over the bottom seam.
static var _bag_shape := PackedVector2Array([Vector2(-9, 9), Vector2(9, 9),
		Vector2(13, 14), Vector2(13, 26), Vector2(10, 31), Vector2(5, 33),
		Vector2(-6, 33), Vector2(-11, 30), Vector2(-13, 25), Vector2(-13, 14)])
static var _bag_face := PackedVector2Array([Vector2(-8, 11), Vector2(2, 11),
		Vector2(6, 17), Vector2(5, 26), Vector2(1, 30), Vector2(-7, 29),
		Vector2(-11, 24), Vector2(-11, 16)])

var workshop := false:
	set(value):
		if workshop != value:
			workshop = value
			queue_redraw()

var infirmary := false:
	set(value):
		if infirmary != value:
			infirmary = value
			queue_redraw()

var _smith: Smith
var _forge := false
var _training := false
var _chalk := ""
var _drill := false
var _time := -1.0
var _sun := 1.0
var _rain := 0.0
var _wind := 0.0
enum Mark { NONE, PASSAGE, PAIR, LEFT, RIGHT, ROOF }
var _mark := Mark.NONE
var _paired := false
var _bench := false
var _chimes := false
var threshold_weight := 0.0:
	set(value):
		var weight := value if _mark != Mark.NONE and visible else 0.0
		if threshold_weight != weight:
			threshold_weight = weight
			queue_redraw()


func _init() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func set_briefing(briefing: Variant) -> void:
	var next := Mark.NONE
	if briefing is Dictionary:
		var left: Variant = briefing.get("left_done")
		var right: Variant = briefing.get("right_done")
		if briefing.get("stage") == "pass":
			next = Mark.PASSAGE
		elif left is bool and right is bool:
			match briefing.get("stage"):
				"promises" when not left and not right:
					next = Mark.PAIR
				"eyes" when left != right:
					next = Mark.LEFT if left else Mark.RIGHT
				"complete" when left and right:
					next = Mark.ROOF
	var lesson: Variant = briefing.get("lesson") if next == Mark.ROOF else null
	var trained: bool = lesson is Dictionary and lesson.get("training") == true
	var paired: bool = trained and lesson.get("watch") == true
	var bench: bool = trained and lesson.get("infirmary") == true
	var chimes := trained and _confirmed_pair(briefing.get("signal"))
	if _mark != next or _paired != paired or _bench != bench or _chimes != chimes:
		_mark = next
		_paired = paired
		_bench = bench
		_chimes = chimes
		queue_redraw()


static func _confirmed_pair(data: Variant) -> bool:
	if not data is Dictionary or data.get("ready") != true:
		return false
	if not data.get("sweep_ids") is Array or not data.get("brace_hit_ids") is Array:
		return false
	for first in data.sweep_ids:
		if first is String and not first.is_empty():
			for second in data.brace_hit_ids:
				if second is String and not second.is_empty() and first != second:
					return true
	return false


func configure(forge: bool, training: bool, drill: bool, founder_role := "") -> void:
	var chalk := founder_role if training and CHALK.has(founder_role) else ""
	if _forge == forge and _training == training and _drill == drill and _chalk == chalk:
		return
	_chalk = chalk
	_forge = forge
	if forge and not _smith:
		_smith = Smith.new()
		_place_smith()
		add_child(_smith)
	if _smith:
		_smith.visible = forge
	_training = training
	_drill = drill
	queue_redraw()


func _place_smith() -> void:
	_smith.position = ORIGIN + ANVIL
	_smith.hearth = HEARTH - _smith.position


func set_environment(seconds: float, sky: Vector3) -> void:
	# Молот получает каждый кадр с общих часов неба. Остальной двор
	# продолжает обновляться с прежней частотой в 30 Гц.
	if _forge:
		var tint := Color("6582a6").lerp(Color.WHITE, sky.x * (1.0 - 0.54 * sky.y))
		_smith.sample(seconds, tint, _bellows_pressure(seconds))
	var sample_time := floorf(seconds * 30.0) / 30.0
	if _time == sample_time and absf(_sun - sky.x) < 0.005 and absf(_rain - sky.y) < 0.005:
		return
	_time = sample_time
	_sun = sky.x
	_rain = sky.y
	_wind = sky.z
	queue_redraw()


func _draw() -> void:
	var day := _sun * (1.0 - 0.54 * _rain)
	var shade := Color("#6582a6").lerp(Color.WHITE, day)
	# Непрозрачная подложка внутри обода. За ободом остаётся мягкая тень SVG.
	draw_set_transform(Vector2(865,438),0,Vector2(1,85.0/206.0))
	draw_circle(Vector2.ZERO,205,Color("b29a7a")*shade,true,-1,true)
	draw_set_transform(Vector2.ZERO)
	draw_texture_rect(PAVING, Rect2(577, 317, 576, 264), false, Color(shade, 0.64))
	draw_set_transform(Vector2(865,438),0,Vector2(1,0.41))
	draw_arc(Vector2.ZERO,162,-1.34,-0.21,32,Color("ffe5a7",day*0.68),2.6,true)
	draw_arc(Vector2.ZERO,162,1.94,2.77,24,Color("362d36",0.48),2.5,true)
	draw_set_transform(Vector2.ZERO)
	_footing(ORIGIN+Vector2(117,151),102,day)
	if infirmary:
		_footing(Vector2(651,266),43,day)
	if _training:
		_footing(TRAINING + Vector2(45,99),35,day)
	if _mark != Mark.NONE:
		_threshold(shade, day)
	if _chimes:
		_gate_chimes(shade)
	_fountain(shade, day)
	if _paired:
		_practice_rack(shade)
	if _bench:
		_bandages(shade)
	_flock(day)
	if infirmary:
		draw_texture_rect(AID, Rect2(603, 180, 98, 98), false, shade)
		_aid_pennant(shade)
		var pulse := 0.63 + 0.07 * sin(3.1 * _time) + 0.04 * sin(7.5 * _time)
		draw_texture_rect(GLOW, Rect2(645, 222, 50, 50), false,
				Color(EMBER, pulse * (1.0 - 0.78 * day)))
	if _training:
		draw_texture_rect(POST, Rect2(TRAINING, Vector2(90, 110)), false, shade)
		if _drill:
			_training_bag(shade)
		if not _chalk.is_empty():
			_founder_board(shade)
	if _drill:
		_standards(shade)
	if _forge:
		_smoke(day)
	draw_set_transform(ORIGIN)
	draw_texture_rect(SHOP, Rect2(0, 0, 240, 180), false, shade)
	if _forge:
		_fire()
	else:
		draw_texture_rect(SHUTTER, Rect2(114, 94, 72, 58), false, shade)
	if workshop:
		_finishing_bench(shade, day)
	_banner(shade)
	draw_set_transform(Vector2.ZERO)
	if _forge:
		_wet_stone(day)


func _aid_pennant(shade: Color) -> void:
	# Continue the tent's ridge pole. Rain weighs down the free end.
	var pin := Vector2(660, 154)
	draw_line(pin, Vector2(660, 187), IRON, 4, true)
	draw_line(pin, Vector2(660, 187), Color("ce945c") * shade, 1.8, true)
	draw_circle(pin, 3.2, Color("f7c770") * shade)
	var top := pin + Vector2(1, 5)
	var hem := top + Vector2(0, 20)
	var cross := Vector2.ZERO
	for i in range(1, 9):
		var t := i / 8.0
		var ripple := sin(3.6 * _time - 5.4 * t)
		var fall := 6.0 * _rain + 3.0 - 4.0 * _wind
		var edge := pin + Vector2(1 + t * (31 + 6 * _wind), 5 + t * (fall + 4 * ripple))
		var lower := edge + Vector2(0, 20 - 18 * t * t)
		if i == 3:
			cross = edge.lerp(lower, 0.5)
		var green := Color("11473f").lerp(Color("53a389"), 0.48 + 0.37 * ripple)
		draw_colored_polygon(PackedVector2Array([top, edge, lower, hem]), green * shade)
		draw_line(top, edge, Color("ffdb91") * shade, 1.6, true)
		draw_line(hem, lower, Color("112930") * shade, 1.8, true)
		top = edge
		hem = lower
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
		draw_line(cross - axis * 5, cross + axis * 5, Color("fff3c9") * shade, 3, true)


func _founder_board(shade: Color) -> void:
	draw_set_transform(TRAINING + Vector2(45, 85))
	var plank := PackedVector2Array([Vector2(-32,-12), Vector2(-30,-14), Vector2(30,-14),
			Vector2(32,-12), Vector2(32,11), Vector2(29,14), Vector2(-30,14), Vector2(-32,12)])
	draw_colored_polygon(Transform2D(0.0, Vector2(0,3)) * plank, Color("17172299"))
	draw_colored_polygon(plank, Color("2c1c21") * shade)
	var light := Color("efb769") * shade
	var oak := Color("a05a32") * shade
	var cut := Color("562e24") * shade
	# Верхняя фаска ловит свет, снизу виден тёмный торец.
	draw_polygon(PackedVector2Array([Vector2(-31,-12), Vector2(-29,-13.5), Vector2(29,-13.5),
			Vector2(31,-12), Vector2(28,-10.5), Vector2(-28,-10.5)]),
			PackedColorArray([oak, light, Color("cd8647") * shade, oak, cut, oak]))
	draw_polygon(PackedVector2Array([Vector2(-31,-12), Vector2(-28,-10), Vector2(-28,10),
			Vector2(-31,12)]), PackedColorArray([light, oak, cut, oak]))
	draw_polygon(PackedVector2Array([Vector2(28,-10), Vector2(31,-12), Vector2(31,11),
			Vector2(28,10)]), PackedColorArray([oak, cut, cut, Color("79402a") * shade]))
	draw_polygon(PackedVector2Array([Vector2(-31,12), Vector2(-28,10), Vector2(28,10),
			Vector2(30,12)]), PackedColorArray([cut, oak, Color("79402a") * shade, cut]))
	draw_polygon(PackedVector2Array([Vector2(-29,-10.8), Vector2(29,-10.8),
			Vector2(29,10.8), Vector2(-29,10.8)]), PackedColorArray([Color("81452c") * shade,
			Color("563024") * shade, Color("382124") * shade, cut]))
	draw_line(Vector2(-28,-12.8), Vector2(7,-12.8), light, 0.9, true)
	draw_line(Vector2(-28,10.8), Vector2(-8,10.8), Color("da9356") * shade, 0.8, true)
	# Волокна древесины остаются по сторонам от мелового знака.
	for side in [-1, 1]:
		var nail := Vector2(25 * side, 0)
		var grain := PackedVector2Array([Vector2(29 * side,-7), Vector2(22 * side,-6),
				Vector2(19 * side,-7), Vector2(14 * side,-6)])
		draw_polyline(grain, Color("341c1d9e") * shade, 1.2, true)
		draw_line(grain[0] + Vector2.DOWN, grain[1] + Vector2.DOWN, oak, 0.8, true)
		draw_polyline(PackedVector2Array([Vector2(28 * side,6), Vector2(22 * side,5),
				Vector2(18 * side,7), Vector2(13 * side,7)]), Color("c5794180") * shade, 1.2, true)
		draw_circle(nail + Vector2(0.6,0.8), 3.2, Color("27171bc0"), true, -1, true)
		draw_circle(nail, 3, IRON, true, -1, true)
		draw_circle(nail, 2.1, oak, true, -1, true)
		draw_circle(nail + Vector2(-0.5,-0.6), 1.4, light, true, -1, true)
		draw_circle(nail + Vector2(-1,-1), 0.65, Color("ffe4a0") * shade, true, -1, true)
	for stroke: Array in CHALK[_chalk]:
		var points := PackedVector2Array()
		for i in range(0, stroke.size(), 2):
			points.append(Vector2(stroke[i], stroke[i+1]))
		draw_polyline(points, Color("fff7d9") * shade.lerp(Color.WHITE, 0.6), 2.4, true)
	draw_set_transform(Vector2.ZERO)


func _footing(at: Vector2, width: float, day: float) -> void:
	# Одна плоскость с фигурами. При пасмурном небе остаётся контактная тень.
	draw_set_transform(at,0,Vector2(width,width*0.22))
	draw_circle(Vector2(-0.31,0.48),1.08,Color("30273a",0.23*day),true,-1,true)
	draw_circle(Vector2.ZERO,1.0,Color("151d2a",0.37),true,-1,true)
	draw_set_transform(Vector2.ZERO)


func _gate_chimes(shade: Color) -> void:
	draw_set_transform(Vector2(921,471))
	draw_line(Vector2(-28,3),Vector2(23,1),Color("14213666"),6,true)
	for x in [-22,22]:
		draw_rect(Rect2(x-4,-67,8,69),IRON)
		draw_rect(Rect2(x-3,-66,4,65),Color("ab673d")*shade)
		draw_rect(Rect2(x-5,-9,10,9),Color("626571")*shade)
	draw_line(Vector2(-30,-63),Vector2(30,-63),IRON,10,true)
	draw_line(Vector2(-29,-65),Vector2(29,-65),Color("d99653")*shade,3,true)
	for i in 2:
		var length := 37 if i == 0 else 25
		var hinge := Vector2(-9+18*i,-60)
		var sway := _wind * 0.045 * sin(_time*(2.1+0.4*i))
		draw_set_transform(Vector2(921,471)+hinge,sway)
		draw_line(Vector2.ZERO,Vector2(0,10),IRON,3,true)
		draw_circle(Vector2(0,8),4,Color("d49854")*shade,false,2,true)
		draw_rect(Rect2(-7,9,14,length+2),IRON)
		draw_rect(Rect2(-6,10,12,length),Color("b06431")*shade)
		draw_rect(Rect2(-4,10,4,length),Color("ffcf74")*shade)
		draw_rect(Rect2(-6,length+5,12,3),Color("ffedac")*shade)
		draw_circle(Vector2(0,16),2,IRON)
	draw_set_transform(Vector2.ZERO)


func _practice_rack(shade: Color) -> void:
	# Два одинаковых деревянных меча по краю круга, вне траектории героя.
	draw_set_transform(Vector2(768,495),-0.09)
	draw_line(Vector2(-35,3),Vector2(22,2),Color("10172999"),8,true)
	for x in [-22,22]:
		draw_line(Vector2(x,1),Vector2(x,-40),IRON,7,true)
		draw_line(Vector2(x-1,0),Vector2(x-1,-40),Color("ba7843")*shade,3,true)
		draw_line(Vector2(x-6,1),Vector2(x+6,1),IRON,5,true)
	for y in [-31,-7]:
		draw_line(Vector2(-27,y),Vector2(27,y),IRON,9,true)
		draw_line(Vector2(-26,y-1),Vector2(26,y-1),Color("875433")*shade,5,true)
	for side in [-1,1]:
		var grip := Vector2(15*side,-45)
		var tip := Vector2(-14*side,-4)
		var cross := Vector2(9,6*side)
		draw_line(grip,tip,IRON,9,true)
		draw_line(grip,tip,Color("d99954")*shade,6,true)
		draw_line(grip,tip,Color("ffe0a2")*shade,2,true)
		draw_line(grip-cross,grip+cross,IRON,7,true)
		draw_line(grip-cross,grip+cross,Color("f7c37a")*shade,3,true)
		draw_line(grip,grip + Vector2(8*side,-12),IRON,5,true)
		draw_circle(grip + Vector2(8*side,-12),3,Color("ffd888")*shade)
	draw_set_transform(Vector2.ZERO)


func _bandages(shade: Color) -> void:
	draw_set_transform(Vector2(994,520),0.11)
	draw_line(Vector2(-49,3),Vector2(33,2),Color("10172999"),9,true)
	for x in [-26,26]:
		draw_line(Vector2(x,2),Vector2(x,-19),IRON,9,true)
		draw_line(Vector2(x-1,1),Vector2(x-1,-16),Color("a87242")*shade,4,true)
	draw_rect(Rect2(-36,-25,72,12),IRON)
	draw_rect(Rect2(-35,-24,70,6),Color("cc8d53")*shade)
	draw_line(Vector2(-36,-24),Vector2(34,-24),Color("ffdaa2")*shade,2)
	var cloth := Color("fbefcb")*shade
	draw_colored_polygon(PackedVector2Array([Vector2(-20,-26),Vector2(-4,-26),
		Vector2(-6,-6),Vector2(-17,-8)]),cloth)
	draw_line(Vector2(-18,-12),Vector2(-6,-10),Color("ac4933")*shade,3,true)
	draw_line(Vector2(-13,-31),Vector2(14,-31),cloth,13,true)
	draw_circle(Vector2(14,-31),7,Color("b8baa9")*shade)
	draw_circle(Vector2(14,-31),3,IRON)
	draw_set_transform(Vector2.ZERO)


func _threshold(shade: Color, day: float) -> void:
	# Низ внешней створки в перспективе мостовой. По направлению шага во двор.
	# При максимальном приближении оставить нижнюю кромку выше ряда y=650.
	draw_set_transform(Vector2(880, 487), 0.16, Vector2(1, 0.66))
	if threshold_weight > 0.01:
		# Wrap the shadow round the board ends and the front sill, below
		# the chalk. Its longest edge stays above the camera controls.
		var hinge := Vector2(-61, 15)
		var lip := Vector2(-25, -20)
		var sill := Vector2(-22, 15)
		var cast := Vector2(-37, 26) * threshold_weight
		var shadow := Color("141924", threshold_weight * (0.18 + 0.44 * day))
		var heel := hinge + cast
		var tip := sill + cast * 0.65
		draw_colored_polygon(PackedVector2Array([lip, hinge, sill, tip, heel, lip + cast * 0.45]), shadow)
		draw_line(heel, tip, Color(shadow, shadow.a * 0.45), 4, true)
	var wood := PackedVector2Array([Vector2(-61,15),Vector2(-25,-20),Vector2(62,-20),Vector2(27,15)])
	draw_colored_polygon(wood, Color("291e1a") * shade)
	draw_line(Vector2(-60,16),Vector2(27,16),Color("161821b8"),5,true)
	for i in 3:
		var a := Vector2(-54 + 11 * i, 9 - 11 * i)
		draw_line(a, a + Vector2(84,0), Color("785139").lerp(Color("ac7748"),i * 0.18) * shade,9,true)
		draw_line(a, a + Vector2(59,0), Color("402d2499"),1,true)
	for x in [-42, 24]:
		var pin := Vector2(x, 12)
		draw_line(pin, pin + Vector2(30,-30), IRON * shade,7,true)
		draw_circle(pin + Vector2(5,-5),2,Color("d6b780") * shade)
		draw_circle(pin + Vector2(24,-24),2,Color("d6b780") * shade)
	var glow := 0.28 + 0.05 * sin(_time * 2.0)
	draw_texture_rect(GLOW, Rect2(-57,-38,114,76),false,Color(EMBER,glow * (1.0 - day)))
	var chalk := Color("bed9ec").lerp(Color("fff9e1"), day)
	if _mark != Mark.PASSAGE:
		_leaf(-1, _mark in [Mark.LEFT, Mark.ROOF], chalk, shade)
		_leaf(1, _mark in [Mark.RIGHT, Mark.ROOF], chalk, shade)
		draw_set_transform(Vector2.ZERO)
		return
	var barb := PackedVector2Array([Vector2(-11,-5),Vector2(-17,10),Vector2(5,9)])
	draw_line(Vector2(18,-15),Vector2(-16,9),chalk,4,true)
	draw_polyline(barb, chalk,4,true)
	draw_line(Vector2(14,-15),Vector2(-6,-2),Color(chalk,0.54),1.4,true)
	draw_set_transform(Vector2.ZERO)


func _leaf(side: int, done: bool, chalk: Color, shade: Color) -> void:
	# Обе линии сходятся на шве. Белила появляются лишь на пройденной стороне.
	var peak := Vector2(4, -15)
	var end := Vector2(side * 28, 1)
	draw_line(end, peak, Color("2c201b"), 6, true)
	draw_line(end, peak, chalk if done else Color("b99362") * shade, 3.5 if done else 1.5, true)
	if done:
		draw_polyline(PackedVector2Array([peak + Vector2(10 * side, 1),peak,
			peak + Vector2(5 * side, 8)]), chalk, 2.5, true)
	var x := 12 * side - 5
	var paper := PackedVector2Array([Vector2(x-7,1),Vector2(x+10,1),
		Vector2(x+6,12),Vector2(x-10,13)])
	draw_colored_polygon(paper, Color("f5d399") * shade)
	draw_polyline(PackedVector2Array([Vector2(x-6,9),Vector2(x-2,4),
		Vector2(x,8),Vector2(x+5,5)]),IRON,1.4,true)


func _flock(day: float) -> void:
	for i in 4:
		var age := fposmod(_time / 27.0 + 0.018 * i, 1.0)
		var flap := sin(9.0 * _time + i * 0.9)
		var at := Vector2(1010.0 - 430.0 * age, 93.0 + 18.0 * sin(TAU * age) + i * 5.0)
		var opacity := day * smoothstep(0.0, 0.16, age) * (1.0 - smoothstep(0.8, 1.0, age))
		var wing := PackedVector2Array([at + Vector2(-7, -4 * flap), at + Vector2(-3, -2),
				at, at + Vector2(3, -1), at + Vector2(6, -3 * flap)])
		draw_polyline(wing, Color(IRON, opacity), 1.4, true)


static func _bellows_pressure(seconds: float) -> float:
	var phase := fposmod(seconds, Smith.CYCLE)
	return smoothstep(3.0, 3.8, phase) * (1.0 - smoothstep(3.8, 4.55, phase))


func _smoke(day: float) -> void:
	var mouth := ORIGIN + Vector2(166, 6)
	var tone := Color("#9eaab6").lerp(Color("#544e49"), day)
	const LIFETIME := 5.2
	for i in 12:
		var age := fposmod(_time / LIFETIME + i / 12.0, 1.0)
		# Sample the stroke that produced this puff, not the current one.
		var draft := _bellows_pressure(_time - age * LIFETIME - 0.45)
		var shift := _wind * 76.0 * age * age + 7.0 * sin(11.0 * age - _time) * age
		var point := mouth + Vector2(shift, -(114.0 + 9.0 * draft - 21.0 * _rain) * age)
		var extent := Vector2(12, 18).lerp(Vector2(51, 37), age)
		var fade := smoothstep(0.0, 0.08, age) * (1.0 - age) * (0.25 + 0.15 * draft)
		draw_texture_rect(GLOW, Rect2(point - extent, extent * 2.0), false, Color(tone, fade))


func firelight() -> float:
	if not _forge:
		return 0.0
	var day := _sun * (1.0 - 0.54 * _rain)
	var pulse := 0.5 + 0.29 * sin(8.0 * _time) + 0.21 * sin(13.0 * _time)
	return 0.66 - 0.35 * day + 0.16 * pulse


func _fire() -> void:
	var center := HEARTH - ORIGIN
	draw_texture_rect(GLOW, Rect2(center - Vector2(65, 50), Vector2(130, 100)),
			false, Color(EMBER, firelight()))
	# После второго удара поддув разжигает угли. Изменение дыма
	# у выходного отверстия трубы видно с задержкой.
	var draft := _bellows_pressure(_time)
	draw_texture_rect(GLOW, Rect2(center - Vector2(26, 28), Vector2(52, 48)),
			false, Color(EMBER, draft * 0.62))


func _banner(shade: Color) -> void:
	draw_line(Vector2(28, 95), Vector2(3, 95), IRON, 2.8)
	var a := Vector2(6, 96)
	var b := Vector2(24, 96)
	var cloth := PackedVector2Array([a, b])
	for i in range(1, 10):
		var t := i / 9.0
		var wave := sin(_time * 3.6 - t * 5.4)
		var left := Vector2(6 + _wind * (9 + 6 * wave) * t, 96 + 42 * t)
		var right := left + Vector2(18, 2 * wave * t)
		var color := Color("#982e29").lerp(Color("#dc6740"), 0.42 + 0.31 * wave)
		draw_colored_polygon(PackedVector2Array([a, b, right, left]), color * shade)
		draw_line(a, left, Color("#efb553") * shade, 1.4)
		draw_line(b, right, Color("#662929") * shade, 1.6)
		if i in [3, 4, 5, 6]:
			var width := 0.34 if i in [4, 5] else 0.17
			draw_line(left.lerp(right, 0.5 - width), left.lerp(right, 0.5 + width),
					Color("#ffd786") * shade, 4.7)
		cloth.insert(0, left)
		cloth.append(right)
		a = left
		b = right
	_cloth_shadow(cloth, Vector2(0, 158))


func _wet_stone(day: float) -> void:
	var center := HEARTH
	var light := (0.32 + 0.68 * _rain) * (1.0 - 0.61 * day)
	for i in 16:
		var t := i / 16.0
		var x := 6.0 * sin(_time * 2.0 + i * 2.9)
		var mid := center + Vector2(x - 44 * t, 41 + 82 * t)
		var width := 9 + 5 * sin(i * 2.1 + _time * 2.7)
		draw_line(mid - Vector2.RIGHT * width, mid + Vector2.RIGHT * width,
				Color(EMBER, light * (1.0 - t) * 0.39), 1.8, true)


func _cloth_shadow(cloth: PackedVector2Array, base: Vector2, pole_height := 0.0) -> void:
	# Same projected sunlight as the residents. The pole foot remains
	# fixed and rain softens the cloth's shadow before nightfall.
	var sun := _sun * (1.0 - 0.74 * _rain)
	if sun <= 0.06:
		return
	var cast := Vector2(lerpf(-0.23, -0.54, sun), 0.29)
	var shade := Color("182133", 0.35 * smoothstep(0.06, 1.0, sun))
	var projected := PackedVector2Array()
	if pole_height > 0.0:
		draw_line(base, base + cast * pole_height, shade, 2.4, true)
	for point: Vector2 in cloth:
		projected.append(Vector2(point.x, base.y) + cast * (base.y - point.y))
	draw_colored_polygon(projected, shade)


func _standards(shade: Color) -> void:
	for i in 2:
		var base := Vector2(801 + 48 * i, 251 + 9 * i)
		var pin := base + Vector2(0, -89)
		var sail := pin + Vector2(2, 6)
		# The gust reaches the second standard later and the lower corner
		# trails the leading one. Leave the badge and hoist anchored.
		var phase := _time * 3.6 - i * 0.8
		var breeze := _wind * (1.0 - 0.4 * _rain)
		var fly := sail + Vector2(31 + breeze * (4 + 3 * sin(phase)), 1.8 * breeze * sin(phase))
		var tail := sail + Vector2(31 + breeze * (6 + 6 * sin(phase - 1.2)), 33 + 5 * breeze * sin(phase - 0.8))
		var cloth := PackedVector2Array([sail, fly, tail, sail + Vector2(16, 29), sail + Vector2(0, 35)])
		_cloth_shadow(cloth, base, base.y - pin.y)
		draw_line(base - Vector2(14, -3), base + Vector2(7, 1), Color(IRON, 0.52), 5, true)
		draw_line(base, pin, IRON, 5, true)
		draw_line(base - Vector2.RIGHT, pin - Vector2.RIGHT, Color("#bd9062") * shade, 2, true)
		draw_circle(pin, 4, Color("#f0c983") * shade)
		var color := Color("#26485a") if i == 0 else Color("#812f27")
		draw_colored_polygon(cloth, color * shade)
		cloth.append(sail)
		draw_polyline(cloth, Color("#d7aa69") * shade, 1.6, true)
		draw_texture_rect(DRILL, Rect2(sail + Vector2(4, 2), Vector2(25, 25)), false, shade)


func _training_bag(shade: Color) -> void:
	# Continue the target crossbar out to a short oak prop.
	var a := TRAINING + Vector2(76, 39)
	var b := TRAINING + Vector2(118, 44)
	var pin := a.lerp(b, 0.5)
	var foot := b + Vector2(1, 36)
	draw_line(foot - Vector2(8, 0), foot + Vector2(4, 1), Color(IRON, 0.65), 5, true)
	draw_line(foot, b, IRON, 7, true)
	draw_line(foot - Vector2.RIGHT, b - Vector2.RIGHT, Color("c58854") * shade, 3, true)
	draw_line(a, b, IRON, 8, true)
	draw_line(a, b, Color("75402b") * shade, 5, true)
	draw_line(a + Vector2.UP * 2, b + Vector2.UP * 2, Color("dc9d56") * shade, 1.6, true)
	draw_line(a + Vector2(6,0), pin + Vector2(-4,1), Color("a86134") * shade, 1.1, true)
	draw_line(pin + Vector2(4,1.5), b + Vector2(-5,1), Color("482321") * shade, 1.2, true)
	var brass := Color("e4a259") * shade
	var glint := Color("ffe1a0") * shade
	for end: Vector2 in [a, b]:
		draw_circle(end, 4.5, IRON, true, -1, true)
		draw_circle(end, 2.7, Color("944b29") * shade, true, -1, true)
		draw_circle(end + Vector2(-0.4,-0.7), 2, brass, true, -1, true)
		draw_circle(end - Vector2.ONE, 1, glint, true, -1, true)
	# Sample the courtyard clock directly. A wet bag moves less in gusts.
	var swing := _wind * (1.0 - 0.4 * _rain) * (0.075 * sin(2.4 * _time) + 0.015 * sin(4.1 * _time))
	var shadow := Vector2(pin.x - 2 - 25 * sin(swing), foot.y)
	draw_set_transform(shadow, 0.12, Vector2(1, 0.27))
	draw_circle(Vector2.ZERO, 15, Color("16182b47"))
	draw_circle(Vector2.ZERO, 10, Color("16182b38"))
	draw_set_transform(pin, swing)
	var fold := Color("3a1c20") * shade
	var russet := Color("8b4028") * shade
	var lit := Color("dc8445") * shade
	var wax := Color("f2bb72") * shade
	for side in [-1, 1]:
		var shoulder := Vector2(8 * side, 12)
		draw_line(Vector2.ZERO, shoulder, IRON, 4, true)
		draw_line(Vector2.ZERO, shoulder, russet, 2.4, true)
		draw_line(Vector2.LEFT, shoulder + Vector2.LEFT, wax, 1, true)
	draw_circle(Vector2.ZERO, 4, IRON, true, -1, true)
	draw_circle(Vector2.ZERO, 2.5, brass, false, 1.6, true)
	draw_arc(Vector2.ZERO, 2.5, -2.9, -1.2, 8, glint, 1, true)

	# Одна выкройка. Свет переходит от выпуклой левой стороны к тёмному шву.
	var umber := Color("62291f") * shade
	draw_polygon(_bag_shape, PackedColorArray([lit, russet, umber, fold, umber, fold,
			umber, russet, Color("bb6131") * shade, Color("efa35c") * shade]))
	draw_polygon(_bag_face, PackedColorArray([Color(lit,0.28), Color(russet,0.5),
			Color(umber,0.38), Color(umber,0.25), Color(fold,0.5), Color(russet,0.4),
			Color(lit,0.65), Color(wax,0.54)]))
	draw_polyline(_bag_shape, Color("311a1feb") * shade, 1.7, true)
	draw_line(_bag_shape[-1], _bag_shape[0], fold, 1.7, true)
	draw_polyline_colors(PackedVector2Array([Vector2(-9,11), Vector2(-12,15), Vector2(-12,24),
			Vector2(-10,28)]), PackedColorArray([lit, wax, lit, russet]), 1.3, true)
	# Подворот горловины и две клёпаные петли на ремнях.
	draw_polygon(PackedVector2Array([Vector2(-9,10), Vector2(9,10), Vector2(11,14),
			Vector2(1,13), Vector2(-11,14)]), PackedColorArray([wax, russet, fold, umber, russet]))
	draw_line(Vector2(-7,10), Vector2(5,10), brass, 1.1, true)
	for side in [-1, 1]:
		var tab := Vector2(8 * side,12)
		var strap := Vector2(5.5 * side,8)
		draw_line(strap, tab + Vector2.DOWN * 3, fold, 4.4, true)
		draw_line(strap, tab + Vector2.DOWN * 2, russet, 2.8, true)
		draw_circle(tab, 1.35, brass, true, -1, true)
		draw_circle(tab - Vector2(0.5,0.5), 0.6, glint, true, -1, true)
	# Стежки следуют округлению бока, нижний кант уходит в тень.
	var seam := PackedVector2Array([Vector2(4,13), Vector2(5,17), Vector2(5.6,21),
			Vector2(5,25), Vector2(3,29)])
	draw_polyline(seam, fold, 1.9, true)
	for i in range(1,4):
		var stitch := seam[i]
		draw_line(stitch + Vector2(-1.7,0.8), stitch + Vector2(1.7,-0.5), wax, 1.15, true)
	var welt := PackedVector2Array([Vector2(-12,25), Vector2(-7,28), Vector2(2,29),
			Vector2(8,28.5), Vector2(12,26)])
	draw_polyline(welt, fold, 2.8, true)
	draw_polyline_colors(welt, PackedColorArray([lit, brass, russet, umber, fold]), 1.2, true)
	draw_line(Vector2(-6,31), Vector2(1,31.8), russet, 1, true)
	draw_set_transform(Vector2.ZERO)


func _finishing_bench(shade: Color, day: float) -> void:
	# Two sealed drawings stay pinned. Only the flywheel and its rod move.
	draw_texture_rect(STATION, Rect2(212, 125, 56, 70), false, shade)
	var paper_light := Color("ffe1bb") * shade
	for index in 2:
		var paper := Rect2(218 + 22 * index, 131, 21, 21)
		draw_texture_rect(DRAWINGS[index], paper, false, paper_light)
	var hub := Vector2(247, 171)
	var phase := _time * TAU / 2.4
	var edge := Vector2.from_angle(phase)
	var bolt := hub + edge * 8
	draw_circle(hub, 16, IRON)
	draw_arc(hub, 13, 0, TAU, 28, Color("#b38a58") * shade, 4, true)
	for spoke in 3:
		var arm := edge.rotated(PI / 3 * spoke) * 12
		draw_line(hub - arm, hub + arm, Color("#a7794f") * shade, 2, true)
	draw_circle(hub, 4, IRON)
	var slide := Vector2(219 + 3 * edge.x, 170)
	draw_line(slide, bolt, IRON, 5, true)
	draw_line(slide, bolt, Color("#bbc6b8") * shade, 2, true)
	draw_circle(bolt, 2.8, EMBER)
	var lamp := Color(EMBER, (1.0 - day) * (0.54 + 0.06 * sin(phase)))
	draw_texture_rect(GLOW, Rect2(214, 118, 52, 48), false, lamp)


func _fountain(shade: Color, day: float) -> void:
	draw_set_transform(Vector2(613, 477))
	draw_texture_rect(BASIN, Rect2(0, 0, 144, 120), false, shade)
	# Gravity bends the stream into the same spot as the expanding wave.
	# Rain cools the stone and brings up the reflected sky.
	var mouth := Vector2(55, 39)
	var drift := 1.6 * _wind * sin(_time * 1.85)
	var foam := Color("#9fcfee").lerp(Color("#fffbd7"), day)
	var arc := PackedVector2Array()
	for i in 9:
		var t := i / 8.0
		arc.append(mouth + Vector2(23.0 * t + drift * t * t, 34.0 * t * t - 7.0 * t))
	draw_polyline(arc, Color("#193841"), 5.2, true)
	draw_polyline(arc, Color("#68b6b7") * shade, 3.6, true)
	var segment := int(_time * 15.0) % 8
	draw_line(arc[segment], arc[segment + 1], foam, 2.2, true)
	var pool := arc[8]
	draw_set_transform(pool, 0, Vector2(1.0, 0.34))
	for i in 2:
		var age := fposmod(_time * 0.94 + i * 0.5, 1.0)
		draw_arc(Vector2.ZERO, 3.0 + 26 * age, -0.46 + i, 4.1 + i, 21,
				Color(foam, 0.9 * (1.0 - age)), 2.8, true)
	draw_set_transform(Vector2.ZERO)
	if _rain > 0.0:
		for i in 4:
			var age := fposmod(_time * 1.2 + i * 0.63, 1.0)
			var at := Vector2(693 + i * 94, 420 + 46 * (i % 3))
			draw_set_transform(at, 0, Vector2(1.0, 0.38))
			draw_arc(Vector2.ZERO, 2 + 12 * age, 0.1, 5.7, 16,
					Color(foam, (1.0 - age) * 0.52 * _rain), 2.5, true)
		draw_set_transform(Vector2.ZERO)
