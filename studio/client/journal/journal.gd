extends Control

signal close_requested
signal compare_requested(id: String, link: Dictionary)

const Article := preload("res://journal/article.gd")

@onready var _folio: TextureRect = $Folio
@onready var _index: Control = $Folio/Index
@onready var _page: Control = $Folio/Page
@onready var _blank: Control = $Folio/Blank
@onready var _hints: Label = $Folio/Hints
@onready var _close: Button = $Folio/Close

var _entries: Array[Dictionary] = []
var _rows: Array[Button] = []
var _row_theme: Theme
var _current := -1
var _list: ScrollContainer
var _reader: ScrollContainer
var _turn: Tween
var _stamp := preload("res://r02/insignia/record_stamp.gd").new()
var _source := OptionButton.new()
var _compare := Button.new()


func _ready() -> void:
	resized.connect(_fit)
	visibility_changed.connect(_restore_focus)
	_close.pressed.connect(close_requested.emit)
	_close.theme = _button_theme(false)
	_row_theme = _button_theme(true)
	_folio.add_child(_stamp)
	_stamp.position = Vector2(528,586)
	_folio.add_child(_source)
	_source.theme = _close.theme
	_source.position = Vector2(596,590)
	_source.size = Vector2(298,46)
	_source.fit_to_longest_item = false
	_source.clip_text = true
	_source.item_selected.connect(_describe)
	_folio.add_child(_compare)
	_compare.theme = _close.theme
	_compare.text = "Сравнить источники"
	_compare.position = Vector2(902,590)
	_compare.size = Vector2(234,46)
	_compare.add_theme_font_size_override("font_size",17)
	_compare.pressed.connect(_inspect)
	_fit()
	_rebuild()


func same_source(a: Dictionary, b: Dictionary) -> bool:
	for field in ["route_id","difficulty","grant_version","index"]:
		var value: Variant = a.get(field)
		if not (value is int or value is float) or value < 0 or int(value) != value or value != b.get(field):
			return false
	return true


func present(entries: Array, bookmark := {}) -> void:
	_entries.clear()
	for item in entries:
		if item is Dictionary and item.get("id") is String and item.get("title") is String:
			var title: String = item.title.strip_edges()
			if title.is_empty():
				continue
			var links := []
			var observations := _lines(item.get("observations"))
			if item.get("compare") is Array and item.compare.size() <= observations.size():
				for link in item.compare:
					if link is Dictionary and link.has_all(["route_id","difficulty","grant_version","index"]) and link.get("color") is String and not link.color.is_empty() and link.get("label") is String and not link.label.strip_edges().is_empty():
						links.append(link.duplicate(true))
			_entries.append({
				"id":item.id, "compare":links,
				"title": title,
				"body": item.body.strip_edges() if item.get("body") is String else "",
				"observations": observations,
				"sources": _lines(item.get("sources")),
				"portrait": item.portrait if item.get("portrait") is Texture2D else null,
			})
	if is_node_ready():
		_rebuild()
		for i in _entries.size():
			if _entries[i].id == bookmark.get("id"):
				_select(i,false)
				_restore_focus()
				var expected: Variant = bookmark.get("link",bookmark.get("issued"))
				if expected is Dictionary and _compare.visible:
					var index := -1
					for j in _entries[i].compare.size():
						if same_source(expected,_entries[i].compare[j]):
							index = j
							break
					if index >= 0:
						_source.select(index)
						_describe(index)
						if bookmark.has("link"):
							_compare.grab_focus()
					else:
						_source.select(-1)
						_source.disabled = false
						_source.tooltip_text = "Выберите доступную находку"
						_compare.disabled = true
						_compare.tooltip_text = ""
						_compare.accessibility_description = ""
				break


func _describe(index: int) -> void:
	var link: Dictionary = _entries[_current].compare[index]
	_compare.text = "Сравнить задачи" if link.get("tasks") == true else "Сравнить источники"
	_compare.disabled = false
	_source.tooltip_text = _source.get_item_text(index)
	_compare.tooltip_text = "Осмотреть пути на карте · " + _source.tooltip_text
	_compare.accessibility_description = _compare.tooltip_text


func _inspect() -> void:
	if _current < 0 or not _compare.is_visible_in_tree() or _source.selected < 0:
		return
	var entry := _entries[_current]
	compare_requested.emit(entry.id,entry.compare[_source.selected].duplicate(true))


func _lines(values: Variant) -> Array[String]:
	var result: Array[String] = []
	if values is Array:
		for value in values:
			if value is String and not value.strip_edges().is_empty():
				result.append(value.strip_edges())
	return result


func _fit() -> void:
	var ratio := size / _folio.size
	_folio.scale = Vector2.ONE * minf(ratio.x, ratio.y)


func _rebuild() -> void:
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and is_ancestor_of(focus):
		focus.release_focus()
	_current = -1
	_close.focus_next = NodePath(".")
	_close.focus_previous = NodePath(".")
	_rows.clear()
	if _list != null:
		_detach(_list)
	_list = _new_scroll(_index, Color("cda566"))
	_list.follow_focus = true
	_blank.visible = _entries.is_empty()
	_hints.visible = not _entries.is_empty()
	if _entries.is_empty():
		_clear_page()
	else:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 6)
		_list.add_child(column)
		for i in _entries.size():
			_add_row(column, i)
		_select(0, false)
	_restore_focus()


func _add_row(column: VBoxContainer, index: int) -> void:
	var row := Button.new()
	var title: String = _entries[index].title
	row.text = title.replace("\n", " ").replace("\r", " ").replace("\t", " ")
	row.clip_text = true
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.toggle_mode = true
	row.custom_minimum_size.y = 49
	row.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	row.add_theme_font_size_override("font_size", 19)
	row.theme = _row_theme
	column.add_child(row)
	_rows.append(row)
	row.focus_next = row.get_path_to(_close)
	row.focus_previous = row.focus_next
	row.focus_entered.connect(_select.bind(index))
	row.pressed.connect(_select.bind(index))


func _select(index: int, animate: bool = true) -> void:
	var row := _rows[index]
	row.set_pressed_no_signal(true)
	if _current == index:
		return
	if _current >= 0:
		_rows[_current].set_pressed_no_signal(false)
	_current = index
	_close.focus_next = _close.get_path_to(row)
	_close.focus_previous = _close.focus_next
	_clear_page()
	_stamp.present(_entries[index])
	for link in _entries[index].compare:
		_source.add_item(link.label)
		_source.get_popup().set_item_tooltip(_source.item_count-1,link.label)
	if _source.item_count > 0:
		_source.show()
		_source.disabled = _source.item_count == 1
		_compare.show()
		_source.select(0)
		_describe(0)
		var first: Button = _compare if _source.disabled else _source
		row.focus_next = row.get_path_to(first)
		first.focus_previous = first.get_path_to(row)
		_source.focus_next = _source.get_path_to(_compare)
		if not _source.disabled:
			_compare.focus_previous = _compare.get_path_to(_source)
		_compare.focus_next = _compare.get_path_to(_close)
		_close.focus_previous = _close.get_path_to(_compare)
	_reader = _new_scroll(_page, Color("865034"))
	var article := Article.new()
	_reader.add_child(article)
	article.populate(_entries[index], $Folio/Heading.get_theme_font("font"),
			$Folio/Kicker.get_theme_font("font"))
	if animate:
		_reader.modulate.a = 0.55
		_turn = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_turn.tween_property(_reader, "modulate:a", 1.0, 0.14)


func _clear_page() -> void:
	_stamp.present({})
	_source.clear()
	_source.hide()
	_source.tooltip_text = ""
	_compare.hide()
	_compare.tooltip_text = ""
	_compare.accessibility_description = ""
	if _turn != null:
		_turn.kill()
		_turn = null
	if _reader != null:
		_detach(_reader)
		_reader = null


func _detach(control: Control) -> void:
	control.get_parent().remove_child(control)
	control.queue_free()


func _new_scroll(slot: Control, ink: Color) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_force_pass_scroll_events = false
	slot.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bar := scroll.get_v_scroll_bar()
	bar.focus_mode = FOCUS_NONE
	bar.add_theme_stylebox_override("scroll", _rail(Color(ink, 0.18)))
	bar.add_theme_stylebox_override("grabber", _rail(ink))
	bar.add_theme_stylebox_override("grabber_highlight", _rail(ink.lightened(0.13)))
	bar.add_theme_stylebox_override("grabber_pressed", _rail(ink.darkened(0.14)))
	return scroll


func _rail(tint: Color) -> StyleBoxFlat:
	var rail := StyleBoxFlat.new()
	rail.bg_color = tint
	rail.content_margin_left = 5
	rail.content_margin_right = 5
	rail.content_margin_top = 8
	rail.content_margin_bottom = 8
	rail.set_corner_radius_all(3)
	return rail


func _button_theme(entry: bool) -> Theme:
	var result := Theme.new()
	var base := StyleBoxFlat.new()
	base.bg_color = Color("101e283d") if entry else Color("273846")
	base.content_margin_left = 18
	base.content_margin_right = 14
	base.corner_radius_top_right = 9
	base.corner_radius_bottom_left = 9
	if entry:
		base.border_width_left = 3
		base.border_color = Color("ae936165")
	else:
		base.set_border_width_all(1)
		base.border_color = Color("d3af79")
	var hover := base.duplicate() as StyleBoxFlat
	hover.bg_color = Color("435363")
	var active := base.duplicate() as StyleBoxFlat
	active.bg_color = Color("82402b")
	active.border_color = Color("ffd699")
	var ring := base.duplicate() as StyleBoxFlat
	ring.draw_center = false
	ring.set_border_width_all(1 if entry else 2)
	ring.border_color = Color("efc784") if entry else Color("ffefc0")
	result.set_stylebox("normal", "Button", base)
	result.set_stylebox("hover", "Button", hover)
	result.set_stylebox("pressed", "Button", active)
	result.set_stylebox("hover_pressed", "Button", active)
	result.set_stylebox("focus", "Button", ring)
	result.set_color("font_color", "Button", Color("f5eace"))
	result.set_color("font_pressed_color", "Button", Color("fff3d4"))
	result.set_color("font_hover_pressed_color", "Button", Color("fff3d4"))
	return result


func _restore_focus() -> void:
	if not is_visible_in_tree():
		return
	if _current < 0:
		_close.grab_focus()
	else:
		_rows[_current].grab_focus()
		_list.ensure_control_visible(_rows[_current])


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and not is_ancestor_of(focus):
		return
	if _source.get_popup().visible:
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if not event.echo:
			close_requested.emit()
		return
	if _current < 0 or _source.has_focus():
		return
	match event.keycode:
		KEY_UP, KEY_DOWN:
			var step := 1 if event.keycode == KEY_DOWN else -1
			var row := _rows[clampi(_current + step, 0, _rows.size() - 1)]
			row.grab_focus()
			_list.ensure_control_visible(row)
		KEY_PAGEUP, KEY_PAGEDOWN:
			var distance := maxi(1, int(_reader.size.y) - 48)
			_reader.scroll_vertical += distance if event.keycode == KEY_PAGEDOWN else -distance
		KEY_HOME:
			_reader.scroll_vertical = 0
		KEY_END:
			_reader.scroll_vertical = int(_reader.get_v_scroll_bar().max_value)
		_:
			return
	get_viewport().set_input_as_handled()
