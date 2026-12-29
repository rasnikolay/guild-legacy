extends ColorRect

signal picked(row: Dictionary)
signal cancelled()

const Art := preload("res://r02/gear/art.gd")
var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _close := Button.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#0c1922")
	add_child(_scroll)
	_scroll.set_anchors_preset(PRESET_CENTER)
	_scroll.offset_left = -530
	_scroll.offset_right = 530
	_scroll.offset_top = -310
	_scroll.offset_bottom = 228
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_list)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 12)
	add_child(_close)
	_close.set_anchors_preset(PRESET_CENTER)
	_close.offset_left = -530
	_close.offset_right = -240
	_close.offset_top = 250
	_close.offset_bottom = 306
	_close.text = "Отмена   Esc"
	_close.pressed.connect(cancelled.emit)


func open(rows: Array, heroes: Array, route: Dictionary) -> void:
	for node in _list.get_children():
		_list.remove_child(node)
		node.queue_free()
	_close.text = "Отмена   Esc"
	_label("Заказ гильдии · " + route.title, 28)
	_button({}, "Без заказа")
	_label("Обычная награда и выбранная защита добычи сохраняются. Заказ не входит в запоминаемую связку.")
	var keys := {}
	var protected_ids := {}
	for row in rows:
		if row.get("key") is String and not row.key.is_empty():
			keys[row.key] = int(keys.get(row.key, 0)) + 1
		if row.id == "escort" and row.get("protected_hero_id") is String:
			var id: String = row.protected_hero_id
			protected_ids[id] = int(protected_ids.get(id, 0)) + 1
	for row in rows:
		var caption := ""
		match row.id:
			"mining": caption = "Забрать сплав"
			"blueprint": caption = "За чертежом · одна вылазка без повтора и АФК"
			"escort":
				var target: Variant = row.get("protected_hero_id")
				if not target is String or not target.is_valid_int() or target.left(1) in ["0","+","-"]:
					continue
				for hero in heroes:
					if hero.id == target:
						if not caption.is_empty():
							caption = ""
							break
						caption = "Охрана · №%s · %s" % [target, hero.name]
		if caption.is_empty():
			continue
		var choice: Dictionary = row.duplicate()
		choice.caption = caption
		if (choice.get("allowed") != true or keys.get(choice.get("key")) != 1
				or (choice.id == "escort" and protected_ids.get(choice.protected_hero_id) != 1)):
			choice.allowed = false
			choice.key = ""
		_button(choice, caption)
		var detail: String = row.risk
		if row.id == "escort":
			detail += " За успех — сплав и первый чертёж, если его ещё нет."
		if not row.reason.is_empty():
			detail += " " + row.reason
		_label(detail)
	show()
	_scroll.scroll_vertical = 0
	_close.grab_focus()


func _label(text: String, font_size := 18) -> void:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.text = text
	_list.add_child(label)


func _button(row: Dictionary, text: String) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 48
	button.clip_text = true
	button.tooltip_text = text
	if not row.is_empty():
		button.disabled = not row.allowed or row.key.is_empty()
		button.icon = Art.material(row.id)
		button.add_theme_constant_override("icon_max_width", 28)
	_list.add_child(button)
	button.pressed.connect(_pick.bind(button, row))


func _pick(button: Button, row: Dictionary) -> void:
	if button.get_parent() == _list and button.is_visible_in_tree() and not button.disabled:
		picked.emit(row)


func invalidate() -> void:
	if not visible:
		return
	for node in _list.get_children():
		if node is Button:
			node.disabled = true
	_close.text = "Условия изменились · Назад"
	_close.grab_focus()
