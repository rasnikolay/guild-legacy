extends Control

const ItemUI := preload("res://r02/gear/item_ui.gd")
const Art := preload("res://r02/gear/art.gd")
const SLOTS := ["Оружие", "Нагрудник", "Перчатки", "Сапоги"]
const TONES := {"gain": Color("#90e0b7"), "loss": Color("#ffad94")}
const MID := HORIZONTAL_ALIGNMENT_CENTER
const END := HORIZONTAL_ALIGNMENT_RIGHT
const RULE := Color("#40545b")
const HEADERS := ["Сейчас", "После", "Разница"]
const FIELDS := ["label", "before", "after", "delta"]
const COLUMNS := [676, 980, 1094, 1216]
const LIMITS := [216, 76, 100, 108]
const TRIAL_BOX := Rect2(420, 632, 168, 56)

@onready var details: ScrollContainer = $Details
@onready var _art := Art.new(self)
var _heading_font: Font
var _slot := 0
var _count := 0
var _start := 0
var _total := 0
var _worn: Dictionary
var _chosen: Dictionary
var _stock := false
var _lines: Array


func _ready() -> void:
	_heading_font = get_theme_font("font", "Button")


func compare(slot: int, count: int, worn: Dictionary, chosen: Dictionary, stock: bool,
		start: int, total: int) -> void:
	_slot = slot
	_count = count
	_start = start
	_total = total
	_worn = worn
	_chosen = chosen
	_stock = stock
	_lines = chosen.get("comparison", [])
	$Details/Text.text = _full_text()
	details.scroll_vertical = 0
	details.visible = not fits()
	queue_redraw()


func shows_trial() -> bool:
	return _stock and _chosen.get("can_trial", false)


func fits() -> bool:
	if _lines.size() > 3 or _art.width(_chosen.get("metric", ""), 17) > LIMITS[0]:
		return false
	for line: Dictionary in _lines:
		for i in FIELDS.size():
			var cell: String = line.get(FIELDS[i], "")
			if "\n" in cell or _art.width(cell, 18 if i == 0 else 21) > LIMITS[i]:
				return false
	for item: Dictionary in [_worn, _chosen]:
		if item.is_empty():
			continue
		if "\n" in _origin(item) or _art.width(item.get("source", ""), 17) > 268:
			return false
		for field in ["effect", "condition", "stat"]:
			var value: String = item.get(field, "")
			if "\n" in value or _art.width(value, 17) > 178:
				return false
	return true


func _origin(item: Dictionary) -> String:
	return "%s · %s" % [item.get("quality", ""), item.get("source", "")]


func _description(title: String, item: Dictionary) -> String:
	if item.is_empty():
		return title + "   ·   Пусто"
	var parts := PackedStringArray(["%s   ·   %s" % [title, ItemUI.title(item)],
		_origin(item)])
	for field in ["stat", "detail", "effect", "condition"]:
		if item.get(field, "") != "":
			parts.append(item[field])
	if item.get("pinned", false):
		parts.append("Закреплено · защита от разбора")
	var protection := Art.set_protection(item)
	if not protection.is_empty():
		parts.append(protection)
	return "\n".join(parts)


func item_descriptions() -> String:
	var current := _description("Сейчас", _worn)
	if _stock:
		return current + "\n\n" + _description("После замены", _chosen)
	return current


func _full_text() -> String:
	var parts := PackedStringArray([item_descriptions()])
	if not _lines.is_empty():
		var table := PackedStringArray([_chosen.get("metric", "")])
		for line: Dictionary in _lines:
			var entry := "%s    %s" % [line.get("label", ""), line.get("before", "")]
			if _stock:
				entry += "   →   %s    (%s)" % [line.get("after", ""), line.get("delta", "")]
			table.append(entry)
		parts.append("\n".join(table))
	return "\n\n".join(parts)


func _heading(x: int, y: int, title: String, px: int) -> void:
	draw_string(_heading_font, Vector2(x, y + 2), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.INK)
	draw_string(_heading_font, Vector2(x, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.PAPER)


func _draw() -> void:
	_heading(100, 54, "Снаряжение", 26)
	_art.caption(1246, 53, "Стрелки · выбор   Tab · действия", 15, Art.SOFT, END)
	for y in [80, 616]:
		draw_line(Vector2(32, y), Vector2(1248, y), Color("#99794f"))
		for x in [32, 1248]:
			draw_set_transform(Vector2(x, y), PI / 4)
			draw_rect(Rect2(-3, -3, 6, 6), Art.GOLD)
			draw_set_transform(Vector2.ZERO)
	for box: Rect2 in [Rect2(32,96,260,504), Rect2(308,96,320,504), Rect2(644,96,604,504)]:
		draw_rect(Rect2(box.position + Vector2(3, 5), box.size), Color("#03091260"))
		draw_rect(box, Color("#101d24ef"))
		for j in 18:
			var sheen := Color(Color("#7095b0"), 0.08 * (1.0 - j / 18.0))
			draw_rect(Rect2(box.position + Vector2(0, j * 3), Vector2(box.size.x, 3)), sheen)
		draw_rect(box, RULE, false)
		draw_line(box.position, box.position + Vector2(box.size.x * 0.32, 0), Color("#bd9c6a"))
		draw_line(box.position + Vector2(16, 57), box.position + Vector2(box.size.x - 16, 57), RULE)
	_heading(50, 134, "Надето", 24)
	_heading(664, 134, "Сравнение" if _stock else "На герое", 24)
	if _total > _count:
		var span := "Всего %d" % _total
		if _count > 0:
			span = "%d–%d из %d" % [_start + 1, _start + _count, _total]
		_art.caption(468, 120, "Склад · " + SLOTS[_slot], 17, Art.PAPER, MID)
		_art.caption(468, 142, span, 16 if _art.width(span, 16) <= 192 else 14, Art.SOFT, MID)
	else:
		_heading(326, 134, "Склад", 24)
		_art.caption(610, 133, "%s · %d" % [SLOTS[_slot], _count], 17, Art.SOFT, END)
	if _count == 0:
		_art.caption(468, 226, "Нет подходящих вещей", 18, Art.SOFT, MID)
	elif _count < 4:
		var y := 192 + _count * 108
		_art.pin(Vector2(351, y - 6))
		_art.caption(375, y, "Булавка защищает от разбора", 16, Art.SOFT)
	if not details.visible:
		var split := _art.width(_origin(_worn), 17) > 268 or _art.width(_origin(_chosen), 17) > 268
		if _stock:
			draw_line(Vector2(946, 176), Vector2(946, 335), RULE)
			_card(802, "Сейчас", _worn, split)
			_card(1090, "После замены", _chosen, split)
		else:
			_card(946, SLOTS[_slot], _worn, split)
		_table()
	draw_line(Vector2(660, 534), Vector2(1232, 534), RULE)
	var number := ItemUI.number(_chosen)
	var where := "Склад" if _stock else "На герое"
	_art.caption(40, 652, (where + "  " + number).strip_edges(), 17, Art.SOFT)
	var rank: String = _chosen.get("rank", "")
	var space := TRIAL_BOX.position.x - 56 if shows_trial() else 548.0
	var text := _art.short_name(_chosen, space - _art.width("  " + rank, 21), 21)
	_art.caption(40, 680, text + "  " + rank, 21)



func _card(x: int, title: String, item: Dictionary, split: bool) -> void:
	var caption := (title + "  " + ItemUI.number(item)).strip_edges()
	_art.caption(x, 183, caption if _art.width(caption, 17) <= 265 else title, 17, Art.GOLD, MID)
	var dy := -10 if split else 0
	var radius := 35 if split else 41
	if item.is_empty():
		_art.icon(Vector2(x, 243 + dy), _slot, item, radius)
		_art.caption(x, 311 + dy * 2, "Пусто", 20, Art.SOFT, MID)
		return
	_art.icon(Vector2(x - 91, 243 + dy), _slot, item, radius)
	var tint := _art.tint(item)
	_art.caption(x + 44, 222 + dy, item.get("stat", ""), 17, Art.PAPER, MID)
	_art.caption(x + 44, 248 + dy, item.get("effect", ""), 17, tint, MID)
	_art.caption(x + 44, 273 + dy, item.get("condition", ""), 17, Art.SOFT, MID)
	var rank: String = item.get("rank", "")
	var item_name := _art.short_name(item, 247 - _art.width(rank, 20), 20)
	_art.caption(x, 311 + dy * 2, item_name + "  " + rank, 20, Art.PAPER, MID)
	if split:
		_art.caption(x, 316, item.get("quality", ""), 17, tint, MID)
		_art.caption(x, 339, item.get("source", ""), 17, Art.SOFT, MID)
	else:
		_art.caption(x, 339, _origin(item), 17, tint, MID)


func _table() -> void:
	if _lines.is_empty():
		if not _stock and _count > 0:
			_art.caption(946, 426, "Выберите вещь на складе для сравнения", 18, Art.SOFT, MID)
		return
	draw_rect(Rect2(660, 358, 572, 36), Color("#21333b"))
	_art.caption(COLUMNS[0], 382, _chosen.get("metric", ""), 17, Art.SOFT)
	var columns := 4 if _stock else 2
	for col in range(1, columns):
		_art.caption(COLUMNS[col], 382, HEADERS[col - 1], 17, Art.SOFT, END)
	for i in _lines.size():
		var line: Dictionary = _lines[i]
		var y := 424 + i * 45
		_art.caption(COLUMNS[0], y, line.get("label", ""))
		for col in range(1, columns):
			var color: Color = TONES.get(line.get("tone", ""), Art.SOFT) if col == 3 else Art.PAPER
			_art.caption(COLUMNS[col], y, line.get(FIELDS[col], ""), 21, color, END)
		if i + 1 < _lines.size():
			draw_line(Vector2(672, y + 15), Vector2(1216, y + 15), RULE)
