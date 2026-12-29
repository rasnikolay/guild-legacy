extends RefCounted

# На узком экране изображение над карточками, на широком — рядом с прогнозом.
const Details := preload("res://r02/forge/details.gd")
var host: Control
var window: Window
var saved: Vector2i
var physical: Vector2i
var zoom: float
var changing := false


func attach(control: Control) -> void:
	host = control
	control.resized.connect(arrange)
	control.visibility_changed.connect(update)
	control.tree_exiting.connect(release)
	update()


func release() -> void:
	if not is_instance_valid(window): return
	var old := window
	window = null
	old.size_changed.disconnect(update)
	old.content_scale_size = saved


func update() -> void:
	if changing or not host.is_inside_tree(): return
	if not host.is_visible_in_tree():
		release()
		return
	if host.get_viewport() == host.get_window():
		if window == null:
			window = host.get_window()
			saved = window.content_scale_size
			window.size_changed.connect(update)
		physical = window.size
		zoom = window.content_scale_factor
		if physical.x <= 0 or physical.y <= 0: return
		var canvas := Vector2i(clampi(roundi(720.0 * physical.x / physical.y), 740, 1280), 720)
		if window.content_scale_size != canvas:
			# В момент передачи холста прежняя сцена ещё может слушать size_changed.
			changing = true
			window.content_scale_size = canvas
			changing = false
	arrange()


func _place(node: Control, x: float, y: float, width: float, height: float) -> void:
	node.position = Vector2(x, y)
	node.size = Vector2(width, height)


func _button(button: Button, x: float, y: float, w: float, h: float, points: int) -> void:
	var face := button.get_theme_font("font")
	var available := w - 16 - (26 if button.icon else 0)
	while points > 14 and face.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > available:
		points -= 1
	button.add_theme_font_size_override("font_size", points)
	_place(button, x, y, w, h)


func arrange() -> void:
	var f = host
	if not f.is_inside_tree() or not f._room.is_inside_tree(): return
	f._down = null
	var w: float = f.size.x
	var h: float = f.size.y
	if w <= 0 or h <= 0: return
	var narrow := w / h < 1.48
	var tiny := w < 680
	var full := w >= 1200
	var pad := 32 if full else 12
	var gap := 10
	var top := 76 if full else (52 if tiny else 56)
	var footer := h - (96 if full else (88 if narrow else 70))
	Details.fit(f._item, true)
	Details.fit(f._forecast, not full)
	var split := roundf(w * 0.43 if narrow else w - maxf(442, w * 0.39))
	var item_y := top + roundf((footer - top) * (0.34 if tiny else 0.36)) if narrow else footer - (176 if full else 145)
	var tab_h := 40 if narrow else 48
	var tab_y: float = item_y + 6 if narrow else top + 14
	var tab_x: float = pad if narrow else split + 16
	var tab_w := floorf(((split - pad - 6 if narrow else w - split - 16 - pad) - gap) / 2)
	var tools_y := 16 if full else (6 if tiny else 8)
	var tools_h := 44 if full else 40
	_place(f._back, pad, tools_y, 48, tools_h)
	_place(f.get_node("Title"), pad + 60, tools_y, 150, tools_h)
	f.get_node("Title").add_theme_font_size_override("font_size", 22 if tiny else (32 if full else 26))
	var right := w - pad
	for tool: Button in [f._configure, f._alloy, f.get_node("Pick")]:
		if not tool.visible: continue
		var width := (182 if full else 156) if not narrow else (126 if tiny else 148)
		_button(tool, right - width, tools_y, width, tools_h, 15 if tiny else 17)
		right -= width + gap
	f._stock.visible = not f._amounts.is_empty() and right - pad >= 534
	_place(f._stock, right - 324, (top - 40) / 2.0, 324, 40)
	_place(f.get_node("TopLine"), 0, top - 1, w, 1)
	_place(f.get_node("BottomLine"), 0, footer, w, 1)
	if f._looking:
		_place(f._room, 0, top, w, h - top)
	else:
		_place(f._room, 0, top, w if narrow else split, item_y - top)
	_button(f._sharpen, tab_x, tab_y, tab_w, tab_h, 17 if narrow else 20)
	_button(f._salvage, tab_x + tab_w + gap, tab_y, tab_w, tab_h, 17 if narrow else 20)
	var item_top: float = tab_y + tab_h + 6 if narrow else item_y
	var forecast_top: float = item_y + 2 if narrow else tab_y + tab_h + 10
	var training_height := 48 if f._training.visible else 0
	_place(f.get_node("Item"), pad, item_top, split - pad - 6, footer - item_top - training_height - 4)
	_place(f.get_node("Forecast"), split + 6, forecast_top, w - split - pad - 6, footer - forecast_top - 4)
	_button(f._training, pad, footer - 46, split - pad - 6, 40, 17)
	var width := minf(328, floorf(w * 0.36))
	var height := 48 if full else 44
	var y: float = footer + (16 if full else (h - footer - height) / 2)
	# Проверка и оплата всегда на разных концах полосы.
	_button(f._review, pad, y, width, height, 21)
	_button(f._confirm, w - pad - width, y, width, height, 21)
	var left: float = pad + width + gap if f._review.visible else pad
	f._message.add_theme_font_size_override("font_size", 15 if narrow else 17)
	f._message.max_lines_visible = 4 if narrow else 3
	_place(f._message, left, footer + 2, w - pad * 2 - width - gap, h - footer - 4)
	for sheet: Control in [f._workshop, f._specialties]:
		sheet.pivot_offset = Vector2(640, 360)
		sheet.scale = Vector2.ONE * minf(w / 1280, h / 720)
