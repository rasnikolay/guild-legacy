extends Control

# Примерка занимает тот же прямоугольник, что Field/Frame. Этот слой
# принадлежит экрану сравнения и не читает состояние настоящего боя.
const Ledger := preload("res://r02/insignia/ledger.gd")
const BRASS := Color("bd874b")
const HALF_SPAN := 72.0

var _tab := -1
var _center := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	position = Vector2(0, 80)
	size = Vector2(1280, 540)
	hide()


func present(tab_index: int, tab_center_x: float) -> void:
	if tab_index not in [0, 1] or not is_finite(tab_center_x) or (
			tab_center_x < HALF_SPAN or tab_center_x > size.x - HALF_SPAN):
		_tab = -1
		hide()
		return
	_tab = tab_index
	_center = tab_center_x
	show()
	queue_redraw()


func _draw() -> void:
	if _tab < 0:
		return
	# Разомкнутый край повторяет знак прогноза на карте.
	for x in [0, 1]:
		for y in [0, 1]:
			var corner := Vector2(x, y)
			draw_set_transform(size * corner, 0.0, Vector2.ONE - corner * 2.0)
			_corner()
	draw_set_transform(Vector2(_center, 0))
	_tab_edge()
	draw_set_transform(Vector2.ZERO)


func _tab_edge() -> void:
	# Под светлым потолком зала насечки читаются по тёмной подложке.
	# Они привязаны к выбранной вкладке, а не к фокусу или ходу времени.
	var end := HALF_SPAN
	var neck := 12.0 + _tab * 9.0
	for side: float in [-1.0, 1.0]:
		var strip := PackedVector2Array([Vector2(side * end, 0), Vector2(side * neck, 0),
				Vector2(side * neck, 6), Vector2(side * (end - 8), 6)])
		draw_colored_polygon(strip, Ledger.INK)
		draw_line(Vector2(side * (neck + 2), 3), Vector2(side * (end - 9), 3), BRASS, 2)
		draw_line(Vector2(side * (neck + 2), 3), Vector2(side * (neck + 14), 3), Ledger.LIGHT, 2)
	draw_rect(Rect2(-neck, 0, 2 * neck, 8), Ledger.INK)
	for i in range(_tab + 1):
		var center := (i - _tab * 0.5) * 18.0
		draw_colored_polygon(PackedVector2Array([Vector2(center - 7, 0),
				Vector2(center + 7, 0), Vector2(center, 7)]), Ledger.LIGHT)


func _corner() -> void:
	var rim := PackedVector2Array([Vector2(64, 4), Vector2(4, 4), Vector2(4, 40)])
	draw_polyline(rim, Ledger.INK, 8)
	draw_polyline(rim, BRASS, 4)
	draw_polyline(rim, Ledger.LIGHT, 2)
