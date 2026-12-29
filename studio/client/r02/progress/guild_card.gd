extends Control

signal inspect(id: int)
signal alternate()
signal amount_changed(quantity: int)
signal review()
signal preview()
signal map_requested()

const UI := preload("res://studio/design/ui.gd")
const Art := preload("res://r02/progress/guild_card_art.gd")
const Step := preload("res://r02/progress/guild_card_step.gd")
const GROUPS := ["Основатель", "Спутники", "Все герои", "Добыча"]
const WHO := ["Только основатель гильдии", "Все нынешние и будущие спутники",
		"Основатель и все спутники, включая новых", "Любой отряд, добывающий ресурсы"]
const KIND := {-1:"Усиление", 1:"Талант", 2:"Главный талант", 3:"Ключевой талант"}
const PAD := 18

var _node := {}
var _quantity := 0
var _left := 0
var _price := 0
var _pending := false
var _ranked := false
var _zoom := 1.0
var _crest_height := 0.0
var _who := ""
var _effect := ""
var _feedback := ""
var _tone := UI.MUTED
var _order: Array[Control] = []

var _kind := UI.label("", "key", UI.GOLD)
var _detail := RichTextLabel.new()
var _balance := UI.label("", "text", UI.MUTED)
var _figures := UI.label("", "text", Art.MINT)
var _rank := UI.label("РАНГ УСИЛЕНИЯ", "key", UI.GOLD)
var _next := UI.label("", "text", Art.MINT)
var _less := UI.button("−")
var _amount := UI.label("", "control")
var _more := UI.button("+")
var _max := UI.button("Максимум")
var _mode := UI.label("", "key", UI.GOLD)
var _alternate := UI.button("Другой путь", "plain")
var _steps: Array[Step] = []
var _buy := UI.button("", "primary")
var _back := UI.button("", "plain")
var _arrow := UI.menu_icon(0)
var _status := RichTextLabel.new()


func _init() -> void:
	theme = UI.theme_for()
	size = Vector2(334, 590)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	for node in [_kind, _detail, _balance, _figures, _rank, _next, _less, _amount, _more,
			_max, _mode, _alternate, _buy, _back, _status]:
		add_child(node)
		if node is Label:
			node.custom_minimum_size = Vector2.ZERO
			node.clip_text = true
			node.mouse_filter = MOUSE_FILTER_IGNORE
		else:
			node.gui_input.connect(_key.bind(node))
		if node is Button:
			node.custom_minimum_size = Vector2.ZERO
			node.clip_text = true
	for box in [_detail, _status]:
		box.focus_mode = FOCUS_ALL
		box.add_theme_stylebox_override("focus", UI.ring())
		box.add_theme_font_override("normal_font", UI.face("text"))
		box.add_theme_constant_override("paragraph_separation", 6 if box == _detail else 0)
		box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for i in 4:
		var step := Step.new()
		add_child(step)
		step.gui_input.connect(_key.bind(step))
		step.pressed.connect(_inspect.bind(step))
		_steps.append(step)
	_kind.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_figures.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_less.accessibility_name = "На один ранг меньше"
	_more.accessibility_name = "На один ранг больше"
	_max.accessibility_name = "До последнего ранга"
	_back.accessibility_name = "К кругу"
	_back.tooltip_text = "К кругу · Esc"
	_back.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back.expand_icon = true
	_back.add_theme_constant_override("icon_max_width", 22)
	_buy.add_theme_font_override("font", UI.face("item"))
	_buy.draw.connect(_gold_frame)
	_alternate.add_theme_font_override("font", UI.face("text"))
	_alternate.add_theme_color_override("font_color", Art.MINT)
	_alternate.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_alternate.draw.connect(_shuffle)
	for button in [_less, _more, _max]:
		button.add_theme_stylebox_override("normal", UI.box(Color("183834"), Color("69847f")))
		button.add_theme_color_override("font_color", UI.GOLD)
	_less.pressed.connect(_adjust.bind(-1))
	_more.pressed.connect(_adjust.bind(1))
	_max.pressed.connect(_maximum)
	_alternate.pressed.connect(_switch)
	_buy.pressed.connect(_review)
	_back.pressed.connect(map_requested.emit)
	resized.connect(_arrange)


func _ready() -> void:
	get_viewport().size_changed.connect(_arrange)
	_arrange()
	if not _node.is_empty(): _link()


func present(data: Dictionary, id: int, path: Array, variant: int, variants: int,
		quantity: int, pending: bool, message: String) -> void:
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var nodes: Array = data.nodes
	_node = nodes[id]
	_pending = pending
	var group := int(_node.group)
	var rank := int(_node.rank)
	_left = maxi(0, int(_node.max) - rank)
	var center := id == 0
	var available := not center and _left > 0 and not path.is_empty()
	_ranked = available and int(_node.max) > 1
	_quantity = clampi(quantity, 1, _left) if available else 0
	_price = 0
	if available:
		for part in path:
			_price += int(nodes[int(part)].cost)
		_price += (_quantity - 1) * int(_node.cost)
	var points := int(data.points)
	var locked: String = data.locked
	_kind.text = "ГИЛЬДИЯ   ·   УРОВЕНЬ %d" % int(data.level) if center else (
			"%s   ·   %s" % [GROUPS[group], KIND[int(_node.tier)]]).to_upper()
	_who = data.bonus if center else WHO[group]
	_effect = _node.effect
	if center and _effect == _who: _effect = ""
	if not center and int(_node.max) > 1:
		_effect = "За ранг  ·  " + _effect
	_balance.text = "Вложено очков\nСвободно" if not available else "Свободно очков\nЦена ранга"
	_figures.text = "%d\n%d" % [int(data.spent), points] if not available else "%d\n%d" % [points, int(_node.cost)]
	for button in [_rank, _next, _less, _amount, _more, _max]:
		button.visible = _ranked
	_next.text = "%d → %d из %d" % [rank, rank + _quantity, int(_node.max)]
	_amount.text = "+%d" % _quantity
	_less.disabled = pending or _quantity <= 1
	_more.disabled = pending or _quantity >= _left
	_max.disabled = _more.disabled
	_alternate.visible = available and variants > 1
	_alternate.disabled = pending
	_mode.text = "ПРИМЕРКА ПУТИ" if path.size() > 1 else "УСИЛЕНИЕ" if rank > 0 else "ПУТЬ ОТКРЫТ"
	if _alternate.visible: _mode.text += "  %d / %d" % [variant + 1, variants]
	_buy.visible = available
	_buy.disabled = pending or not available or not locked.is_empty() or points < _price
	var action := "Выбрать путь" if path.size() > 1 else "Усилить" if _ranked else "Изучить талант"
	_buy.text = "%s   ·   %d" % [action, _price]
	_buy.accessibility_name = action + ". Цена за весь выбор — " + _points(_price)
	_back.icon = _arrow if available else null
	_back.text = "" if available else "К кругу"
	_back.theme_type_variation = UI.button_variant("plain" if available else "normal")
	_show_path(nodes, path if available else [])
	if not available:
		if center:
			_mode.text = "СЕРДЦЕ ГИЛЬДИИ"
		elif _left == 0:
			_mode.text = "ИЗУЧЕНО   ·   РАНГ %d / %d" % [rank, int(_node.max)]
		else:
			_mode.text = "ПУТЬ НЕДОСТУПЕН"
	_tone = UI.MUTED
	if pending:
		_feedback = "Проверяем выбор…"
	elif available and not locked.is_empty():
		_feedback = locked
		_tone = UI.WARN
	elif available and points < _price:
		_feedback = "Не хватает %d   ·   Свободно %d" % [_price - points, points]
		_tone = UI.WARN
	elif not available:
		_feedback = "Выберите талант на круге" if center else "Свободно " + _points(points)
	else:
		_feedback = "Останется " + _points(points - _price)
	if not pending and not message.is_empty() and message != _feedback:
		_feedback = message + "\n" + _feedback if _tone == UI.WARN else message
	_buy.accessibility_description = _feedback
	if not is_inside_tree(): return
	_arrange()
	_link()
	if focus != null and is_ancestor_of(focus) and focus not in _order:
		focus_first()


static func _points(value: int) -> String:
	var form := "очков"
	if value % 100 not in [11, 12, 13, 14]:
		if value % 10 == 1: form = "очко"
		elif value % 10 in [2, 3, 4]: form = "очка"
	return "%d %s" % [value, form]


func _show_path(nodes: Array, path: Array) -> void:
	# Остальные шаги оплачиваются по одному рангу. Их сумма остаётся видна
	# и в свёрнутом пути. Полный состав открывает контроллер перед покупкой.
	var limit := 3 if _ranked else 4
	var rows := mini(limit, path.size())
	for i in _steps.size():
		var step := _steps[i]
		step.visible = i < rows
		if not step.visible: continue
		if path.size() > rows and i == rows - 2:
			var cost := 0
			for j in range(i, path.size() - 1):
				cost += int(nodes[int(path[j])].cost)
			step.present({}, cost, 0, path.size() - i - 1, _pending)
		else:
			var target := i == rows - 1
			var node: Dictionary = nodes[int(path[-1] if target else path[i])]
			var count := _quantity if target else 1
			step.present(node, count * int(node.cost), count, 0, _pending)


func _inspect(step: Step) -> void:
	if _pending or step.disabled or not step.is_visible_in_tree(): return
	if step.target < 0:
		preview.emit()
	else:
		inspect.emit(step.target)


func _adjust(delta: int) -> void:
	if not _pending and _ranked and _quantity + delta >= 1 and _quantity + delta <= _left:
		amount_changed.emit(_quantity + delta)


func _maximum() -> void:
	if not _pending and _ranked and _quantity < _left:
		amount_changed.emit(_left)


func _switch() -> void:
	if not _pending and _alternate.visible: alternate.emit()


func _review() -> void:
	if not _pending and _buy.visible and not _buy.disabled: review.emit()


func focus_first() -> void:
	if is_visible_in_tree() and not _order.is_empty(): _order[0].grab_focus()


func _link() -> void:
	_order.clear()
	for button in [_less, _more, _max, _alternate]:
		if button.visible and not button.disabled: _order.append(button)
	for step in _steps:
		if step.visible and not step.disabled: _order.append(step)
	if _buy.visible and not _buy.disabled: _order.append(_buy)
	_order.append_array([_back, _detail, _status])
	for i in _order.size():
		var control := _order[i]
		control.focus_previous = control.get_path_to(_order[i - 1])
		control.focus_next = control.get_path_to(_order[(i + 1) % _order.size()])
		control.focus_neighbor_left = control.focus_previous
		control.focus_neighbor_top = control.focus_previous
		control.focus_neighbor_right = control.focus_next
		control.focus_neighbor_bottom = control.focus_next


func _key(event: InputEvent, control: Control) -> void:
	if not event is InputEventKey or not event.pressed: return
	if event.is_action_pressed(&"ui_cancel"):
		control.accept_event()
		map_requested.emit()
	elif control is RichTextLabel:
		var bar := (control as RichTextLabel).get_v_scroll_bar()
		match event.keycode:
			KEY_HOME: bar.value = 0
			KEY_END: bar.value = bar.max_value
			KEY_PAGEUP: bar.value -= bar.page
			KEY_PAGEDOWN: bar.value += bar.page
			_: return
		control.accept_event()


func _place(control: Control, rect: Rect2, points: int, minimum := 12, reserve := 4) -> void:
	var px := roundi(points * _zoom)
	var font := control.get_theme_font("font")
	var caption := (control as Button).text if control is Button else (control as Label).text
	while px > minimum and font.get_multiline_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x - reserve:
		px -= 1
	control.add_theme_font_size_override("font_size", px)
	control.position = rect.position
	control.size = rect.size


func _arrange() -> void:
	if not is_inside_tree() or _node.is_empty(): return
	_zoom = clampf(get_window().content_scale_factor, 1.0, 1.25)
	var w := size.x - PAD * 2
	var footer := size.y - 56
	var button := Rect2(PAD, footer - 49, w, 42)
	_place(_buy, button, 18, 14, 56)
	_place(_back, Rect2(PAD - 2, footer + 2, 34, 34) if _buy.visible else button, 16)
	var indent := 38 if _buy.visible else 0
	_status.position = Vector2(PAD + indent, footer)
	_status.size = Vector2(w - indent, 43)
	_status.clear()
	_status.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	_line(_status, _feedback, "text", roundi(14 * _zoom), _tone)
	_status.pop()
	_status.accessibility_name = _feedback
	_status.scroll_to_line(0)
	var offset := floorf(maxf(0, 38 - _status.get_content_height()) / 2)
	_status.position.y += offset
	_status.size.y -= offset

	# Цена и выбор рангов всегда на месте. Всё оставшееся пространство —
	# для описания, с собственной прокруткой для длинного текста.
	var y := button.position.y - 7
	for i in range(_steps.size() - 1, -1, -1):
		if not _steps[i].visible: continue
		y -= 33
		_steps[i].arrange(Rect2(PAD, y, w, 32), _zoom)
	y -= 36
	_mode.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _buy.visible else HORIZONTAL_ALIGNMENT_CENTER
	var right := 132 if _alternate.visible else 0
	_place(_mode, Rect2(PAD, y, w - right, 30), 13, 10)
	_place(_alternate, Rect2(PAD + w - 130, y, 130, 30), 14, 12, 27)
	if _ranked:
		y -= 89
		_place(_rank, Rect2(PAD, y, w * 0.53, 24), 13)
		_place(_next, Rect2(PAD + w * 0.53, y, w * 0.47, 24), 15)
		_place(_less, Rect2(PAD, y + 41, 41, 38), 20)
		_place(_amount, Rect2(PAD + 41, y + 41, 58, 38), 17)
		_place(_more, Rect2(PAD + 99, y + 41, 41, 38), 20)
		_place(_max, Rect2(size.x - PAD - 128, y + 41, 128, 38), 15, 13, 12)
	_describe(w, y - 9)
	queue_redraw()


static func _line(box: RichTextLabel, caption: String, role: String, px: int, color: Color) -> void:
	box.push_font(UI.face(role), px)
	box.push_color(color)
	box.add_text(caption)
	box.pop()
	box.pop()


func _describe(w: float, bottom: float) -> void:
	_crest_height = clampf(roundf((bottom - 133) * 0.53), 60, 101)
	_place(_kind, Rect2(PAD, 12 + _crest_height, w, 22), 12, 11)
	var top := _kind.position.y + 25
	var h := bottom - top
	_detail.position = Vector2(PAD, top)
	_detail.size = Vector2(w, h)
	_detail.clear()
	_detail.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	var title_px := roundi(24 * _zoom)
	var face := UI.face("item")
	while title_px > 20 and face.get_string_size(_node.name, HORIZONTAL_ALIGNMENT_LEFT, -1, title_px).x > w - 8:
		title_px -= 1
	_line(_detail, _node.name, "item", title_px, UI.TITLE)
	if not _who.is_empty():
		_detail.newline()
		_line(_detail, _who, "text", roundi(14 * _zoom), Art.MINT)
	if not _effect.is_empty():
		_detail.newline()
		_line(_detail, _effect, "text", roundi(16 * _zoom), UI.INK)
	_detail.pop()
	_detail.accessibility_name = "%s. %s. %s" % [_node.name, _who, _effect]
	_detail.scroll_to_line(0)
	var spare := h - _detail.get_content_height()
	_balance.visible = spare >= 79
	_figures.visible = _balance.visible
	if _balance.visible:
		var gap := floorf((spare - 61) / 2)
		var y := bottom - gap - 61
		_place(_balance, Rect2(PAD + 12, y, w - 108, 61), 15)
		_place(_figures, Rect2(size.x - PAD - 91, y, 79, 61), 15)
		_detail.size.y = y - top - 5


func _draw() -> void:
	Art.frame(self)
	if _node.is_empty(): return
	Art.crest(self, Vector2(size.x / 2, 10 + _crest_height / 2), _crest_height,
			_node.icon, int(_node.group))
	var w := size.x - 2 * PAD
	if _balance.visible:
		var band := Rect2(PAD, _balance.position.y, w, _balance.size.y)
		draw_rect(band, Color("071c2099"))
		for y in [band.position.y, band.get_center().y, band.end.y]:
			draw_line(Vector2(PAD, y), Vector2(size.x - PAD, y), Art.EDGE)
	if _ranked:
		var count := int(_node.max)
		var learned := int(_node.rank)
		var step := w / count
		var gap := minf(3, step * 0.22)
		for i in count:
			var segment := Rect2(PAD + step * i, _rank.position.y + 27, step - gap, 7)
			var tone := UI.GOLD if i < learned else Art.MINT if i < learned + _quantity else Color("22403f")
			draw_rect(segment, tone)
			draw_rect(segment, Art.EDGE, false, 1)
	for i in range(1, _steps.size()):
		if not _steps[i].visible: break
		if _steps[i-1].target < 0 or _steps[i].target < 0: continue
		var at := _steps[i].position + Vector2(14, 5)
		draw_line(at + Vector2.UP * 11, at, Color("548d7e"))


func _gold_frame() -> void:
	var frame := Rect2(Vector2.ZERO, _buy.size).grow(-3.5)
	_buy.draw_rect(frame, Art.EDGE if _buy.disabled else Color("815525"), false, 1)
	var font := _buy.get_theme_font("font")
	var px := _buy.get_theme_font_size("font_size")
	var width := font.get_string_size(_buy.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	Art.jewel(_buy, Vector2((_buy.size.x + width) / 2 + 15, _buy.size.y / 2), 19)


func _shuffle() -> void:
	var color := UI.MUTED if _alternate.disabled else Art.MINT
	for sign_y in [-1, 1]:
		_alternate.draw_set_transform(Vector2(13, _alternate.size.y / 2), 0, Vector2(1, sign_y))
		_alternate.draw_polyline(PackedVector2Array([Vector2(-9,-5), Vector2(-5,-5),
				Vector2(5,5), Vector2(9,5)]), color, 1.5, true)
		_alternate.draw_polyline(PackedVector2Array([Vector2(5,1), Vector2(9,5),
				Vector2(5,9)]), color, 1.5, true)
	_alternate.draw_set_transform(Vector2.ZERO)
