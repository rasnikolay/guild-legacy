extends RefCounted

const Yard := preload("res://places/a/yard.gd")
const ATLAS := preload("sill.svg")
const ANCHOR := Vector2(880, 487)
const SCALE := Vector2(1, 0.66)
const TURN := 0.16

# В SVG на одну единицу приходится четыре пикселя. Верхняя полоса целиком
# отведена под дерево, ниже идут две пары рисунков с общей точкой привязки.
const BOARD := Rect2(-72, -26, 144, 52)
const SIGN := Rect2(-36, -20, 72, 40)
const LEAVES := Vector2(0, 52)
const PASSAGE := Vector2(72, 52)
const LEFT := Vector2(0, 92)
const RIGHT := Vector2(72, 92)
const SIGNS := {
	Yard.Mark.PASSAGE: [PASSAGE],
	Yard.Mark.PAIR: [LEAVES],
	Yard.Mark.LEFT: [LEAVES, LEFT],
	Yard.Mark.RIGHT: [LEAVES, RIGHT],
	Yard.Mark.ROOF: [LEAVES, LEFT, RIGHT],
}


static func paint(canvas: Node2D, shade: Color, day: float, mark: int, weight: float) -> void:
	if not SIGNS.has(mark): return
	canvas.draw_set_transform(ANCHOR, TURN, SCALE)
	if weight > 0.01:
		_shadow(canvas, day, weight)
	_layer(canvas, BOARD, Vector2.ZERO, shade)
	if day < 1.0:
		# То же отражение от огня и те же часы, что у прежней створки.
		var seconds := (canvas as Yard)._time if canvas is Yard else 0.0
		var glow := 0.28 + 0.05 * sin(seconds * 2.0)
		canvas.draw_texture_rect(Yard.GLOW, Rect2(-57, -38, 114, 76), false,
				Color(Yard.EMBER, glow * (1.0 - day)))
	var chalk := Color("bed9ec").lerp(Color("fff9e1"), day)
	var paper := shade.lerp(Color.WHITE, 0.18 * (1.0 - day))
	for source: Vector2 in SIGNS[mark]:
		_layer(canvas, SIGN, source, paper if source == LEAVES else chalk)
	canvas.draw_set_transform(Vector2.ZERO)


static func _layer(canvas: Node2D, dest: Rect2, source: Vector2, tint: Color) -> void:
	canvas.draw_texture_rect_region(ATLAS, dest, Rect2(source * 4, dest.size * 4), tint)


static func _shadow(canvas: Node2D, day: float, weight: float) -> void:
	# След шага огибает левый торец и переднюю грань, не закрывая мел.
	var hinge := Vector2(-61, 15)
	var lip := Vector2(-25, -20)
	var sill := Vector2(-22, 15)
	var cast := Vector2(-37, 26) * weight
	var shadow := Color("141924", weight * (0.18 + 0.44 * day))
	var heel := hinge + cast
	var tip := sill + cast * 0.65
	canvas.draw_colored_polygon(PackedVector2Array([lip, hinge, sill, tip, heel, lip + cast * 0.45]), shadow)
	canvas.draw_line(heel, tip, Color(shadow, shadow.a * 0.45), 4, true)
