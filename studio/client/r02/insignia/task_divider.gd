extends Control

# The host owns the labels, button state and keyboard focus. Only the two
# 8 px gutters and the clear band between the text blocks take ink.
const Ledger := preload("res://r02/insignia/ledger.gd")
const BRASS := Color("bd874b")
const STEEL := Color("79949f")
const EDGE := 6.0
const SPLIT := 176.0

var _selected := false
var _front := false
var _back := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	position = Vector2(14, 14)
	size = Vector2(348, 352)


func present(opening: Dictionary, selected: bool) -> void:
	# TaskOpening already validates the formation and returns integer totals.
	# The first contact may cover only part of the room's opening threats.
	var known: bool = opening.get("room") == 1 and opening.get("front") is int and opening.get("back") is int
	_front = known and opening.front > 0
	_back = known and opening.back > 0
	_selected = selected
	queue_redraw()


func _draw() -> void:
	# Match the formation on the map: rear on the left, front on the right.
	# Heavy has no row of its own. Leave it to the host's explicit text.
	if _back:
		_hook(-EDGE)
	if _front:
		_point(size.x + EDGE)
	var center := size.x * 0.5
	var metal := Ledger.LIGHT if _selected else BRASS
	# Cold upper bevel, warm lower bevel. The open ends under the payout
	# heading are conditional in both columns, even on the selected side.
	draw_rect(Rect2(0, SPLIT - 2, size.x, 5), Ledger.INK)
	draw_rect(Rect2(0, SPLIT - 1, size.x, 1), STEEL)
	draw_rect(Rect2(0, SPLIT + 1, size.x, 1), metal)
	for side: float in [-1.0, 1.0]:
		var x := center + side * (center + EDGE)
		for y in [SPLIT + 12, SPLIT + 24, SPLIT + 36]:
			draw_rect(Rect2(x - 2, y, 4, 8), Ledger.INK)
			draw_rect(Rect2(x - 1, y + 1, 2, 6), BRASS)
		if _selected:
			# A broad shoulder follows the choice, independent of focus tint.
			draw_set_transform(Vector2(center, SPLIT), 0, Vector2(side, 1))
			var shoulder := PackedVector2Array([Vector2(0, -3), Vector2(36, -3),
					Vector2(29, 0), Vector2(36, 3), Vector2(0, 3)])
			draw_colored_polygon(shoulder, metal)
			draw_line(Vector2(5, 0), Vector2(25, 0), Ledger.INK, 2)
			draw_set_transform(Vector2.ZERO)


# Fixed silhouettes, never a count of heroes hit or remaining health.
func _point(x: float) -> void:
	var y := SPLIT - 36
	draw_rect(Rect2(x - 2, y - 22, 4, 46), Ledger.INK)
	draw_rect(Rect2(x - 1, y - 21, 2, 43), Ledger.LIGHT)
	var tip := PackedVector2Array([Vector2(x, y - 12), Vector2(x + 4, y),
			Vector2(x, y + 12), Vector2(x - 4, y)])
	draw_colored_polygon(tip, Ledger.LIGHT)
	draw_line(Vector2(x, y - 5), Vector2(x, y + 5), Ledger.INK, 2)


func _hook(x: float) -> void:
	var y := SPLIT - 36
	var bend := PackedVector2Array([Vector2(x + 2, y - 22), Vector2(x + 2, y - 12),
			Vector2(x - 2, y - 5), Vector2(x - 2, y + 14),
			Vector2(x + 2, y + 14), Vector2(x + 2, y + 5)])
	draw_polyline(bend, Ledger.INK, 4)
	draw_polyline(bend, Ledger.ICE, 2)
