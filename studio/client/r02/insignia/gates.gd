extends Control

# Карта передаёт текущую главу только после сверки доступных путей.
const Interface := preload("res://r02/insignia/interface.gd")
const QUESTIONS := {
	"vaults": "Как проложить дорогу домой?",
	"pass": "А как увидеть её с той стороны?",
	"promises": "Как мне идти по обеим дорогам сразу?",
	"eyes": "А если меня не будет у ворот?",
}
const INK := Color("0a1922")
const METAL := Color("dcb36e")
const CHALK := Color("fff7dc")
var _question := Label.new()
var _stage := ""
var _left_done := false
var _right_done := false


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(384,340)
	clip_contents = true
	_question.position = Vector2(18,248)
	_question.size = Vector2(348,80)
	_question.mouse_filter = MOUSE_FILTER_IGNORE
	_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_question.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Interface.label(_question, "body")
	add_child(_question)
	hide()


func present(briefing: Dictionary) -> void:
	var stage: Variant = briefing.get("stage")
	var left: Variant = briefing.get("left_done")
	var right: Variant = briefing.get("right_done")
	var valid := stage is String and QUESTIONS.has(stage) and left is bool and right is bool
	if valid:
		valid = left != right if stage == "eyes" else not left and not right
	_stage = stage if valid else ""
	_left_done = valid and left
	_right_done = valid and right
	_question.text = QUESTIONS.get(_stage, "")
	accessibility_name = _question.text
	if _stage == "eyes":
		accessibility_name += " Левый путь пройден." if _left_done else " Правый путь пройден."
	visible = valid
	queue_redraw()


func _draw() -> void:
	if _stage.is_empty():
		return
	draw_set_transform(Vector2(192,0))
	_sky()
	_arch()
	_floor()
	_signs()
	draw_set_transform(Vector2.ZERO)


func _sky() -> void:
	# Лунная кромка над тёплым горизонтом, два плана дальних склонов.
	draw_polygon(PackedVector2Array([Vector2(-186,10),Vector2(186,10),Vector2(186,194),Vector2(-186,194)]),
		PackedColorArray([Color("102535"),Color("23394a"),Color("db9967"),Color("8daaaa")]))
	draw_circle(Vector2(105,65),36,Color("f7c78820"))
	draw_circle(Vector2(105,65),23,Color("ffdda5"))
	draw_colored_polygon(PackedVector2Array([Vector2(-186,104),Vector2(-151,71),Vector2(-145,74),
		Vector2(-121,49),Vector2(-74,95),Vector2(86,102),Vector2(121,76),Vector2(132,82),
		Vector2(163,58),Vector2(186,69),Vector2(186,181),Vector2(-186,181)]),Color("405563"))
	for side in [-1,1]:
		var edge: int = side * 186
		draw_colored_polygon(PackedVector2Array([Vector2(edge,100),Vector2(side*134,123),
			Vector2(side*100,118),Vector2(side*70,181),Vector2(edge,181)]),Color("182f38"))
		_silhouette(side)
		draw_line(Vector2(edge,10),Vector2(side*116,10),METAL,1,true)


func _silhouette(side: int) -> void:
	# Вид из-за створок продолжается к соседним панорамам.
	if _stage in ["promises","eyes"] and side > 0:
		for i in 4:
			var start := Vector2(112 + 8*i, 146 + i*9)
			draw_line(start,start + Vector2(69 - i*9,0),Color("7297a5"),2,true)
		draw_line(Vector2(111,132),Vector2(186,119),INK,6,true)
		for x in [125,166]:
			draw_line(Vector2(x,111),Vector2(x,155),INK,5,true)
			draw_line(Vector2(x-3,111),Vector2(x+3,111),METAL,2,true)
	else:
		for i in 3:
			var x := side*(118 + 25*i)
			var h := 102 - 13*i + 23*(i%2)
			for j in 3:
				var half := 10 + 5*j
				var y := h + 18*j
				draw_colored_polygon(PackedVector2Array([Vector2(x,y),Vector2(x-half,y+39),
					Vector2(x+half,y+39)]),INK)


func _arch() -> void:
	var crown := Vector2(0,122)
	draw_circle(crown,106,INK)
	draw_rect(Rect2(-106,122,212,61),INK)
	draw_circle(crown,78,Color("523a33"))
	draw_rect(Rect2(-78,122,156,61),Color("523a33"))
	draw_arc(crown,92,PI,TAU,48,Color("47606b"),23,true)
	draw_arc(crown,104,PI,TAU,48,Color("96aeb1"),2,true)
	draw_arc(crown,79,PI,TAU,48,METAL,2,true)
	for i in range(1,14):
		var ray := Vector2.from_angle(PI + PI * i / 14.0)
		draw_line(crown + ray*81,crown + ray*103,INK,2,true)
	for side in [-1,1]:
		var pillar: int = side * 92
		draw_rect(Rect2(pillar-11,122,22,59),Color("364d57"))
		draw_line(Vector2(side*80,122),Vector2(side*80,181),METAL,2,true)
		for y in [119,145,170]:
			draw_rect(Rect2(pillar-15,y,30,8),INK)
			draw_rect(Rect2(pillar-14,y,28,5),Color("72888a"))
		for j in 5:
			var x: int = side * (7+15*j)
			var top := 122.0 - sqrt(76.0*76.0 - x*x)
			draw_line(Vector2(x,top),Vector2(x,181),Color("714733") if j%2 else Color("86573b"),13)
			draw_line(Vector2(x-5,top+3),Vector2(x-5,177),Color("c48650"),1)
		for y in [110,164]:
			draw_rect(Rect2(-78 if side < 0 else 8,y,70,7),INK)
			for offset in [16,65]:
				draw_circle(Vector2(offset*side,y+3),2,METAL)
		_lantern(Vector2(pillar,132))
	draw_line(Vector2(0,45),Vector2(0,181),INK,4)
	draw_colored_polygon(PackedVector2Array([Vector2(-14,17),Vector2(14,17),Vector2(8,45),
		Vector2(0,52),Vector2(-8,45)]),METAL)
	draw_line(Vector2(-6,35),Vector2(0,26),INK,3,true)
	draw_line(Vector2(0,26),Vector2(6,35),INK,3,true)


func _lantern(at: Vector2) -> void:
	draw_circle(at,24,Color("ff99331a"))
	draw_circle(at,15,Color("ffb74835"))
	draw_rect(Rect2(at-Vector2(7,11),Vector2(14,22)),INK)
	draw_rect(Rect2(at-Vector2(5,8),Vector2(10,16)),Color("ec8938"))
	draw_rect(Rect2(at-Vector2(3,5),Vector2(6,12)),Color("ffefac"))
	draw_line(at-Vector2(9,10),at+Vector2(9,-10),METAL,2,true)


func _floor() -> void:
	draw_rect(Rect2(-186,181,372,153),INK)
	for i in 3:
		var w := 110 + 9*i
		draw_rect(Rect2(-w,181+8*i,w*2,5),Color("53666b").lerp(INK,i*0.26))
	draw_line(Vector2(-154,246),Vector2(154,246),Color("8e7858"),1,true)
	draw_colored_polygon(PackedVector2Array([Vector2(0,241),Vector2(7,246),Vector2(0,251),Vector2(-7,246)]),METAL)


func _signs() -> void:
	draw_line(Vector2(-62,181),Vector2(62,181),CHALK,3,true)
	if _stage == "pass":
		draw_line(Vector2(3,76),Vector2(0,175),CHALK,4,true)
		draw_polyline(PackedVector2Array([Vector2(-14,157),Vector2(0,176),Vector2(12,155)]),CHALK,4,true)
	elif _stage in ["promises","eyes"]:
		_side(-1,_left_done)
		_side(1,_right_done)


func _side(side: int, done: bool) -> void:
	var road := PackedVector2Array([Vector2(181*side,220),Vector2(134*side,221),
		Vector2(89*side,209),Vector2(51*side,182),Vector2(62*side,102),Vector2(0,61)])
	draw_polyline(road,INK,8,true)
	draw_polyline(road,CHALK if done else METAL,4 if done else 1.5,true)
	if done:
		draw_polyline(PackedVector2Array([Vector2(19*side,62),Vector2(0,61),Vector2(9*side,80)]),CHALK,4,true)
	# Та же подпись на обоих листках. Печать только на пройденной стороне.
	var pin := Vector2(28*side,112)
	draw_set_transform(Vector2(192,0) + pin, -0.07*side)
	draw_rect(Rect2(-16,-1,37,44),Color("1e1116a6"))
	draw_colored_polygon(PackedVector2Array([Vector2(-18,-4),Vector2(18,-4),Vector2(18,34),
		Vector2(10,40),Vector2(6,38),Vector2(-18,40)]),Color("efcf8e"))
	draw_circle(Vector2.ZERO,3,INK)
	draw_line(Vector2(-12,10),Vector2(12,10),Color("835331"),2,true)
	draw_line(Vector2(-12,15),Vector2(5,15),Color("835331"),2,true)
	draw_polyline(PackedVector2Array([Vector2(-13,30),Vector2(-5,21),Vector2(-7,29),
		Vector2(1,24),Vector2(-1,28),Vector2(12,23)]),INK,1.6,true)
	if done:
		draw_circle(Vector2(8,36),10,Color("8d3824"))
		draw_polyline(PackedVector2Array([Vector2(3,36),Vector2(7,40),Vector2(14,32)]),CHALK,2,true)
	draw_set_transform(Vector2(192,0))
