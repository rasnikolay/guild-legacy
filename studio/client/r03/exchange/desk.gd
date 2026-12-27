extends Control

const Art := preload("res://r02/gear/art.gd")
const SLOTS := ["Клинок", "Нагрудник", "Перчатки", "Сапоги"]
const RULE := Color("#40545b")
const MINT := Color("#9ae1bf")
const WARM := Color("#ffb79b")
const MID := HORIZONTAL_ALIGNMENT_CENTER

@onready var review: ScrollContainer = $Review
@onready var notice: ScrollContainer = $Notice
@onready var _art := Art.new(self)
var _serif := SystemFont.new()
var _gear: Array[Control] = []
var _worn: Array = []
var _heroes: Array = []
var _rows: Array = []
var _title: Label
var _source: Label
var _target: Label
var _return: Label
var _consequence: Label
var _pulse: Tween
var _empty := "Получатель не выбран"
var _marked := -1


func _ready() -> void:
	_serif.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_serif.font_weight = 700
	for i in SLOTS.size():
		var card := Control.new()
		card.position = Vector2(50, 266 + i * 80)
		card.size = Vector2(408, 76)
		card.draw.connect(_draw_gear.bind(card, i))
		add_child(card)
		_gear.append(card)
	for scroll: ScrollContainer in [review, notice]:
		scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
	var fields: VBoxContainer = $Review/Fields
	_title = _field(fields, 26, Art.PAPER)
	var owners := HBoxContainer.new()
	fields.add_child(owners)
	_source = _owner(owners, "Сейчас", Art.GOLD, Color("#332c24"))
	var arrow := _field(owners, 32, Art.GOLD, " → ")
	arrow.size_flags_horizontal = SIZE_SHRINK_CENTER
	_target = _owner(owners, "После передачи", MINT, Color("#17342f"))
	_field(fields, 17, Art.GOLD, "Прежняя вещь получателя")
	_return = _field(fields, 21, Art.PAPER)
	fields.add_child(HSeparator.new())
	_consequence = _field(fields, 18, Art.SOFT)


func _field(parent: Container, px: int, tint: Color, value: String = "") -> Label:
	var label := Label.new()
	label.text = value
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", px)
	label.add_theme_color_override(&"font_color", tint)
	if value.is_empty():
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _owner(parent: HBoxContainer, heading: String, tint: Color, bg: Color) -> Label:
	var panel := PanelContainer.new()
	var surface := _style(bg, Color(tint, 0.6))
	surface.set_content_margin_all(15)
	panel.add_theme_stylebox_override(&"panel", surface)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	_field(column, 17, tint, heading)
	return _field(column, 22, Art.PAPER)


func _style(bg: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_border_width_all(1)
	style.border_color = edge
	style.set_corner_radius_all(3)
	return style


func button(title: String, box: Rect2, callback: Callable, primary: bool = false) -> Button:
	var control := Button.new()
	control.text = title
	control.position = box.position
	control.size = box.size
	control.pressed.connect(callback)
	control.add_theme_font_size_override(&"font_size", 20)
	var ring := _style(Color.TRANSPARENT, Art.PALE)
	ring.set_expand_margin_all(3)
	ring.set_border_width_all(2)
	ring.draw_center = false
	control.add_theme_stylebox_override(&"focus", ring)
	control.add_theme_stylebox_override(&"normal", _style(
		Art.GOLD if primary else Color("#192931"), Art.PALE if primary else Color("#526871")))
	control.add_theme_stylebox_override(&"hover", _style(
		Color("#f9d99d") if primary else Color("#304955"), Art.GOLD))
	control.add_theme_stylebox_override(&"pressed", _style(
		Color("#c89955") if primary else Art.INK, Art.PALE))
	control.add_theme_stylebox_override(&"disabled", _style(Color("#132128"), RULE))
	control.add_theme_color_override(&"font_disabled_color", Color("#93a8af"))
	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		control.add_theme_color_override(state, Color("#24190e") if primary else Art.PAPER)
	add_child(control)
	return control


func show_hero(control: Button, hero: Dictionary) -> void:
	var selected: bool = hero.selected
	var level := "Ур. %d" % int(hero.level)
	control.tooltip_text = "%s · %s" % [hero.name, level]
	control.accessibility_name = control.tooltip_text + (" · Выбран" if selected else "")
	control.add_theme_stylebox_override(&"disabled", _style(
		Color("#3b3127") if selected else Color("#132128"), Art.GOLD if selected else RULE))
	control.queue_redraw()


func draw_hero(control: Button, i: int) -> void:
	if i >= _heroes.size():
		return
	var art := Art.new(control)
	var hero: Dictionary = _heroes[i]
	var selected: bool = hero.selected
	var tint := Art.GOLD if selected else Art.SOFT
	art.caption(14, 29, _short(art, hero.name, 170, 20), 20)
	art.caption(14, 55, "Ур. %d" % int(hero.level), 16, tint)
	if selected:
		control.draw_rect(Rect2(1, 1, 4, 66), Art.GOLD)
		art.caption(184, 55, "Выбран", 16, tint, HORIZONTAL_ALIGNMENT_RIGHT)


func _short(art: Art, value: String, width: int, px: int) -> String:
	return art.short_name({"name": value.replace("\n", " ").replace("\r", " ")}, width, px)


func _slot(name_of_slot: String) -> int:
	return 0 if name_of_slot == "Оружие" else SLOTS.find(name_of_slot)


func mark_row(i: int) -> void:
	_marked = _slot(_rows[i].slot) if i >= 0 and i < _rows.size() else -1
	for card in _gear:
		card.queue_redraw()


func _draw_gear(card: Control, i: int) -> void:
	var art := Art.new(card)
	var value: String = _worn[i] if i < _worn.size() else "—"
	var empty := value == "—"
	if i == _marked:
		card.draw_rect(Rect2(Vector2.ZERO, card.size), Color("#302c25"))
		card.draw_rect(Rect2(0, 0, 3, 76), Art.GOLD)
	card.draw_line(Vector2.ZERO, Vector2(408, 0), RULE)
	art.icon(Vector2(34, 39), i, {} if empty else {"color": "#ebc58a"}, 29)
	art.caption(82, 29, SLOTS[i], 16, Art.GOLD)
	art.caption(82, 55, _short(art, value, 320, 20), 20, Art.SOFT if empty else Art.PAPER)


func draw_item(control: Button, i: int) -> void:
	if i >= _rows.size():
		return
	var art := Art.new(control)
	var item: Dictionary = _rows[i]
	var slot: String = item.slot
	var equipped: bool = item.equipped
	var tint := Art.GOLD if equipped else Art.SOFT
	var index := _slot(slot)
	art.icon(Vector2(36, 30), index, {"color": tint.to_html()}, 24)
	art.caption(76, 26, _short(art, item.title, 378, 20), 20)
	art.caption(76, 49, _short(art, slot, 378, 16), 16, Art.SOFT)
	control.draw_line(Vector2(468, 9), Vector2(468, 51), RULE)
	art.caption(486, 24, "Надето" if equipped else "Хранение", 16, Art.SOFT)
	art.caption(486, 49, _short(art, item.owner, 186, 18), 18, tint)
	art.caption(694, 39, "›", 28, Art.GOLD, MID)


func show_item(control: Button, item: Dictionary) -> void:
	control.tooltip_text = "%s · %s\nСейчас — %s" % [item.title, item.slot, item.owner]
	control.accessibility_name = control.tooltip_text
	control.queue_redraw()


func display(heroes: Array, selected: int, rows: Array, preview: Dictionary) -> void:
	_heroes = heroes
	_rows = rows
	_worn = heroes[selected].gear if selected >= 0 else []
	_empty = "Нет вещей для передачи" if selected >= 0 else "Получатель не выбран"
	for i in _gear.size():
		var value: String = _worn[i] if i < _worn.size() else "—"
		_gear[i].tooltip_text = "%s · %s" % [SLOTS[i], value]
		_gear[i].queue_redraw()
	review.visible = not preview.is_empty()
	if review.visible:
		_title.text = preview.title
		_source.text = preview["from"]
		_target.text = preview.to
		if preview.outgoing in ["", "—"]:
			_return.text = "Место свободно"
		else:
			_return.text = "%s   →   %s" % [preview.outgoing, preview["from"]]
		_consequence.text = preview.consequence
		review.scroll_vertical = 0
	notice.offset_right = 960 if review.visible else 1248
	queue_redraw()
	if _pulse and _pulse.is_valid():
		_pulse.kill()
	$Accent.visible = is_visible_in_tree()
	$Accent.modulate.a = 1.0
	_pulse = create_tween()
	_pulse.tween_property($Accent, "modulate:a", 0.0, 0.24)


func message(value: String, error: bool = false) -> void:
	$Notice/Text.text = value
	$Notice/Text.add_theme_color_override(&"font_color", WARM if error else Art.PAPER)
	notice.scroll_vertical = 0


func _heading(x: int, y: int, value: String, px: int = 25) -> void:
	draw_string(_serif, Vector2(x, y + 2), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.INK)
	draw_string(_serif, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Art.PAPER)


func _draw() -> void:
	_art.crest(Vector2(60, 46))
	_heading(102, 59, "Передача снаряжения", 39)
	var page_hint := "Текст" if review.visible else "Страницы"
	_art.caption(1248, 53, "Tab и стрелки  ·  Выбор      Enter  ·  Действие      PgUp / PgDn  ·  " + page_hint,
		17, Art.SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	for y in [80, 616]:
		draw_line(Vector2(32, y), Vector2(1248, y), Color("#99794f"))
		for x in [32, 1248]:
			draw_set_transform(Vector2(x, y), PI / 4)
			draw_rect(Rect2(-3, -3, 6, 6), Art.GOLD)
			draw_set_transform(Vector2.ZERO)
	for box: Rect2 in [Rect2(32, 96, 444, 504), Rect2(492, 96, 756, 504)]:
		draw_rect(Rect2(box.position + Vector2(3, 5), box.size), Color("#03091260"))
		draw_rect(box, Color("#101d24"))
		draw_rect(Rect2(box.position, Vector2(box.size.x, 57)), Color("#182933"))
		draw_rect(box, RULE, false)
		draw_line(box.position, box.position + Vector2(box.size.x * 0.32, 0), Art.GOLD)
		draw_line(box.position + Vector2(16, 57), Vector2(box.end.x - 16, 153), RULE)
	_heading(50, 134, "Получатель")
	_art.caption(50, 254, "Сейчас надето", 17, Art.SOFT)
	_heading(512, 134, "Проверка передачи" if review.visible else "Выберите вещь")
	if not review.visible and _rows.is_empty():
		_art.caption(870, 382, _empty, 20, Art.SOFT, MID)
