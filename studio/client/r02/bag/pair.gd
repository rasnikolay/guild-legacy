extends Control

const Art := preload("res://r02/gear/art.gd")
const Finish := preload("res://r02/gear/finish.gd")
const UI := preload("res://studio/design/ui.gd")
const GLINT_TIME := 0.16
const GLINT_PEAK := 0.04

var _art := Art.new(self)
var _items: Array[Dictionary] = []
var _plates: Array[Rect2] = []
var _sockets: Array[Rect2] = []
var _labels := {}
var _rim := Panel.new()
var _selected_id := ""
var _elapsed := GLINT_TIME
var _initial_light := 0.0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_rim.mouse_filter = MOUSE_FILTER_IGNORE
	_rim.hide()
	add_child(_rim, false, Node.INTERNAL_MODE_BACK)
	resized.connect(_resize)
	visibility_changed.connect(_visibility)
	hide()


func _ready() -> void:
	# Масштаб текста может измениться при прежнем размере колонки.
	get_window().size_changed.connect(_resize)
	_resize()


func present(worn: Dictionary, item: Dictionary, hero: String, reduced_motion := false) -> void:
	if item.is_empty():
		clear()
		return
	_items.clear()
	# Сравнение двух мест остаётся в свойствах, без произвольного выбора руки.
	if not hero.is_empty() and item.get("owner", "").is_empty() and item.get("ring_comparisons", []).size() < 2:
		_items.append(worn)
	_items.append(item)
	accessibility_name = "Сравнение вещей" if _items.size() == 2 else "Выбранная вещь"
	_arrange()
	show()
	var id: String = item.get("id", "")
	if reduced_motion or not is_visible_in_tree() or id.is_empty() or _selected_id.is_empty():
		_elapsed = GLINT_TIME
	elif id != _selected_id:
		_initial_light = _light()
		_elapsed = 0.0
	_selected_id = id if is_visible_in_tree() else ""
	_update_rim()


func clear() -> void:
	_items.clear()
	hide()
	accessibility_name = ""
	_arrange()


func _visibility() -> void:
	if is_visible_in_tree():
		# Родитель может вернуться с прежней парой без нового present().
		if _selected_id.is_empty() and not _items.is_empty():
			_selected_id = _items[-1].get("id", "")
		return
	_update_rim()
	# При осмотре Сумка вызывает clear() и present() подряд, в том числе
	# при повторном фокусе. Сбрасываем выбор, только если пара осталась пустой.
	if _items.is_empty():
		_forget_if_hidden.call_deferred()
	else:
		_forget_if_hidden()


func _forget_if_hidden() -> void:
	if is_visible_in_tree(): return
	_selected_id = ""
	_elapsed = GLINT_TIME


func _resize() -> void:
	_elapsed = GLINT_TIME
	_update_rim()
	_arrange()


func _process(delta: float) -> void:
	_elapsed = minf(_elapsed + delta, GLINT_TIME)
	_update_rim()


func _light() -> float:
	if _elapsed < GLINT_PEAK:
		return lerpf(_initial_light, 1.0, smoothstep(0.0, GLINT_PEAK, _elapsed))
	return 1.0 - smoothstep(GLINT_PEAK, GLINT_TIME, _elapsed)


# Меняется только прозрачность оправы. Рисунки и подписи не перерисовываем.
func _update_rim() -> void:
	var active := _elapsed < GLINT_TIME and is_visible_in_tree() and not _sockets.is_empty()
	_rim.self_modulate.a = _light() if active else 0.0
	_rim.visible = active
	set_process(active)


# После раскладки сводка может опустить характеристику, если она уже
# на карточках. При свободном месте достаточно строки выбранной вещи.
func shows_stat() -> bool:
	return visible and _items.size() == 2 and _labels.has("BagStat") and _labels.BagStat.visible


func _arrange() -> void:
	_plates.clear()
	_sockets.clear()
	for label: Label in _labels.values():
		label.hide()
	queue_redraw()
	if _items.is_empty() or size.x < 1 or size.y < 1: return
	var zoom := get_window().content_scale_factor if is_inside_tree() else 1.0
	var extra := roundi(8 * clampf(zoom - 1.0, 0.0, 0.25))
	if _items.size() == 1:
		_single(_items[0], extra)
	else:
		var gap := clampf(roundf(size.x * 0.03), 8, 18)
		var width := floorf((size.x - gap) / 2)
		var stats := _stats() if size.y >= 170 else []
		_column(Rect2(0, 0, width, size.y), _items[0], false, extra, stats)
		_column(Rect2(size.x - width, 0, width, size.y), _items[1], true, extra, stats)
	var socket := _sockets[-1]
	_rim.position = socket.position
	if _rim.size != socket.size:
		# Тот же контур, что у Finish.socket, без заливки поверх рисунка.
		var major := clampi(roundi(socket.size.x * 0.15), 6, 16)
		var rim := Finish._edge(major, 4, Color("fff8e59c"), 2)
		rim.shadow_color = Color("ffdb9138")
		rim.shadow_size = 4
		_rim.add_theme_stylebox_override("panel", rim)
		_rim.size = socket.size


# Как в gear/comparison.gd, сравниваем только одноимённые числовые свойства.
# При свободном месте и неразобранной строке не подставляем ноль.
func _stats() -> Array:
	var rows := []
	for item in _items:
		var raw: String = item.get("stat", "")
		var parts := raw.rsplit(" +", true, 1)
		var row := {"title":raw, "value":"", "ink":Art.SOFT}
		if (parts.size() == 2 and parts[0] in ["Атака", "Здоровье", "Урон"]
				and parts[1].is_valid_int() and parts[1].length() <= 18
				and not parts[1].begins_with("-") and not parts[1].begins_with("+")):
			row.title = parts[0]
			row.value = "+" + parts[1]
		rows.append(row)
	if rows[1].title.is_empty() or (not _items[0].is_empty() and rows[0].title.is_empty()): return []
	if (rows[0].title != rows[1].title or rows[0].value.is_empty() or rows[1].value.is_empty()
			or _items[1].get("comparison_changed", false)):
		return rows
	var old := int(rows[0].value)
	var next := int(rows[1].value)
	if old != next:
		for i in 2:
			var higher := old > next if i == 0 else next > old
			rows[i].ink = Finish.MINT if higher else Finish.CORAL
			rows[i].value += " ↑" if higher else " ↓"
	return rows


func _column(box: Rect2, item: Dictionary, warm: bool, extra: int, stats: Array) -> void:
	_plates.append(box)
	var prefix := "Bag" if warm else "Worn"
	# Заголовок привязан к верху, имя и редкость к низу. Между ними
	# помещается квадрат даже в низком окне с высотой карточки 126.
	var detailed := not stats.is_empty()
	var room := clampf((box.size.y - 170) / 90 if detailed else (box.size.y - 126) / 100, 0, 1)
	var margin := roundf(4 + (4 if detailed else 6) * room)
	var gap := roundf(4 + (3 if detailed else 5) * room)
	var heading := Rect2(box.position + Vector2(6, margin), Vector2(box.size.x - 12, 20 + roundf(4 * room)))
	var quality := Rect2(heading.position.x, box.end.y - margin, heading.size.x, 18 + roundf(5 * room))
	quality.position.y -= quality.size.y
	if detailed: quality.position.y -= heading.size.y + 2 * gap
	var title := Rect2(quality.position.x, quality.position.y, quality.size.x, 22 + roundf(13 * room))
	title.position.y -= title.size.y
	var side := floorf(minf(heading.size.x - 8, title.position.y - heading.end.y - 2 * gap))
	var center := Vector2(box.get_center().x, (heading.end.y + title.position.y) / 2)
	_sockets.append(Rect2((center - Vector2.ONE * side / 2).round(), Vector2.ONE * side))
	var px := 15 + roundi(3 * room) + extra
	_text(prefix + "Title", heading, "В сумке" if warm else "Надето", px, Finish.GOLD if warm else Art.SOFT)
	_name(prefix, title, item, 18 + roundi(12 * room) + extra)
	_text(prefix + "Quality", quality, item.get("quality", ""), px, Art.SOFT)
	if detailed:
		var inset := roundf(box.size.x * 0.06)
		var line := Rect2(box.position.x + inset, quality.end.y + 2 * gap, box.size.x - 2 * inset, heading.size.y)
		_stat(prefix, line, stats[int(warm)], px)


func _stat(prefix: String, box: Rect2, row: Dictionary, px: int) -> void:
	if row.title.is_empty(): return
	var field := box
	if not row.value.is_empty():
		var digits := UI.face("control").get_string_size(row.value, 0, -1, px + 1).x
		var minimum := UI.face("text").get_string_size(row.title, 0, -1, 15).x
		var amount := box
		amount.size.x = minf(digits, box.size.x - minimum - 4)
		amount.position.x = box.end.x - amount.size.x
		field.size.x -= amount.size.x + 4
		var value := _text(prefix + "StatAmount", amount, row.value, px + 1, row.ink, "control")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var label := _text(prefix + "Stat", field, row.title, px, row.ink)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


func _single(item: Dictionary, extra: int) -> void:
	_plates.append(Rect2(Vector2.ZERO, size))
	var inset := roundf(size.x * 0.05)
	var side := floorf(minf(size.y * 0.76, size.x * 0.32))
	_sockets.append(Rect2(inset, floorf((size.y - side) / 2), side, side))
	var left := side + 2 * inset
	var width := size.x - left - inset
	var owner: String = item.get("owner", "")
	var room := clampf((size.y - 126) / 100, 0, 1)
	var heading := 31 + roundi(12 * room)
	var line := 22 + roundi(5 * room)
	var gap := 6 + roundi(8 * room)
	var height := heading + line + (gap + 2 * line if not owner.is_empty() else 0)
	var top := floorf((size.y - height) / 2)
	_name("Bag", Rect2(left, top, width, heading), item, 24 + roundi(10 * room) + extra)
	_text("BagQuality", Rect2(left, top + heading, width, line), item.get("quality", ""), 17 + extra, Art.SOFT)
	if not owner.is_empty():
		var y := top + heading + line + gap
		_text("OwnerTitle", Rect2(left, y, width, line), "Владелец", 16 + extra, Finish.GOLD)
		_text("Owner", Rect2(left, y + line, width, line), owner, 18 + extra, Art.PAPER)


func _name(prefix: String, box: Rect2, item: Dictionary, px: int) -> void:
	var title: String = "Свободно" if item.is_empty() else item.get("name", "")
	var brief: String = item.get("short", "")
	if title.is_empty(): title = brief
	var rank: String = item.get("rank", "")
	var suffix := "" if rank.is_empty() or rank == "+0" else " " + rank
	var spoken := title if rank.is_empty() else title + " " + rank
	var font := UI.face("item")
	while px > 15 and font.get_height(px) > box.size.y: px -= 1
	if not brief.is_empty() and font.get_string_size(title + suffix, 0, -1, px).x > box.size.x:
		title = brief
	var label := _text(prefix + "Name", box, title + suffix, px, _art.tint(item), "item")
	label.accessibility_name = spoken
	# При сокращении заголовка ранг остаётся целиком справа от имени.
	var points := label.get_theme_font_size("font_size")
	if font.get_string_size(label.text, 0, -1, points).x <= box.size.x: return
	for count in range(mini(64, title.length() - 1), -1, -1):
		var short := title.left(count).strip_edges() + "…" + suffix
		if font.get_string_size(short, 0, -1, points).x <= box.size.x:
			label.text = short
			return


func _text(key: String, box: Rect2, value: String, px: int, color: Color, role := "text") -> Label:
	if not _labels.has(key):
		var node := Label.new()
		node.name = key
		node.mouse_filter = MOUSE_FILTER_IGNORE
		node.clip_text = true
		node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(node)
		_labels[key] = node
	var label: Label = _labels[key]
	var font := UI.face(role)
	while px > 15 and (font.get_height(px) > box.size.y or font.get_string_size(value, 0, -1, px).x > box.size.x):
		px -= 1
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if _items.size() == 2 else HORIZONTAL_ALIGNMENT_LEFT
	label.text = value
	label.accessibility_name = value
	label.position = box.position
	label.size = box.size
	label.visible = not value.is_empty()
	return label


func _draw() -> void:
	for i in _plates.size():
		var item := _items[i]
		var slot := int(item.get("slot", _items[-1].get("slot", -1)))
		var at := _sockets[i].get_center()
		var radius := _sockets[i].size.x / 2
		Finish.plate(self, _plates[i], i == _items.size() - 1)
		var prefix := "Bag" if i == _items.size() - 1 else "Worn"
		var stat: Label = _labels.get(prefix + "Stat")
		if stat and stat.visible:
			var quality: Label = _labels[prefix + "Quality"]
			var y := (stat.position.y + quality.get_rect().end.y) * 0.5
			var inset := stat.position.x - _plates[i].position.x
			draw_line(Vector2(stat.position.x, y), Vector2(_plates[i].end.x - inset, y), UI.RULE)
		Finish.socket(self, at, radius, Finish.RULE if item.is_empty() else _art.tint(item), item.is_empty())
		_art.showpiece(at, slot, item, radius - 4)
