extends Control

const Art := preload("res://r02/gear/art.gd")
const Finish := preload("res://r02/gear/finish.gd")
const UI := preload("res://studio/design/ui.gd")

var _art := Art.new(self)
var _items: Array[Dictionary] = []
var _plates: Array[Rect2] = []
var _sockets: Array[Rect2] = []
var _labels := {}


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(_arrange)
	hide()


func _ready() -> void:
	# Масштаб текста может измениться при прежнем размере колонки.
	get_window().size_changed.connect(_arrange)
	_arrange()


func present(worn: Dictionary, item: Dictionary, hero: String) -> void:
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


func clear() -> void:
	hide()
	accessibility_name = ""
	_items.clear()
	_arrange()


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
		_column(Rect2(0, 0, width, size.y), _items[0], false, extra)
		_column(Rect2(size.x - width, 0, width, size.y), _items[1], true, extra)


func _column(box: Rect2, item: Dictionary, warm: bool, extra: int) -> void:
	_plates.append(box)
	var prefix := "Bag" if warm else "Worn"
	# Заголовок привязан к верху, имя и редкость к низу. Между ними
	# помещается квадрат даже в низком окне с высотой карточки 126.
	var room := clampf((box.size.y - 126) / 100, 0, 1)
	var margin := roundf(4 + 6 * room)
	var gap := roundf(4 + 5 * room)
	var heading := Rect2(box.position + Vector2(6, margin), Vector2(box.size.x - 12, 20 + roundf(4 * room)))
	var quality := Rect2(heading.position.x, box.end.y - margin, heading.size.x, 18 + roundf(5 * room))
	quality.position.y -= quality.size.y
	var title := Rect2(quality.position.x, quality.position.y, quality.size.x, 22 + roundf(13 * room))
	title.position.y -= title.size.y
	var side := floorf(minf(heading.size.x - 8, title.position.y - heading.end.y - 2 * gap))
	var center := Vector2(box.get_center().x, (heading.end.y + title.position.y) / 2)
	_sockets.append(Rect2((center - Vector2.ONE * side / 2).round(), Vector2.ONE * side))
	var px := 15 + roundi(3 * room) + extra
	_text(prefix + "Title", heading, "В сумке" if warm else "Надето", px, Finish.GOLD if warm else Art.SOFT)
	_name(prefix, title, item, 18 + roundi(12 * room) + extra)
	_text(prefix + "Quality", quality, item.get("quality", ""), px, Art.SOFT)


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
	var title: String = item.get("short", "")
	if title.is_empty(): title = item.get("name", "")
	if item.is_empty(): title = "Свободно"
	var rank: String = item.get("rank", "")
	var suffix := "" if rank.is_empty() else " " + rank
	var label := _text(prefix + "Name", box, title + suffix, px, _art.tint(item), "item")
	label.accessibility_name = item.get("name", title) + suffix
	# При сокращении заголовка ранг остаётся целиком справа от имени.
	var font := label.get_theme_font("font")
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
		Finish.socket(self, at, radius, Finish.RULE if item.is_empty() else _art.tint(item), item.is_empty())
		_art.showpiece(at, slot, item, radius - 4)
