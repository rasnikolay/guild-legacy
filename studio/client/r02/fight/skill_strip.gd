extends Control

# Индекс совпадает с кодом места в skills/belt.rs. Значки не являются кнопками применения.
const NAMES := ["Пусто", "Мощный удар", "Размах", "Защитный удар", "Прикрытие", "Пробой",
		"Лечение", "Напор", "Стойкость", "Защита строя", "Сосредоточение"]
const PATHS := [
	"", # Пустое место
	"M3 21l6-6m-4-3 7 7M8 13 17 3l5-1-1 5-10 9Z",
	"M3 18Q10 1 22 5Q15 7 9 19L3 21ZM2 9Q9 1 15 2",
	"M12 2 21 6Q21 17 12 22 3 17 3 6ZM12 5V18M7 10h10",
	"M3 5l7-3 7 3v3l-8 3v7Q3 14 3 5ZM12 13l5-2 5 2q-1 6-5 9-4-3-5-9Z",
	"M4 3l7 3-4 5 5 3-3 7M20 3l-6 7 4 3-4 8M2 12h3m15 0h2",
	"M9 3h6v6h6v6h-6v6H9v-6H3V9h6Z",
	"M3 6l6 6-6 6M10 6l6 6-6 6M17 6l5 6-5 6",
	"M12 21C9 18 2 14 2 8a5 5 0 0 1 10 0 5 5 0 0 1 10 0Q22 14 12 21ZM7 12h3l2-3 2 5 2-2h1",
	"M4 8V5h16v3M2 11h5v9H2ZM10 8h4v12h-4ZM17 11h5v9h-5Z",
	"M3 12Q12 0 21 12 12 24 3 12ZM9 12a3 3 0 1 0 6 0 3 3 0 1 0-6 0M12 2v3m0 14v3",
]
const COUNT := 5
const FIRST_PASSIVE := 7
const TICKS_PER_TENTH := 6.0
const READY := Color("91ebce")
const COOLING := Color("f6cc82")
const PASSIVE := Color("baccff")
const MUTED := Color("8ba3ac")
const RIM := Color("ffdb8d")
const RIM_SECONDS := 0.21
static var _icons := {}

var _codes := PackedInt32Array()
var _tenths := PackedInt32Array()
var _rim_left := PackedFloat64Array()
var _effect_enabled := true
var _armed := false
var _stopped := ""
var _hero := ""
var _brace := 0
var _inspect := false


func _init() -> void:
	mouse_filter = MOUSE_FILTER_PASS
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_codes.resize(COUNT)
	_tenths.resize(COUNT)
	_rim_left.resize(COUNT)
	hide()


func _ready() -> void:
	set_process(false)
	visibility_changed.connect(_clear_rims)


func set_ready_effect(enabled: bool) -> void:
	_effect_enabled = enabled
	if not enabled:
		_clear_rims()


func _clear_rims() -> void:
	_armed = false
	if is_processing():
		_rim_left.fill(0.0)
		set_process(false)
		queue_redraw()


func _process(delta: float) -> void:
	_advance_rims(delta, 0)


func _advance_rims(delta: float, ended: int) -> void:
	var active := false
	for i in COUNT:
		if ended & (1 << i):
			_rim_left[i] = RIM_SECONDS
		elif _tenths[i] != 0:
			_rim_left[i] = 0.0
		else:
			_rim_left[i] = maxf(0.0, _rim_left[i] - delta)
		active = active or _rim_left[i] > 0.0
	set_process(active)
	queue_redraw()


func _rim_alpha(index: int) -> float:
	var left := _rim_left[index]
	return smoothstep(0.0, 0.04, RIM_SECONDS - left) * smoothstep(0.0, 0.16, left)


static func has_belt(row: Dictionary) -> bool:
	var build: Variant = row.get("build")
	return build is Dictionary and build.get("belt") is Array and build.belt.size() == COUNT


static func _integer(value: Variant) -> int:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= 0 and value == int(value):
		return int(value)
	return -1


static func _wait(ticks: Variant, index: int) -> int:
	if not ticks is Array or ticks.size() != COUNT:
		return -1
	var value := _integer(ticks[index])
	return ceili(value / TICKS_PER_TENTH) if value >= 0 else -1


static func _seconds(tenths: int) -> String:
	return ("%.1f" % (tenths / 10.0)).replace(".", ",")


static func summary(row: Dictionary) -> String:
	var active := 0
	var ready_count := 0
	var passive := 0
	for i in COUNT:
		var code := _integer(row.build.belt[i])
		if code < 0 or code >= NAMES.size():
			return "Часть данных недоступна"
		if code >= FIRST_PASSIVE:
			passive += 1
		elif code > 0:
			active += 1
			if _wait(row.get("slot_ticks"), i) == 0:
				ready_count += 1
	var result := "Без ожидания %d/%d" % [ready_count, active] if active else ""
	if int(row.get("brace_remaining", 0)) > 0:
		result += (" · " if active else "") + "Блок ×%d" % int(row.brace_remaining)
	elif passive:
		result += (" · " if active else "") + "Пассивных %d" % passive
	return "Все места пусты" if result.is_empty() else result


func present(row: Dictionary, finished: bool, multiple: bool) -> void:
	if not has_belt(row):
		if visible:
			accessibility_description = ""
			hide()
		return
	var status := "Зал завершён" if finished else ("Выбыл" if int(row.hp) <= 0 else "")
	var hero := str(row.hero_id)
	var brace := int(row.get("brace_remaining", 0))
	var inspect := multiple and status.is_empty()
	var changed := (not visible or _stopped != status or _hero != hero
			or _brace != brace or _inspect != inspect)
	# Ноль после неизвестного времени или при смене любого места —
	# исходное состояние. Сначала сверяем весь набор, затем зажигаем обод.
	var same := _armed and _hero == hero and _inspect == inspect and status.is_empty()
	var ended := 0
	for i in COUNT:
		var code := _integer(row.build.belt[i])
		if code >= NAMES.size():
			code = -1
		var active := code > 0 and code < FIRST_PASSIVE
		var time := _wait(row.get("slot_ticks"), i) if active else 0
		if _codes[i] != code:
			same = false
		if active and _tenths[i] > 0 and time == 0:
			ended |= 1 << i
		if _codes[i] != code or _tenths[i] != time:
			changed = true
			_codes[i] = code
			_tenths[i] = time
	if not same:
		_clear_rims()
	elif ended != 0 or (changed and is_processing()):
		_advance_rims(0.0, ended)
	if not visible:
		show()
	_armed = _effect_enabled and status.is_empty() and is_visible_in_tree()
	if not changed:
		return
	_stopped = status
	_hero = hero
	_brace = brace
	_inspect = inspect
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if inspect else CURSOR_ARROW
	accessibility_name = "Навыки героя №" + hero
	var lines := PackedStringArray()
	for i in COUNT:
		lines.append("%d. %s" % [i + 1, describe(i)])
	if brace > 0 and status.is_empty():
		lines.append("Осталось блоков %d" % brace)
	accessibility_description = "\n".join(lines)
	queue_redraw()


func describe(index: int) -> String:
	var code := _codes[index]
	if code < 0:
		return "Нет данных"
	var title: String = NAMES[code]
	if code == 0:
		return title
	if code >= FIRST_PASSIVE:
		return title + " — пассивный"
	if not _stopped.is_empty():
		return title + " — " + _stopped
	var time := _tenths[index]
	if time < 0:
		return title + " — время неизвестно"
	return title + (" — без ожидания" if time == 0 else " — " + _seconds(time) + " с")


func _get_tooltip(at: Vector2) -> String:
	var index := clampi(floori(at.x * COUNT / maxf(size.x, 1.0)), 0, COUNT - 1)
	var hint := "%s\n%d. %s" % [accessibility_name, index + 1, describe(index)]
	return hint + ("\nЩелчок — пауза и обзор героя" if _inspect else "")


static func _icon(code: int) -> Texture2D:
	if not _icons.has(code):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 24 24">'
		svg += '<path stroke="white" fill="none" stroke-width="2.35" stroke-linecap="round" stroke-linejoin="round" d="%s"/></svg>' % PATHS[code]
		var image := Image.new()
		if image.load_svg_from_string(svg) != OK:
			return null
		image.generate_mipmaps()
		_icons[code] = ImageTexture.create_from_image(image)
	return _icons[code]


func cell(index: int) -> Rect2:
	var left := roundf(index * size.x / COUNT)
	var right := roundf((index + 1) * size.x / COUNT)
	return Rect2(left, 0, right - left - 1, size.y)


func _number(at: Rect2, value: String, tint: Color) -> void:
	var font := get_theme_default_font()
	var px := roundi(14 * clampf(get_window().content_scale_factor, 1.0, 1.25))
	var extent := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	# В узкой строке сохраняем десятые доли секунды. Не обрезаем разряды границей ячейки.
	var fit := Vector2(minf(1.0, at.size.x / maxf(1.0, extent.x)), minf(1.0, at.size.y / maxf(1.0, extent.y)))
	var baseline := at.get_center() + Vector2(-extent.x, font.get_ascent(px) - font.get_descent(px)) * fit * 0.5
	draw_set_transform(baseline, 0.0, fit)
	draw_string(font, Vector2.ZERO, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	for i in COUNT:
		var box := cell(i)
		var code := _codes[i]
		var wait := _tenths[i]
		var passive := code >= FIRST_PASSIVE
		var tint := PASSIVE if passive else (READY if wait == 0 else COOLING)
		if code <= 0 or not _stopped.is_empty():
			tint = MUTED
		draw_rect(box, Color("0c1a25"))
		draw_rect(box.grow(-0.5), Color(tint, 0.35), false, 1)
		if _rim_left[i] > 0.0:
			var glow := _rim_alpha(i)
			draw_rect(box.grow(-1.6), Color(RIM, 0.19 * glow), false, 2.2, true)
			draw_rect(box.grow(-0.85), Color(RIM, 0.93 * glow), false, 1.25, true)
		if code <= 0:
			_number(box, "—" if code == 0 else "?", tint)
			continue
		var side := 16.0 if box.size.x < 50.0 else 21.0
		var icon := _icon(code)
		if icon:
			var image := Rect2(box.position.x + 2, (size.y - side) / 2, side, side)
			draw_texture_rect(icon, image, false, tint)
		var rest := Rect2(box.position.x + side + 2, 1, box.size.x - side - 4, size.y - 2)
		var mid := rest.get_center()
		if passive:
			var curve := PackedVector2Array()
			for j in 33:
				var rad := TAU * j / 32
				curve.append(mid + Vector2(6.6 * cos(rad), 3.4 * sin(rad * 2)))
			draw_polyline(curve, tint, 1.65, true)
		elif not _stopped.is_empty():
			_number(rest, "–", tint)
		elif wait == 0:
			draw_polyline(PackedVector2Array([
				mid + Vector2(-5, 0), mid + Vector2(-1, 4), mid + Vector2(6, -4),
			]), tint, 2, true)
		else:
			var text := _seconds(wait) if wait > 0 else "?"
			_number(rest, text + "с" if wait > 0 and box.size.x >= 50.0 else text, tint)
