extends RefCounted

# Один холст у списка и авторазбора. При уходе к наборам или на другие
# экраны возвращаем исходный размер.
const Grid := preload("grid.gd")
const UI := preload("res://studio/design/ui.gd")
const Emblems := preload("res://r02/gear/emblems.gd")
var _window: Window
var _canvas: Vector2i
var _changing := false
var bag: Control
var compact := false
var points := 17
var _physical := Vector2i.ZERO
var _zoom := 0.0
var _notice := false
var _width := 1280
var _height := 720
var _split := 736
var _saved_id := ""
var _list_y := 0
var _detail_y := 0.0
var _restore_scroll := false


func attach(host: Control) -> void:
	bag = host
	bag.resized.connect(fit)
	bag.get_viewport().size_changed.connect(fit)
	bag._stage.visibility_changed.connect(fit)
	bag._automatic.visibility_changed.connect(fit)
	bag.tree_exiting.connect(_release)
	fit()


func update() -> void:
	var window := bag.get_window()
	if not bag._stage.is_visible_in_tree() and not bag._automatic.is_visible_in_tree(): return
	if _physical != window.size or _zoom != window.content_scale_factor:
		fit()
	elif bag._stage.is_visible_in_tree() and _notice != (not bag._message.text.is_empty()):
		footer()


func clear_scroll() -> void:
	_saved_id = ""
	_restore_scroll = false


static func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size


static func _font(node: Control, px: int) -> void:
	node.add_theme_font_size_override("normal_font_size" if node is RichTextLabel else "font_size", px)


func _release() -> void:
	if not is_instance_valid(_window): return
	var old := _window
	_window = null
	old.content_scale_size = _canvas


func _fit_stage(stage: Control, dimensions: Vector2) -> void:
	stage.size = dimensions
	stage.pivot_offset = dimensions * 0.5
	stage.position = (bag.size - dimensions) * 0.5
	stage.scale = Vector2.ONE * minf(bag.size.x / dimensions.x, bag.size.y / dimensions.y)


func fit() -> void:
	if _changing or not bag.is_inside_tree(): return
	var rules: bool = bag._automatic.is_visible_in_tree()
	if not bag._stage.is_visible_in_tree() and not rules:
		_release()
		return
	var window := bag.get_window()
	_physical = window.size
	_zoom = window.content_scale_factor
	if _physical.y <= 0: return
	if bag.get_viewport() == window:
		if _window == null:
			_window = window
			_canvas = window.content_scale_size
		var canvas := Vector2i(clampi(roundi(720.0 * _physical.x / _physical.y),740,1280),720)
		if window.content_scale_size != canvas:
			_changing = true
			window.content_scale_size = canvas
			_changing = false
	if bag.size.x <= 0 or bag.size.y <= 0: return
	var pixel := bag.get_viewport().get_final_transform().get_scale()
	var area: Vector2 = bag.size * pixel
	var width := floori(minf(area.x, area.y * 16.0 / 9.0) + 0.5)
	points = roundi(16 + 8 * clampf(_zoom - 1, 0, 0.25))
	# При изменении размера в правилах прежняя раскладка вещей ещё
	# нужна для восстановления свойств и прокрутки после возврата.
	if rules:
		_fit_stage(bag._automatic, Vector2(clampi(width,740,1280),720))
		bag._automatic.arrange(width < 1280,points)
		return
	var was_compact := compact
	compact = width < 1280
	# Вложенное окно списка уже компенсирует преобразование корневого окна.
	for menu in [bag.heroes, bag._slot, bag._quality, bag._fresh, bag._sort, bag._reserve, bag._links]:
		var popup: PopupMenu = menu.get_popup()
		var px := points if compact else 17
		bag.BagMenu.resize(popup,px)
	if was_compact and not compact:
		_saved_id = bag._selected
		_list_y = bag._scroll.scroll_vertical
		_detail_y = bag._details.get_v_scroll_bar().value
	_width = clampi(width, 740, 1280)
	_height = clampi(roundi(area.y), 416, 720)
	_fit_stage(bag._stage, Vector2(_width,_height))
	_header()
	footer(was_compact == compact)
	for line in bag._list.get_children():
		row(line)
	if was_compact != compact and not bag._rows.is_empty():
		_refresh_details()
		bag._summary()
	if compact and not was_compact and not _saved_id.is_empty() and _saved_id == bag._selected:
		bag._scroll.set_deferred("scroll_vertical", _list_y)
		_restore_scroll = true
	var frame := bag.get_tree().process_frame
	if not frame.is_connected(_reveal):
		frame.connect(_reveal, CONNECT_ONE_SHOT)
	bag._navigation.call_deferred()


func _reveal() -> void:
	if not is_instance_valid(bag) or not bag.is_visible_in_tree(): return
	if _restore_scroll and _saved_id == bag._selected:
		bag._details.get_v_scroll_bar().value = _detail_y
	if compact: clear_scroll()
	for line in bag._list.get_children():
		if line.get_node("Inspect").get_meta("item") == bag._selected:
			bag._scroll.ensure_control_visible(line)
			return


func _filters(small: bool) -> void:
	var widths := [144,155,137,172] if small else [186,186,236,186]
	var menus := [bag._slot, bag._quality, bag._fresh, bag._sort]
	bag._filters.add_theme_constant_override("separation", 6 if small else 12)
	for i in menus.size():
		var menu: OptionButton = menus[i]
		menu.custom_minimum_size.x = widths[i]
		_font(menu, mini(points, 17) if small else 17)
	bag._search.right_icon = null if small else Emblems.icon("search",18)
	_font(bag._search, points if small else 17)
	bag._search.add_theme_constant_override("minimum_character_width",3 if small else 4)
	bag._search.placeholder_text = "Поиск" if small else "Название, № или свойство"


func _header() -> void:
	_filters(compact)
	_place(bag._back, Rect2(8,10,46,42) if compact else Rect2(32,18,48,46))
	_place(bag.heroes, Rect2(148,10,210,42) if compact else Rect2(736,18,230,46))
	_place(bag._rules_button, Rect2(364,10,206,42) if compact else Rect2(232,18,248,46))
	_place(bag._balance, Rect2(576,7,_width-584,48) if compact else Rect2(976,18,272,46))
	_place(bag._filters, Rect2(8,62,_width-16,42) if compact else Rect2(32,80,1216,46))
	_font(bag._title, 22 if compact else 32)
	for node in [bag.heroes, bag._search, bag._details, bag._hidden, bag._links]:
		_font(node, points if compact else 18)
	for node in [bag._message, bag._balance, bag._total, bag._scope, bag._breakdown, bag._keep_label,
			bag._page_label, bag._rules_button, bag._mode, bag._extras, bag._surplus, bag._filtered_surplus,
			bag._all, bag._clear, bag._review]:
		_font(node, 16 if compact else 17)
	bag._total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bag._breakdown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	balance()


func balance() -> void:
	var full: String = bag._balance.tooltip_text
	bag._balance.text = full.replace("     ·     ", "\n") if compact else full


# Обычная сумка занимает одну нижнюю строку. Вторая появляется только для
# отметок, запаса копий и сводки проверяемой партии.
func _refresh_details() -> void:
	var bar: VScrollBar = bag._details.get_v_scroll_bar()
	var scroll := bar.value
	bag._inspect(bag._selected)
	bar.set_deferred("value", scroll)


func footer(refresh_details := true) -> void:
	var had_stat: bool = bag._pair.shows_stat()
	var had_picture: bool = bag._pair.size.y > 0
	var reviewing: bool = not bag._offer.is_empty()
	_split = floori(_width * 0.515) if compact else (636 if bag._tiles() else 736)
	var extra: bool = bag._reserve.visible or bag._all.visible or bag._breakdown.visible
	_notice = not bag._message.text.is_empty()
	bag._message.visible = _notice
	var y := _height - (56 if compact else 72)
	if _notice: y -= 44
	if extra: y -= 48 if compact else 56
	var pad := 8 if compact else 32
	var h := 42 if compact else 46
	var gap := 6 if compact else 12
	var full := _width - 2*pad
	var top := 120 if compact else 146
	var bottom := y - gap
	_place(bag._title, Rect2(62,10,80 if bag.heroes.visible else 296,42) if compact else
			Rect2(132 if bag._title.text == "Сумка" else 98,8,98 if bag._rules_button.visible else 570,56))
	_place(bag._scroll, Rect2(pad,top,_split-pad-gap,bottom-top))
	Grid.prepare(bag,int(bag._scroll.size.x),int(bag._scroll.size.y))
	_place(bag._panel, Rect2(_split,top,_width-_split-pad,bottom-top))
	_place(bag._message, Rect2(pad,_height-46,full,42))
	var pages: bool = bag._prev.visible
	var pager := 254 if compact else 308
	_place(bag._prev, Rect2(pad,y,h,h))
	_place(bag._page_label, Rect2(pad+h+gap,y,pager-2*(h+gap),h) if pages else Rect2(pad,y,112,h))
	_place(bag._next, Rect2(pad+pager-h,y,h,h))
	var second := y + h + gap
	var summary_start := pad + (pager if pages else 112) + gap
	var summary_end := _width-pad
	if bag._all.visible:
		_place(bag._mode, Rect2(pad,second,136 if compact else 196,h))
		_place(bag._all, Rect2(150,second,240,h) if compact else Rect2(240,second,294,h))
		_place(bag._clear, Rect2(396,second,146,h) if compact else Rect2(546,second,178,h))
		_place(bag._review, Rect2(548,second,_width-556,h) if compact else Rect2(736,second,512,h))
	elif bag._mode.visible:
		var w := 100 if compact else 150
		var span := 2*w+gap if bag._extras.visible else w
		var start := _split-gap-span
		if start < summary_start:
			start = _width-pad-span
			summary_end = start-gap
		else:
			summary_start = _split
		_place(bag._mode, Rect2(start,y,w,h))
		_place(bag._extras, Rect2(start+w+gap,y,w,h))
	if bag._total.visible:
		_place(bag._total, Rect2(summary_start,y,summary_end-summary_start,h))
	if reviewing:
		# При пересчёте или изменении партии повторный щелчок по прежней
		# кнопке не должен подтверждать другую сумму.
		var swap: bool = bag._changed or (bag._can_narrow() and not bag._excluded.is_empty())
		var left := Rect2(pad,62 if compact else 80,_split-pad-gap,h)
		var right := Rect2(_split,left.position.y,_width-_split-pad,h)
		_place(bag._review, left if swap else right)
		_place(bag._hidden, right if swap else left)
		_place(bag._breakdown, Rect2(pad,second,full,h))
	if bag._reserve.visible:
		bag._filtered_surplus.text = ("По фильтру · %d" if compact else "Только по фильтру · %d") % bag._filtered.size()
		bag._surplus.text = "Вся сумка" if bag._filtered_surplus.visible else "Проверить излишки"
		_place(bag._keep_label, Rect2(pad,second,118 if compact else 144,h))
		_place(bag._reserve, Rect2(132,second,72,h) if compact else Rect2(188,second,92,h))
		_place(bag._surplus, Rect2(210,second,200,h) if compact else Rect2(292,second,432,h))
		_place(bag._filtered_surplus, Rect2(416,second,_width-424,h) if compact else Rect2(736,second,512,h))
		_place(bag._scope, bag._filtered_surplus.get_rect())
	card()
	# Высота карточки меняется и без смены ширины, например при показе уведомления.
	if refresh_details and bag._pair.visible and bag._rows.has(bag._selected) and (
			had_stat != bag._pair.shows_stat() or had_picture != (bag._pair.size.y > 0)):
		_refresh_details()


# Значок и слово образуют одну группу. Если кнопка стала узкой, тексту
# возвращается вся ширина, в том числе при переходе из окна 1280 в 740.
static func _action_icon(button: Button, key: String, width: float) -> void:
	var px := button.get_theme_font_size("font_size")
	var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var inset := floori((width - text_width - 20 - 8) * 0.5)
	if width < 160 or inset < 8: inset = 0
	var layout := [inset, button.theme_type_variation]
	if button.get_meta("icon_layout", []) == layout: return
	button.set_meta("icon_layout", layout)
	button.icon = Emblems.icon(key, 20) if inset else null
	button.add_theme_constant_override("h_separation", 8)
	for state in UI.STATES:
		button.remove_theme_stylebox_override(state)
		if inset:
			var box: StyleBox = button.get_theme_stylebox(state).duplicate()
			box.content_margin_left = inset
			box.content_margin_right = inset
			button.add_theme_stylebox_override(state, box)


func card() -> void:
	var panel: Control = bag._panel
	var pad := 10 if compact else 16
	var gap := 6 if compact else 10
	var h := 42 if compact else 50
	var w := panel.size.x - 2*pad
	var bottom := panel.size.y - pad
	var controls := []
	for button in [bag._gear,bag._forge,bag._pin,bag._narrow]:
		if button.visible: controls.append(button)
	if not controls.is_empty():
		var width := floorf((w + gap) / controls.size()) - gap
		bottom -= h
		for i in controls.size():
			var button: Button = controls[i]
			_font(button, (points if i == 0 else 16) if compact else 18)
			if button in [bag._gear,bag._forge,bag._pin]:
				var key := "pin" if button == bag._pin else ("forge" if button == bag._forge else "compare")
				_action_icon(button, key, width)
			_place(button, Rect2(pad + i * (width + gap),bottom,width,h))
		bottom -= gap
	if bag._links.visible:
		bottom -= h
		_place(bag._links, Rect2(pad,bottom,w,h))
		bottom -= gap
	if not compact and bag._estimate.visible:
		bottom -= 74
		_place(bag._estimate, Rect2(pad,bottom,w,74))
		bottom -= gap
	var top := float(pad)
	if bag._goal_art.visible:
		var factor := clampf(minf(w/378, (bottom-50)/146), 0.1, 1)
		bag._goal_art.position = Vector2(floorf((panel.size.x-378*factor)*0.5),pad)
		bag._goal_art.scale = Vector2.ONE * factor
		top += factor * 146
	if bag._pair.visible:
		var strip: int = bag.Score.HEIGHT + gap if bag._score.visible else 0
		# При небольшой высоте оставляем место для свойств и условий действия.
		var max_height: int = floori(bottom-top)-strip-92
		var height := mini(210 if compact else 248, max_height)
		if height>=126:
			_place(bag._pair,Rect2(pad,top,w,height))
			top += height + gap
		else:
			_place(bag._pair,Rect2(pad,top,0,0))
		if strip:
			_place(bag._score,Rect2(pad,top,w,bag.Score.HEIGHT))
			top += strip
	_place(bag._details, Rect2(pad,top,w,maxf(bottom-top,1)))


func hover(line: Panel, over: bool) -> void:
	var inspect: Button = line.get_node("Inspect")
	_paint(line, inspect.get_meta("item") == bag._selected, over)


func highlight(line: Panel, active: bool) -> void:
	var inspect: Button = line.get_node("Inspect")
	var action := line.get_node_or_null("Action") as BaseButton
	if action != null and not action is CheckBox:
		action.visible = active and not action.disabled
	targets(line)
	_paint(line, active, inspect.is_hovered())


func _paint(line: Panel, active: bool, over: bool) -> void:
	if bag._tiles():
		Grid.paint(bag,line,active,over)
		return
	var fill := Color("23404a") if active else Color("193541") if over else Color("10232e")
	var style: StyleBoxFlat = bag._box(fill, Color.TRANSPARENT)
	if active:
		style.border_color = bag.GOLD
		if line.get_node("Inspect").has_focus():
			style.set_border_width_all(2)
		style.border_width_left = 4
	line.add_theme_stylebox_override("panel", style)


# Рамка охватывает всю карточку. Пока действие скрыто, щелчок и подсказка
# работают до правого края, в том числе после появления полосы прокрутки.
func targets(line: Control) -> void:
	if bag._tiles():
		Grid.targets(bag,line)
		return
	var inspect: Button = line.get_node("Inspect")
	var width := line.size.x
	var action := line.get_node_or_null("Action") as Control
	if action != null:
		if action.visible: width -= action.size.x + 8
		action.position = Vector2(width+2, floorf((line.size.y-action.size.y)*0.5))
	_place(inspect, Rect2(0,0,width,line.size.y))


static func _text_height(label: Label) -> int:
	var count := label.get_line_count()
	return count * label.get_line_height() + (count - 1) * label.get_theme_constant("line_spacing")


func row(line: Control) -> void:
	if bag._tiles():
		Grid.row(bag,line)
		return
	var inspect: Button = line.get_node("Inspect")
	var action := line.get_node_or_null("Action") as Button
	var title: Label = inspect.get_node("Title")
	var power: Label = inspect.get_node("Stat")
	var caption: Label = inspect.get_node("Caption")
	var w := _split - (34 if compact else 64)
	var split := w
	if action != null:
		_font(action, 16 if compact else 17)
		if action is CheckBox:
			action.text = "Исключить" if bag._can_narrow() else ("Отмечено" if action.button_pressed else "Отметить")
			if compact: action.text = ""
		elif bag._picking:
			action.text = "→" if compact else "В кузницу"
		var action_w := 140 if not compact and (action is CheckBox or bag._picking) else 44
		if not action.disabled or action is CheckBox: split -= action_w + 8
		action.size = Vector2(action_w,44)
	var left := 80 if compact else 100
	var px := points if compact else 17
	_font(title, points + 2 if compact else 22)
	_font(power, points if compact else 18)
	_font(caption, px)
	var width := split-left-8
	for label in [title,power,caption]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size.x = width
	var title_h := maxi(_text_height(title), px+8 if compact else 29)
	var note_h := maxi(_text_height(caption), px+6)
	var stat_h := maxi(_text_height(power), px+6)
	var h := title_h + note_h + stat_h + (28 if compact else 32)
	var y := 12 if compact else 14
	line.custom_minimum_size = Vector2(w,h)
	targets(line)
	_place(title, Rect2(left,y,width,title_h))
	_place(power, Rect2(left,y+title_h+2,width,stat_h))
	_place(caption, Rect2(left,y+title_h+stat_h+4,width,note_h))
	inspect.queue_redraw()
