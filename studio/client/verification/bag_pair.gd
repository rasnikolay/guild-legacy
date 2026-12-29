extends SceneTree

const Pair := preload("res://r02/bag/pair.gd")
const WORN := {"slot":1, "shape":"h", "name":"Надетый нагрудник", "short":"Нагрудник",
		"rank":"+0", "quality":"Обычный", "color":"#c6cfd3", "owner":"Герой", "stat":"Здоровье +21"}
const STOCK := {"slot":1, "shape":"i", "name":"Выбранный доспех", "short":"Доспех",
		"rank":"+2", "quality":"Редкий", "color":"#96caff", "owner":"", "stat":"Здоровье +24"}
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
			pair.size = Vector2(582, 240) if width == 1280 else Vector2(330, 202)
			pair.present(WORN, STOCK, "Герой")
			await process_frame
			_comparison()
			_layout()
			_stats()
			for height in [pair.size.y, 260 if width == 1280 else 220, 174, 170, 169, 126]:
				pair.size.y = height
				_blades()
				await process_frame
				_layout()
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
	_expect(not pair.shows_stat(), "При уменьшении высоты прежнее сравнение должно исчезнуть")


func _comparison() -> void:
	_expect(pair.visible and pair._plates.size() == 2 and not pair._plates[0].intersects(pair._plates[1])
			and pair.get_node("WornTitle").text == "Надето" and pair.get_node("BagTitle").text == "В сумке"
			and pair.get_node("WornName").text in [WORN.name, WORN.short]
			and pair.get_node("WornName").accessibility_name == WORN.name + " +0"
			and pair.get_node("BagName").text in [STOCK.name + " +2", STOCK.short + " +2"]
			and pair.get_node("WornQuality").text == WORN.quality and pair.get_node("BagQuality").text == STOCK.quality
			and pair.get_node("BagName").get_theme_color("font_color") == Color(STOCK.color),
			"Подписи, ранг и цвет должны соответствовать стороне сравнения")


func _blades() -> void:
	var worn := WORN.merged({"slot":0, "name":"Широкий палаш", "short":"Палаш", "shape":"c", "stat":"Атака +5"}, true)
	var stock := STOCK.merged({"slot":0, "name":"Узкий меч", "short":"Меч", "shape":"b", "stat":"Атака +2", "rank":"+0"}, true)
	pair.present(worn, stock, "Герой")
	_expect(pair.get_node("BagName").text == stock.name and pair.get_node("BagName").accessibility_name == stock.name + " +0",
			"Узкий меч должен показывать полное имя без нулевого ранга")
	var label: Label = pair.get_node("WornName")
	var font := label.get_theme_font("font")
	var fits := font.get_string_size(worn.name, 0, -1, label.get_theme_font_size("font_size")).x <= label.size.x
	_expect(label.text == (worn.name if fits else worn.short) and label.accessibility_name == worn.name + " +0",
			"Палаш должен сохранять полное имя при достаточной ширине")
	_expect(pair.shows_stat() == (pair.size.y >= 170), "Порог видимости характеристик должен быть 170")
	if pair.size.y >= 202:
		_expect(pair._sockets[0].size.x >= (100 if pair.size.y >= 240 else 80), "Сравнение должно сохранить крупный рисунок")
	if pair.shows_stat():
		_amount("Worn", "+5 ↑", Pair.Finish.MINT)
		_amount("Bag", "+2 ↓", Pair.Finish.CORAL)


func _amount(prefix: String, text: String, ink: Color) -> void:
	var label: Label = pair.get_node(prefix + "Stat")
	var value: Label = pair.get_node(prefix + "StatAmount")
	_expect(label.visible and value.visible and value.text == text and value.position.y == label.position.y
			and value.get_theme_color("font_color") == ink and label.get_theme_color("font_color") == ink,
			"Значение и цвет должны соответствовать свойству · " + prefix + " " + text)


func _stats() -> void:
	_amount("Worn", "+21 ↓", Pair.Finish.CORAL)
	_amount("Bag", "+24 ↑", Pair.Finish.MINT)
	for raw in ["Здоровье +21", "Атака +11", "Здоровье +?", "Здоровье +-5"]:
		pair.present(WORN, STOCK.merged({"stat":raw}, true), "Герой")
		_amount("Worn", "+21", Pair.Art.SOFT)
		if raw in ["Здоровье +21", "Атака +11"]:
			_amount("Bag", raw.get_slice(" ", 1), Pair.Art.SOFT)
		else:
			_expect(pair.get_node("BagStat").text == raw and not pair.get_node("BagStatAmount").visible
					and pair.get_node("BagStat").get_theme_color("font_color") == Pair.Art.SOFT,
					"Неразобранная строка должна остаться целиком без прежней стрелки")
		_layout()
	pair.present(WORN, STOCK.merged({"comparison_changed":true}, true), "Герой")
	_amount("Worn", "+21", Pair.Art.SOFT)
	_amount("Bag", "+24", Pair.Art.SOFT)
	pair.present(WORN, STOCK.merged({"stat":""}, true), "Герой")
	_expect(not pair.shows_stat(), "Без характеристики в сумке не должно быть прежней строки")
	pair.present(WORN.merged({"stat":""}, true), STOCK, "Герой")
	_expect(not pair.shows_stat(), "При неполной паре характеристика должна остаться в сводке")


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
			if label.name.ends_with("StatAmount"):
				var field: Label = pair.get_node("WornStat" if side == 0 else "BagStat")
				_expect(label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT
						and box.end.x + field.position.x == 2 * pair._plates[side].get_center().x,
						"Значение должно быть справа с симметричным отступом")
			elif label.name.ends_with("Stat"):
				_expect(label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT, "Свойство должно быть слева")
			else:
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
	_expect(not pair.get_node("WornStat").visible and not pair.get_node("WornStatAmount").visible,
			"На свободном месте не должны оставаться число и стрелка")
	if pair.size.y >= 170:
		_expect(pair.shows_stat(), "У выбранной вещи должно остаться её собственное значение")
		_amount("Bag", "+24", Pair.Art.SOFT)


func _single() -> void:
	var ring := STOCK.merged({"slot":12, "ring_comparisons":[{"slot":12}, {"slot":13}]}, true)
	for item: Dictionary in [ring, STOCK, WORN]:
		pair.present(WORN, item, "" if item == STOCK else "Герой")
		_expect(pair._plates.size() == 1 and not pair.shows_stat() and not pair.get_node("WornName").visible
				and not pair.get_node("BagTitle").visible and pair._sockets[0].end.x < pair.get_node("BagName").position.x,
				"Для двух мест, без героя и для надетой вещи нужна одна карточка")
		_layout()
	_expect(pair.get_node("Owner").visible and pair.get_node("Owner").text == WORN.owner,
			"На надетой вещи нужно показать владельца")


func _long_names() -> void:
	var item := WORN.merged({"short":"", "name":"Длинное название ".repeat(9), "owner":"Полное имя ".repeat(9)}, true)
	pair.present(item, STOCK, "Герой")
	var worn: Label = pair.get_node("WornName")
	_expect(worn.text.ends_with("…") and worn.accessibility_name == item.name + " +0",
			"Нулевой ранг длинного имени должен оставаться доступен для чтения")
	_layout()
	item.rank = "+3"
	pair.present({}, item, "Герой")
	var title: Label = pair.get_node("BagName")
	var width := title.get_theme_font("font").get_string_size(title.text, 0, -1, title.get_theme_font_size("font_size")).x
	_expect(title.text.ends_with("… +3") and width <= title.size.x and title.accessibility_name == item.name + " +3"
			and pair.get_node("Owner").accessibility_name == item.owner,
			"Ранг должен остаться видимым, а полные имена доступными для чтения")


func _reset() -> void:
	pair.clear()
	_expect(not pair.visible and not pair.shows_stat() and pair._items.is_empty()
			and pair._plates.is_empty() and pair.accessibility_name.is_empty(),
			"После сброса карточки должны исчезнуть")
