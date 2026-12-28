extends Node2D

# One lane per provider, independent of event ordering and formation slot.
# A bud names the locked recipient. Only a heal packet opens a green leaf.
const Company := preload("res://r02/insignia/company.gd")
const FRONT := [Vector2(-56, -72), Vector2(24, -72), Vector2(56, -72)]
const REAR := [Vector2(-88, -72), Vector2(-56, -72), Vector2(-24, -72)]
const INK := Color("#0e2029")
const HERB := Color("#a0ffbd")
const LINEN := Color("#edcd90")


var providers: Array[int] = []
var rear_row := false


func _draw() -> void:
	for provider in providers:
		prepare(self, provider, rear_row)


static func prepare(canvas: Node2D, provider: int, rear: bool) -> void:
	var at: Vector2 = (REAR if rear else FRONT)[provider]
	Company.stamp(canvas, at, provider, 8)
	var tip := at + Vector2(0, 13)
	canvas.draw_line(at + Vector2(-5, 6), tip, INK, 5, true)
	canvas.draw_line(at + Vector2(5, 6), tip, INK, 5, true)
	canvas.draw_polyline(PackedVector2Array([at + Vector2(-5, 6), tip,
			at + Vector2(5, 6)]), LINEN, 2.4, true)


static func _offset(provider: int, rear: bool, life: float) -> Vector2:
	return (REAR if rear else FRONT)[provider] + Vector2.UP * roundf(4 * life)


# Draw one fork behind the fighters, ending under their individual receipts.
# Its first sample survives a packet crossing the contact at x4.
static func link(canvas: Node2D, source: Vector2, provider: int,
		first: Vector2, first_rear: bool, second: Vector2, second_rear: bool, life: float) -> void:
	if life >= 0.8:
		return
	var alpha := 1.0 - smoothstep(0.35, 0.8, life)
	var root := source + Vector2(-52, -34)
	var a := first + _offset(provider, first_rear, life)
	var b := second + _offset(provider, second_rear, life)
	var points := PackedVector2Array([a, a.lerp(root, 0.4) + Vector2(-12, 0),
			root, b.lerp(root, 0.4) + Vector2(12, 0), b])
	canvas.draw_polyline(points, Color(INK, 0.7 * alpha), 4, true)
	canvas.draw_polyline(points, Color(HERB, 0.85 * alpha), 2, true)
	if alpha > 0.3:
		Company.stamp(canvas, root, provider, 9)


static func restore(canvas: Node2D, provider: int, rear: bool, amount: int, life: float) -> void:
	if amount <= 0:
		return
	var alpha := 1.0 - smoothstep(0.55, 1.0, life)
	var at := _offset(provider, rear, life)
	var tile := Rect2(at - Vector2(15, 10), Vector2(30, 20))
	canvas.draw_rect(tile, Color(INK, alpha))
	var tint: Color = Company.TONES[provider]
	canvas.draw_line(tile.position, tile.position + Vector2(30, 0), Color(tint, alpha), 2)
	canvas.draw_string(ThemeDB.fallback_font, at + Vector2(-15, 6), "+" + str(amount),
			HORIZONTAL_ALIGNMENT_CENTER, 30, 16, Color(HERB, alpha))
	# Short leaves below the value. No damage trail, shield flare or recoil.
	for side: float in [-1, 1]:
		var root := at + Vector2(0, 15)
		var tip := root + Vector2((7 + 7 * life) * side, -5)
		canvas.draw_colored_polygon(PackedVector2Array([root, tip, tip + Vector2(-4 * side, 5)]),
				Color(HERB, alpha))
