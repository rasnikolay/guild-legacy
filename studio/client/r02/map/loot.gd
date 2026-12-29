extends ColorRect

signal dismissed()
signal goal_changed(index: int)

const Art := preload("res://r02/gear/art.gd")
const Row := preload("res://r02/map/loot_row.tscn")
const HEADER := 144
const FOOTER := 104
const ROW_HEIGHT := 70

@onready var _ledger: Control = $Ledger
@onready var _back: Button = $Ledger/LootBack
@onready var _explanation: ScrollContainer = $Ledger/Explanation

var _items: Array = []
var _rows: Array[Button] = []
var _current := 0
var _goal := -1
var _fixed := false
var _split := preload("res://r02/insignia/loot_split.gd").new()
var _single_route := {}


func _ready() -> void:
	_ledger.add_child(_split)
	_split.anchor_top = 1
	_split.anchor_bottom = 1
	_split.offset_left = 88
	_split.offset_top = -90
	_split.offset_right = 264
	_split.offset_bottom = -14
	hidden.connect(clear_split)
	_back.pressed.connect(dismissed.emit)
	%ChooseGoal.pressed.connect(_choose_goal)
	_ledger.draw.connect(_draw_ledger)
	_explanation.get_v_scroll_bar().focus_mode = FOCUS_NONE
	for i in 6:
		var row: Button = Row.instantiate()
		row.name = "LootRow%d" % i
		row.hide()
		row.position = Vector2(24, HEADER + ROW_HEIGHT * i)
		row.draw.connect(_draw_row.bind(i))
		row.focus_entered.connect(_select.bind(i))
		row.pressed.connect(row.grab_focus)
		_rows.append(row)
		_ledger.add_child(row)


func open(route: Dictionary, goal := -1, fixed := false, single := false) -> void:
	_single_route = route if single and not fixed else {}
	_fixed = fixed
	_goal = goal
	_items = route.loot
	$Ledger/Route.text = route.title
	if route.has("difficulty"):
		$Ledger/Route.text += " · " + preload("res://r02/map/navigator.gd").condition(route)
	$Ledger/Route.tooltip_text = $Ledger/Route.text
	$Ledger/Note.text = route.get("loot_note", "")
	var half := (HEADER + ROW_HEIGHT * _items.size() + FOOTER) * 0.5
	_ledger.offset_top = -half
	_ledger.offset_bottom = half
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < _items.size()
		if not row.visible:
			continue
		var item: Dictionary = _items[i]
		row.get_node("Name").text = item.name
		row.get_node("Quality").text = item.quality
		var tint := Art.new(row).tint(item)
		if tint.get_luminance() < 0.38:
			tint = tint.lightened(0.45)
		row.get_node("Quality").add_theme_color_override(&"font_color", tint)
		row.get_node("Stat").text = item.stat
		row.get_node("Chance").text = item.chance
		row.tooltip_text = "%s · %s\n%s\n%s\n%s" % [
			item.name, item.quality, item.stat, item.chance, item.detail]
		row.accessibility_name = row.tooltip_text
		row.queue_redraw()
	show()
	_select(maxi(0, _goal))
	focus_current()


func focus_current() -> void:
	if visible and is_visible_in_tree():
		_rows[_current].grab_focus()


func _select(index: int) -> void:
	_rows[_current].queue_redraw()
	_current = index
	_rows[index].queue_redraw()
	%ChooseGoal.disabled = not _fixed and str(_items[index].get("goal_key", "")).is_empty()
	%ChooseGoal.text = "Снять цель" if index == _goal else "Защитить как цель"
	%ChooseGoal.tooltip_text = "Цель защищена от авторазбора. Шанс не изменится."
	$Ledger/Explanation/Detail.text = _items[index].detail
	if _fixed:
		%ChooseGoal.text = "Снять цель набора"
		%ChooseGoal.tooltip_text = "Снять цель и вернуться к обычной отправке."
	elif not %ChooseGoal.disabled:
		$Ledger/Explanation/Detail.text += "\nЦель не разбирается автоматически. Шанс прежний."
	_explanation.scroll_vertical = 0
	var eligible: bool = index != _goal and not %ChooseGoal.disabled
	_split.present(_single_route if eligible else {}, index)
	%ChooseGoal.accessibility_description = _split.accessibility_description


func clear_split() -> void:
	_single_route = {}
	_split.present({})
	%ChooseGoal.accessibility_description = ""


func _choose_goal() -> void:
	if not %ChooseGoal.disabled and visible:
		goal_changed.emit(-1 if _current == _goal else _current)
		dismissed.emit()


func handle_key(event: InputEventKey) -> void:
	if event.keycode not in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_TAB,
			KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			dismissed.emit()
		KEY_TAB:
			var order: Array[Button] = [_rows[_current], _back]
			if not %ChooseGoal.disabled:
				order.append(%ChooseGoal)
			var pos := order.find(get_viewport().gui_get_focus_owner())
			order[posmod(pos + (-1 if event.shift_pressed else 1), order.size())].grab_focus()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if %ChooseGoal.has_focus():
				_choose_goal()
			elif _back.has_focus():
				dismissed.emit()
			else:
				(%ChooseGoal if not %ChooseGoal.disabled else _back).grab_focus()
		KEY_HOME:
			_rows[0].grab_focus()
		KEY_END:
			_rows[_items.size() - 1].grab_focus()
		KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
			var step := -1 if event.keycode in [KEY_UP, KEY_LEFT] else 1
			_rows[posmod(_current + step, _items.size())].grab_focus()
		KEY_PAGEUP, KEY_PAGEDOWN:
			_explanation.scroll_vertical += 56 if event.keycode == KEY_PAGEDOWN else -56


func _draw_ledger() -> void:
	var box := Rect2(Vector2.ZERO, _ledger.size)
	_ledger.draw_rect(box.grow(6), Color("#050e14"))
	_ledger.draw_rect(box, Color("#122731"))
	_ledger.draw_rect(box, Art.GOLD, false, 1.5)
	_ledger.draw_rect(Rect2(24, 108, 1152, 36), Color("#0c1c24"))
	var art := Art.new(_ledger)
	art.caption(44, 132, "↑ ↓", 17, Art.GOLD)
	art.caption(108, 132, "ПРЕДМЕТ", 16, Art.SOFT)
	art.caption(524, 132, "РЕДКОСТЬ", 16, Art.SOFT)
	art.caption(746, 132, "ПАРАМЕТР", 16, Art.SOFT)
	art.caption(1160, 132, "ШАНС ЗА ПОБЕДУ", 16, Art.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_row(index: int) -> void:
	var row := _rows[index]
	var item: Dictionary = _items[index]
	var art := Art.new(row)
	var box := Rect2(Vector2.ZERO, row.size)
	var fill := Color("#172e37") if index % 2 == 0 else Color("#132933")
	if index == _current:
		fill = Color("#26454c")
	row.draw_rect(box, fill.lightened(0.05) if row.is_hovered() else fill)
	row.draw_line(Vector2(0, 69), Vector2(row.size.x, 69), Color("#39525b"))
	if index == _current:
		row.draw_rect(Rect2(0, 0, 4, ROW_HEIGHT), art.tint(item))
	if row.has_focus():
		row.draw_rect(box.grow(-1), Art.PALE, false, 1.5)
	art.icon(Vector2(42, 35), int(item.slot), item, 28)
