extends RefCounted

# На узком окне keep оставляет 740 × 416. Не меняем холст окна, список
# и фокусируемые элементы. Размеры узкой сетки заданы в пикселях окна.
const WIDE := Vector2(1280,720)
var bag: Control
var compact := false
var points := 17
var _physical := Vector2i.ZERO
var _zoom := 0.0
var _wide := {}
var _notice := false
var _width := 0
var _height := 0
var _split := 0
var _saved_id := ""
var _list_y := 0
var _detail_y := 0.0
var _restore_scroll := false


func attach(host: Control) -> void:
	bag = host
	for node: Control in bag._stage.get_children() + bag._panel.get_children():
		_wide[node] = node.get_rect()
	bag.resized.connect(fit)
	bag.get_viewport().size_changed.connect(fit)
	bag.visibility_changed.connect(fit)
	fit()


func update() -> void:
	var window := bag.get_window()
	if _physical != window.size or _zoom != window.content_scale_factor:
		fit()
	elif compact and _notice != (not bag._message.text.is_empty()):
		footer()


func clear_scroll() -> void:
	_saved_id = ""
	_restore_scroll = false


static func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size


static func _font(node: Control, px: int) -> void:
	node.add_theme_font_size_override("normal_font_size" if node is RichTextLabel else "font_size", px)


func fit() -> void:
	if not bag.is_visible_in_tree() or bag.size.x <= 0 or bag.size.y <= 0: return
	var window := bag.get_window()
	_physical = window.size
	_zoom = window.content_scale_factor
	var pixel := bag.get_viewport().get_final_transform().get_scale()
	var area: Vector2 = bag.size * pixel
	var width := floori(minf(area.x, area.y * 16.0 / 9.0) + 0.5)
	var was_compact := compact
	compact = width < 1280
	points = roundi(16 + 8 * clampf(_zoom - 1, 0, 0.25))
	# Вложенное окно списка уже компенсирует преобразование корневого окна.
	for menu in [bag.heroes, bag._slot, bag._quality, bag._fresh, bag._sort, bag._reserve, bag._links]:
		var popup: PopupMenu = menu.get_popup()
		var px := points if compact else 17
		popup.add_theme_font_size_override("font_size", px)
		popup.add_theme_constant_override("v_separation", ceili(44 - popup.get_theme_font("font").get_height(px)))
	if was_compact and not compact:
		_saved_id = bag._selected
		_list_y = bag._scroll.scroll_vertical
		_detail_y = bag._details.get_v_scroll_bar().value
	_width = maxi(740, width)
	_height = floori(_width * 9.0 / 16.0)
	_split = floori(_width * 0.52)
	var stage: Control = bag._stage
	stage.size = Vector2(_width, _height) if compact else WIDE
	stage.pivot_offset = stage.size * 0.5
	stage.position = (bag.size - stage.size) * 0.5
	stage.scale = Vector2.ONE * minf(bag.size.x / stage.size.x, bag.size.y / stage.size.y)
	bag._back.scale = Vector2.ONE
	if compact:
		_header()
		footer()
	elif was_compact:
		_restore()
	if not compact and not was_compact: return
	for line in bag._list.get_children():
		row(line)
	if was_compact != compact and not bag._rows.is_empty():
		var bar: VScrollBar = bag._details.get_v_scroll_bar()
		var scroll := bar.value
		bag._inspect(bag._selected)
		bag._summary()
		bar.set_deferred("value", scroll)
	if compact and not was_compact and not _saved_id.is_empty() and _saved_id == bag._selected:
		bag._scroll.set_deferred("scroll_vertical", _list_y)
		_restore_scroll = true
	var frame := bag.get_tree().process_frame
	if compact and not frame.is_connected(_reveal):
		frame.connect(_reveal, CONNECT_ONE_SHOT)
	bag._navigation.call_deferred()


func _reveal() -> void:
	if not is_instance_valid(bag) or not bag.is_visible_in_tree() or not compact: return
	if _restore_scroll and _saved_id == bag._selected:
		bag._details.get_v_scroll_bar().value = _detail_y
	clear_scroll()
	for line in bag._list.get_children():
		if line.get_node("Inspect").get_meta("item") == bag._selected:
			bag._scroll.ensure_control_visible(line)
			return


func _restore() -> void:
	_filters(false)
	for node in _wide:
		_place(node, _wide[node])
		if node is Button or node is Label or node is RichTextLabel:
			_font(node, 17)
	_font(bag._title, 26)
	_font(bag._total, 19)
	_font(bag._scope, 16)
	bag._goal_art.scale = Vector2.ONE
	bag._message.show()
	bag._balance.text = bag._balance.tooltip_text
	bag._total.autowrap_mode = TextServer.AUTOWRAP_OFF
	bag._breakdown.autowrap_mode = TextServer.AUTOWRAP_OFF


func _filters(small: bool) -> void:
	var widths := [116,150,128,168] if small else [186,186,236,186]
	var menus := [bag._slot, bag._quality, bag._fresh, bag._sort]
	bag._filters.add_theme_constant_override("separation", 6 if small else 12)
	for i in menus.size():
		var menu: OptionButton = menus[i]
		menu.custom_minimum_size.x = widths[i]
		_font(menu, mini(points, 17) if small else 17)
	_font(bag._search, points if small else 17)
	bag._search.placeholder_text = "Поиск · №" if small else "Название, № или свойство"


func _header() -> void:
	_filters(true)
	_place(bag._back, Rect2(8,6,46,42))
	_place(bag.heroes, Rect2(148,6,210,42))
	_place(bag._rules_button, Rect2(364,6,198,42))
	_place(bag._balance, Rect2(568,3,_width-576,48))
	_place(bag._filters, Rect2(8,54,_width-16,42))
	_place(bag._hidden, Rect2(8,54,_split-16,42))
	_font(bag._title, 22)
	for button in [bag.heroes, bag._rules_button, bag._search, bag._details, bag._hidden, bag._links]:
		_font(button, points)
	for label in [bag._message, bag._balance, bag._total, bag._scope, bag._breakdown, bag._keep_label, bag._page_label]:
		_font(label, 16)
	bag._total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bag._breakdown.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	balance()


func balance() -> void:
	if compact:
		bag._balance.text = bag._balance.tooltip_text.replace("     ·     ", "\n")


func footer() -> void:
	if not compact:
		bag._title.size.x = 120 if bag.heroes.visible else 356
		return
	var reviewing: bool = not bag._offer.is_empty()
	_notice = not bag._message.text.is_empty()
	bag._message.visible = _notice
	bag._filtered_surplus.text = "Излишки по фильтру · %d" % bag._filtered.size()
	var y := _height - 94 - (40 if _notice else 0)
	_place(bag._title, Rect2(62,6,80 if bag.heroes.visible else 296,42))
	_place(bag._scroll, Rect2(8,102,_split-14,y-108))
	_place(bag._panel, Rect2(_split,102,_width-_split-8,y-108))
	_place(bag._prev, Rect2(8,y,42,42))
	_place(bag._page_label, Rect2(56,y,_split-114,42))
	_place(bag._next, Rect2(_split-54,y,42,42))
	_place(bag._total, Rect2(_split,y,_width-_split-8,42))
	_place(bag._message, Rect2(8,_height-44,_width-16,40))
	y += 46
	_place(bag._mode, Rect2(8,y,136 if bag._batch else 88,42))
	_place(bag._keep_label, Rect2(102,y,110,42))
	_place(bag._reserve, Rect2(214,y,62,42))
	_place(bag._surplus, Rect2(282,y,184,42))
	_place(bag._filtered_surplus, Rect2(472,y,_width-480,42))
	_place(bag._scope, Rect2(472,y,_width-480,42))
	_place(bag._breakdown, Rect2(8,y,_width-16,42))
	_place(bag._all, Rect2(150,y,240,42))
	_place(bag._clear, Rect2(396,y,146,42))
	_place(bag._review, Rect2(_split,54,_width-_split-8,42) if reviewing else Rect2(548,y,_width-556,42))
	for button in [bag._mode, bag._surplus, bag._filtered_surplus, bag._all, bag._clear, bag._review]:
		_font(button, 16)
	card()


func card() -> void:
	if not compact: return
	var panel: Control = bag._panel
	var w := panel.size.x - 12
	var bottom := panel.size.y - 6
	var controls := []
	for button in [bag._gear,bag._forge,bag._pin,bag._narrow]:
		if button.visible: controls.append(button)
	if not controls.is_empty():
		var width := floorf((w + 4) / controls.size()) - 4
		bottom -= 42
		for i in controls.size():
			var button: Button = controls[i]
			_font(button, points if i == 0 else 16)
			_place(button, Rect2(6 + i * (width + 4),bottom,width,42))
		bottom -= 4
	if bag._links.visible:
		bottom -= 42
		_place(bag._links, Rect2(6,bottom,w,42))
		bottom -= 4
	var top := 6.0
	if bag._goal_art.visible:
		bag._goal_art.position = Vector2(6,4)
		bag._goal_art.scale = Vector2.ONE * minf(w/378, (bottom-50)/146)
		top += bag._goal_art.scale.y * 146
	_place(bag._details, Rect2(6,top,w,bottom-top))


func row(line: Control) -> void:
	var inspect: Button = line.get_node("Inspect")
	var action: Control = line.get_child(1)
	var title: Label = inspect.get_node("Title")
	var power: Label = inspect.get_node("Stat")
	var caption: Label = inspect.get_node("Caption")
	var w := _split - 34 if compact else 740
	var split := w - 118 if compact else 546
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if compact else TextServer.AUTOWRAP_OFF
	title.max_lines_visible = 3 if compact else -1
	_font(title, points if compact else 17)
	title.size.x = split-50 if compact else 358
	var lines := clampi(title.get_line_count(), 2, 3)
	var h := (lines+2) * (points+5) + 6 if compact else 44
	line.custom_minimum_size = Vector2(w,h)
	_place(inspect, Rect2(0,0,split,h))
	_place(action, Rect2(w-112,0,112,h) if compact else Rect2(558,0,182,h))
	_font(action, 16 if compact else 17)
	if action is Button and action.text.begins_with("Разобрать"):
		action.text = action.text.replace("  +", "\n+") if compact else action.text.replace("\n+", "  +")
	_font(power, points if compact else 16)
	_font(caption, points if compact else 16)
	_place(title, Rect2(44,2,split-50,lines*(points+5)) if compact else Rect2(50,0,358,22))
	_place(power, Rect2(8,h-2*(points+5)-2,split-16,points+5) if compact else Rect2(412,0,124,22))
	power.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if compact else HORIZONTAL_ALIGNMENT_RIGHT
	_place(caption, Rect2(8,h-points-7,split-16,points+5) if compact else Rect2(50,22,486,22))
	caption.text = caption.get_meta("short" if compact else "full")
