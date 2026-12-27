extends ColorRect

signal requested(command: Dictionary)
signal travel(source: Dictionary, item_id: String)
signal closed()

const Art := preload("res://r02/gear/art.gd")
const MODES := ["alloy_sharpen", "reforge"]
const TITLES := ["Заточка со сплавом", "Смена свойства"]
var _view := {}
var _offer := {}
var _mode := 0
var _pending := false
var _refresh_error := ""
var _stale := false
var _tabs: Array[Button] = []
var _routes: Array[Button] = []
var _plans: Array[TextureRect] = []
var _title := Label.new()
var _body := RichTextLabel.new()
var _back: Button
var _apply: Button


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	add_child(_title)
	_title.position = Vector2(40, 22)
	_title.size = Vector2(1088, 48)
	_title.clip_text = true
	_title.add_theme_font_size_override("font_size", 25)
	for i in 2:
		var plan := TextureRect.new()
		add_child(plan)
		plan.position = Vector2(1152 + 48 * i, 28)
		plan.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plan.size = Vector2(32, 32)
		plan.texture = Art.material(["plan_escort", "plan_mining"][i])
		_plans.append(plan)
		_tabs.append(_button(Rect2(40, 104 + 72 * i, 358, 56), _choose.bind(i)))
		_tabs[i].text = TITLES[i]
		_tabs[i].icon = Art.material(["alloy", "reforge"][i])
		_routes.append(_button(Rect2(40, 320 + 80 * i, 358, 62), _source.bind(i)))
	add_child(_body)
	_body.position = Vector2(434, 104)
	_body.size = Vector2(798, 484)
	_body.add_theme_font_size_override("normal_font_size", 19)
	_body.focus_mode = FOCUS_ALL
	_back = _button(Rect2(40, 624, 358, 56), leave)
	_apply = _button(Rect2(698, 624, 534, 56), _submit)


func _button(box: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	add_child(button)
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_constant_override("icon_max_width", 28)
	button.pressed.connect(callback)
	return button


func present(view: Dictionary, mode: int) -> void:
	_view = view
	_mode = mode
	_pending = false
	_offer = view.reforge_offer if view.get("reforge_offer") is Dictionary else {}
	show()
	_stale = false
	_render(_refresh_error if not _refresh_error.is_empty() else view.get("message", ""))
	_refresh_error = ""
	_back.grab_focus()


func _choose(index: int) -> void:
	_mode = index
	_render()


func _strike(data: Dictionary) -> String:
	var trait_name: String = {"group":"по группе", "shield":"против щита"}.get(data.effective_trait, "без свойства")
	return "%s · группа %s · цель со щитом %s · здоровье %s · +%s" % [trait_name, data.group, data.shielded, data.health, data.level]


func _render(message := "") -> void:
	var review := not _offer.is_empty()
	var locked := review or _pending
	var order: Array[Control] = []
	var lines := PackedStringArray()
	_title.text = "Мастерская · %s · сплав %s · чертежи %d/2" % [_view.name, _view.alloy, int(_view.plan_escort) + int(_view.plan_mining)]
	_title.tooltip_text = _title.text
	_plans[0].visible = _view.plan_escort
	_plans[1].visible = _view.plan_mining
	for i in 2:
		_tabs[i].disabled = locked
		_tabs[i].modulate = Color("#ffda99") if i == _mode else Color.WHITE
		if not locked:
			order.append(_tabs[i])
	if not message.is_empty():
		lines.append(message)
	var row: Dictionary = _offer if review else _view[MODES[_mode]]
	lines.append(TITLES[_mode] + (" · проверьте расход" if review else ""))
	if _mode == 0:
		lines.append("Один сплав заменит один металл только в этой заточке.")
	else:
		lines.append("Два разных чертежа открывают смену свойства свободного синего клинка. Заточка и закрепление сохранятся в обоих наборах.")
	if row.has("before"):
		lines.append("%s · сейчас   %s\nПосле изменения   %s" % [row.hero, _strike(row.before), _strike(row.after)])
		lines.append("Цена · золото %s, металл %s, сплав %s" % [row.gold, row.metal, row.alloy_cost])
		if not row.allowed:
			lines.append("Не хватает · золото %s, металл %s, сплав %s" % [row.missing_gold, row.missing_metal, row.missing_alloy])
	if not str(row.get("reason", "")).is_empty():
		lines.append(row.reason)
	for i in 2:
		var button := _routes[i]
		button.visible = not review and i < _view.sources.size()
		if not button.visible:
			continue
		var source: Dictionary = _view.sources[i]
		button.text = "Карта · " + source.title
		button.icon = Art.material(source.order)
		button.disabled = _pending or not source.locked_reason.is_empty()
		button.tooltip_text = source.locked_reason if button.disabled else source.risk
		if not button.disabled:
			order.append(button)
		lines.append("%s · %s\n%s" % [source.title, source.risk, source.danger])
		if not source.locked_reason.is_empty():
			lines.append(source.locked_reason)
			continue
		var pool := PackedStringArray()
		for item in source.loot:
			pool.append("%s · %s%%" % [item.name, item.percent])
		lines.append("Победа · %s золота, %s опыта на героя\n%s" % [source.gold, source.xp, ", ".join(pool)])
		if source.get("blue_three_tenths") != null:
			lines.append("Хотя бы одна синяя вещь за три независимые победы · %s%%" % ("%.1f" % (float(source.blue_three_tenths) / 10.0)).replace(".", ","))
		if not source.repeat_reason.is_empty():
			lines.append("Повтор · " + source.repeat_reason)
	_body.text = "\n\n".join(lines)
	_body.scroll_to_line(0)
	_back.text = "Отменить   Esc" if review else "К кузнице   Esc"
	_back.disabled = _pending
	_apply.text = "Подтвердить расход" if review else "Проверить изменение"
	_apply.disabled = _pending or _stale or not row.allowed or row.key.is_empty()
	order.append(_body)
	if not _pending:
		order.append(_back)
	if not _apply.disabled:
		order.append(_apply)
	for i in order.size():
		var control := order[i]
		control.focus_previous = control.get_path_to(order[i - 1])
		control.focus_next = control.get_path_to(order[(i + 1) % order.size()])
		control.focus_neighbor_left = control.focus_previous
		control.focus_neighbor_top = control.focus_previous
		control.focus_neighbor_right = control.focus_next
		control.focus_neighbor_bottom = control.focus_next


func _source(index: int) -> void:
	if not _pending and _offer.is_empty() and not _routes[index].disabled:
		_pending = true
		_render()
		travel.emit(_view.sources[index], _view.item_id)


func _submit() -> void:
	if _pending or _apply.disabled:
		return
	if _offer.is_empty():
		_send({"op":"reforge_preview", "key":_view[MODES[_mode]].key})
	else:
		_send({"op":"confirm", "key":_offer.key})


func _send(command: Dictionary) -> void:
	_pending = true
	_render()
	requested.emit(command)


func leave() -> void:
	if _pending:
		return
	if not _offer.is_empty():
		_send({"op":"cancel_reforge"})
	else:
		hide()
		closed.emit()


func show_error(message: String) -> void:
	_offer = {}
	_view.erase("reforge_offer")
	for mode in MODES:
		_view[mode].key = ""
	if not _stale:
		_stale = true
		_refresh_error = message
		_send({"op":"cancel_reforge"})
		return
	_refresh_error = ""
	_pending = false
	_render(message)
	_back.grab_focus()
