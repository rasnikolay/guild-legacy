extends RefCounted

## Левая колонка всегда показывает выбор или герб. Справа остаются
## описание и действие. При изменении размера не пересоздаём поля и фокус.
static func _place(node: Control, x: float, y: float, w: float, h: float, points := 0) -> void:
	if points > 0:
		node.add_theme_font_size_override(&"font_size", points)
	node.position = Vector2(x, y).round()
	node.size = Vector2(w, h).round()


static func fit(page, area: Vector2) -> void:
	var board = page._board
	var small := area.x < 970
	var short := area.y < 650
	var edge := 14 if small else 28
	var pad := 12 if small or short else 18
	var gap := 12 if small or short else 16
	var top := 76 if short else 92
	var bottom := area.y - (84 if short else 100)
	var split := roundf(area.x * (0.445 if small else 0.48))
	var action_h := 46 if short else 52
	var h := bottom - pad - action_h
	var title_size := 21 if small else 24
	var button_size := 15 if area.x < 820 else (16 if small else 18)
	var main_size := 17 if small else 19
	board.pivot_offset = area * 0.5
	board.offset_left = -area.x * 0.5
	board.offset_top = -area.y * 0.5
	board.offset_right = area.x * 0.5
	board.offset_bottom = area.y * 0.5
	var left := Rect2(edge, top, split - edge - gap * 0.5, bottom - top)
	var right := Rect2(split + gap * 0.5, top, area.x - edge - split - gap * 0.5, bottom - top)
	board.left = left
	board.right = right
	board.header = 48 if short else 56
	board.queue_redraw()
	var lx := left.position.x + pad
	var rx := right.position.x + pad
	var lw := left.size.x - 2 * pad
	var rw := right.size.x - 2 * pad
	var subhead := top + float(board.header)
	var rows_y := subhead + 12
	var secondary := h - action_h - gap
	_place(page._heading_label, edge + 62, 0, area.x - 2 * edge - 62, top - 14, 28 if small else 31)
	_place(page._campaigns, lx, top, lw - 94, board.header, title_size)
	_place(page._count, lx + lw - 94, top, 94, board.header, 16)
	_place(page._title, rx, top, rw, board.header, title_size)
	_place(page._empty, lx, left.get_center().y + 53, lw, 36, 18)
	var rows_end := h - gap if page._new.visible else left.end.y - pad
	_place(page._list, lx, rows_y, lw, rows_end - rows_y)
	var end := secondary if page._backup.visible else h
	_place(page._details, rx, rows_y, rw, end - gap - rows_y)
	var details: RichTextLabel = page._details
	var compact := short or details.size.y < 264
	var points := 17 if small or compact else 19
	details.add_theme_font_size_override(&"normal_font_size", points)
	details.add_theme_constant_override(&"line_separation", 1 if compact else 3)
	var caption := details.get_theme_font(&"normal_font").get_string_size(
			"Уровень основателя", HORIZONTAL_ALIGNMENT_LEFT, -1, board.CAPTION_SIZE)
	details.tab_stops = PackedFloat32Array([ceilf(caption.x) + (16 if small else 24)])
	for pair in [[page._new, page._import, lx, h, lw], [page._backup, page._export, rx, secondary, rw]]:
		var half := floorf((float(pair[4]) - gap) / 2)
		_place(pair[0], pair[2], pair[3], half, action_h, button_size)
		_place(pair[1], pair[2] + half + gap, pair[3], half, action_h, button_size)
	for button in [page._open, page._confirm, page._create]:
		_place(button, rx, h, rw, action_h, main_size)
	var foot := bottom + 22
	var settings_w := 134 if small else 160
	var notice_w := area.x - edge * 2 - 64
	if page._settings.visible: notice_w -= settings_w + gap
	_place(page._back, edge, foot + 4, 48, 46)
	_place(page._notice, edge + 64, foot, notice_w, area.y - foot - 6)
	page._notice.add_theme_font_size_override(&"normal_font_size", 16 if small else 17)
	_place(page._settings, area.x - edge - settings_w, foot + 4, settings_w, 46, main_size)
	_form(page, left.grow(-pad), Rect2(rx, rows_y, rw, h - rows_y), short)


static func _form(page, left: Rect2, right: Rect2, short: bool) -> void:
	var caption := 60
	var portrait = page._founding
	var factor := minf(left.size.x / portrait.size.x, (left.size.y - caption + 24) / portrait.size.y)
	portrait.scale = Vector2.ONE * factor
	var extent: Vector2 = portrait.size * factor
	var center := left.get_center()
	portrait.position = (center - (extent + Vector2(0, caption - 20)) * 0.5).round()
	var ribbon: Control = page._crest_name.get_parent()
	_place(ribbon, left.position.x, portrait.position.y + extent.y - 20, left.size.x, caption)
	_place(page._crest_name, 10, 0, left.size.x - 20, 31, 22)
	_place(page._crest_guild, 10, 33, left.size.x - 20, 26, 16)
	var x := right.position.x
	var w := right.size.x
	var y := right.position.y + (0 if short else 14)
	var step := 90 if short else 110
	var field := 46 if short else 52
	_place(page._guild_label, x, y, w, 30)
	_place(page._guild, x, y + 34, w, field)
	_place(page._founder_label, x, y + step, w, 30)
	_place(page._founder, x, y + step + 34, w, field)
	_place(page._question, x, y + step + 38 + field, w, 28, 16)
	_place(page._safety, x, y + step + 70 + field, w, 28, 16)
