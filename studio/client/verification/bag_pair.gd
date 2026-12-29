extends SceneTree

const Pair := preload("res://r02/bag/pair.gd")
const WORN := {"slot":1, "shape":"h", "name":"Надетый нагрудник", "short":"Нагрудник",
		"rank":"+0", "quality":"Обычный", "color":"#c6cfd3", "owner":"Герой"}
const STOCK := {"slot":1, "shape":"i", "name":"Выбранный доспех", "short":"Доспех",
		"rank":"+2", "quality":"Редкий", "color":"#96caff", "owner":""}
var errors := preload("res://verification/desktop_entry.gd").Errors.new()
var pair := Pair.new()


class Illustrations extends Pair.Art:
	var calls := []

	func showpiece(at: Vector2, slot: int, item: Dictionary, radius: float) -> void:
		calls.append([slot, item])
		super(at, slot, item, radius)


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _expect(condition: bool, clue: String) -> void:
	if not condition: push_error("Карточки сумки · " + clue)


func _run() -> void:
	var art := Illustrations.new(pair)
	pair._art = art
	pair.theme = Pair.UI.theme_for()
	root.add_child(pair)
	await _resize()
	for width in [1280, 740]:
		root.size = Vector2i(width, 720)
		root.content_scale_size = root.size
		for zoom in [1.0, 1.25]:
			root.content_scale_factor = zoom
			pair.size = Vector2(582, 226) if width == 1280 else Vector2(330, 174)
			pair.present(WORN, STOCK, "Герой")
			await process_frame
			_comparison()
			_layout()
			for height in [pair.size.y, 126]:
				pair.size.y = height
				art.calls.clear()
				_vacant()
				await process_frame
				_expect(art.calls.slice(-2) == [[STOCK.slot, {}], [STOCK.slot, STOCK]],
						"Свободное место должно показывать силуэт той же ячейки")
				_layout()
				_single()
				await process_frame
				_layout()
				_long_names()
				await process_frame
				_layout()
				pair.present(WORN, STOCK, "Герой")
				await process_frame
				_expect(not pair.get_node("Owner").visible, "При сравнении прежний владелец должен исчезнуть")
				_layout()
			_reset()
			if errors.failed:
				quit(1)
				return
	pair.queue_free()
	await process_frame
	print("GL_BAG_PAIR_OK")
	quit(0)


func _resize() -> void:
	pair.size = Vector2(582, 226)
	pair.present(WORN, STOCK, "Герой")
	await process_frame
	var heading := pair.get_node("BagTitle") as Label
	var original := heading.get_theme_font_size("font_size")
	root.content_scale_factor = 1.25
	await process_frame
	_expect(heading.get_theme_font_size("font_size") > original,
			"Подписи должны реагировать на смену масштаба без повторного выбора")
	pair.size = Vector2(330, 126)
	await process_frame
	_layout()


func _comparison() -> void:
	_expect(pair.visible and pair._plates.size() == 2 and not pair._plates[0].intersects(pair._plates[1])
			and pair.get_node("WornTitle").text == "Надето" and pair.get_node("BagTitle").text == "В сумке"
			and pair.get_node("WornName").text == "Нагрудник +0" and pair.get_node("BagName").text == "Доспех +2"
			and pair.get_node("WornQuality").text == WORN.quality and pair.get_node("BagQuality").text == STOCK.quality
			and pair.get_node("BagName").get_theme_color("font_color") == Color(STOCK.color),
			"Подписи, ранг и цвет должны соответствовать стороне сравнения")


func _layout() -> void:
	var bounds := Rect2(Vector2.ZERO, pair.size)
	var used: Array[Rect2] = []
	for i in pair._plates.size():
		var tile := pair._sockets[i]
		_expect(bounds.encloses(pair._plates[i]) and pair._plates[i].encloses(tile)
				and tile.size.x == tile.size.y and tile.size.x >= 48, "Рисунок должен помещаться на карточке")
		used.append(tile)
	for label: Label in pair.get_children():
		if not label.visible: continue
		var box := label.get_rect()
		var side := 0 if label.name.begins_with("Worn") else pair._plates.size() - 1
		_expect(pair._plates[side].encloses(box), "%s выходит за рамку %s" % [label.name, pair.size])
		for other in used:
			_expect(not box.intersects(other), "%s пересекает соседний элемент %s %s" % [label.name, box, other])
		used.append(box)
		var px := label.get_theme_font_size("font_size")
		var font := label.get_theme_font("font")
		_expect(px >= 15 and font.get_height(px) <= box.size.y, "Строка должна быть читаемой · " + label.name)
		if label.name != &"Owner":
			_expect(font.get_string_size(label.text, 0, -1, px).x <= box.size.x, "Подпись не должна обрезаться · " + label.name)
		if pair._plates.size() == 2:
			_expect(label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and
					box.get_center().x == pair._plates[side].get_center().x, "Подпись должна быть по центру")
		_expect(label.mouse_filter == Control.MOUSE_FILTER_IGNORE and label.focus_mode == Control.FOCUS_NONE,
				"Подписи не должны перехватывать ввод")
	_expect(pair.mouse_filter == Control.MOUSE_FILTER_IGNORE and pair.focus_mode == Control.FOCUS_NONE,
			"Карточки не должны перехватывать ввод")


func _vacant() -> void:
	pair.present({}, STOCK, "Герой")
	_expect(pair._items.size() == 2 and pair._items[0].is_empty() and pair.get_node("WornName").text == "Свободно"
			and not pair.get_node("WornQuality").visible, "На свободном месте не должно быть прежней редкости")


func _single() -> void:
	var ring := STOCK.merged({"slot":12, "ring_comparisons":[{"slot":12}, {"slot":13}]}, true)
	for item: Dictionary in [ring, STOCK, WORN]:
		pair.present(WORN, item, "" if item == STOCK else "Герой")
		_expect(pair._plates.size() == 1 and not pair.get_node("WornName").visible
				and not pair.get_node("BagTitle").visible and pair._sockets[0].end.x < pair.get_node("BagName").position.x,
				"Для двух мест, без героя и для надетой вещи нужна одна карточка")
		_layout()
	_expect(pair.get_node("Owner").visible and pair.get_node("Owner").text == WORN.owner,
			"На надетой вещи нужно показать владельца")


func _long_names() -> void:
	var item := WORN.merged({"short":"", "name":"Длинное название ".repeat(9), "owner":"Полное имя ".repeat(9)}, true)
	pair.present(item, STOCK, "Герой")
	var worn: Label = pair.get_node("WornName")
	_expect(worn.text.ends_with("… +0") and item.name in worn.accessibility_name,
			"Длинное имя надетой вещи должно сокращаться до ранга")
	_layout()
	pair.present({}, item, "Герой")
	var title: Label = pair.get_node("BagName")
	var width := title.get_theme_font("font").get_string_size(title.text, 0, -1, title.get_theme_font_size("font_size")).x
	_expect(title.text.ends_with("… +0") and width <= title.size.x and item.name in title.accessibility_name
			and pair.get_node("Owner").accessibility_name == item.owner,
			"Ранг должен остаться видимым, а полные имена доступными для чтения")


func _reset() -> void:
	pair.clear()
	_expect(not pair.visible and pair._items.is_empty() and pair._plates.is_empty() and pair.accessibility_name.is_empty(),
			"После сброса карточки должны исчезнуть")
