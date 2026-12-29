extends RefCounted

const UI := preload("../design/ui.gd")
const FRAME := preload("../construction/scaffold.svg")
const TIMBER := Color("a87046")
const MASONRY := Color("697681")
const SHADOW := Color("14202b")

var index := 0
var seconds := 0
var _works := []
var _received := 0
var _elapsed := -1


func present(button: Button, lands: Dictionary) -> void:
	var rows: Variant = lands.get("works")
	button.visible = rows is Array and rows.size() == 2
	if not button.visible:
		_works = []
		return
	if is_same(rows, _works): return
	_works = rows
	_received = Time.get_ticks_msec()
	_elapsed = -1
	index = 0 if not rows[0].built else 1
	seconds = 0
	for work in rows:
		if work.remaining_secs > 0 and (seconds == 0 or work.remaining_secs < seconds):
			index = int(work.index)
			seconds = int(work.remaining_secs)
	advance(button)


# Обратный отсчёт только поясняет снимок. В нуле ждём свежую выдачу works,
# не меняем ни готовность, ни производство на клиенте.
func advance(button: Button) -> bool:
	if _works.is_empty(): return false
	var elapsed := floori((Time.get_ticks_msec() - _received) / 1000.0)
	if elapsed == _elapsed or (seconds == 0 and _elapsed >= 0): return false
	_elapsed = elapsed
	var lines := PackedStringArray(["Стройка"])
	for work in _works:
		var status := "Готово" if work.built else "Можно осмотреть"
		if work.remaining_secs > 0:
			var left := int(work.remaining_secs) - elapsed
			status = "%d с" % left if left > 0 else "Проверяем…"
		lines.append("%s · %s" % [work.name, status])
	button.tooltip_text = "\n".join(lines)
	button.accessibility_name = button.tooltip_text
	button.queue_redraw()
	return seconds > 0 and elapsed >= seconds


func paint(button: Button) -> void:
	if _works.is_empty(): return
	var area: Rect2 = button.facade
	var gold := UI.FOCUS if button.has_focus() or button.is_hovered() else UI.GOLD
	var unit := minf(area.size.x / 110.0, area.size.y / 78.0)
	button.draw_set_transform(Vector2(area.size.x / 2, -2), 0, Vector2.ONE * unit)
	# Каменный цоколь и два пролёта. Каждый получает крышу по своей выдаче built.
	button.draw_rect(Rect2(-52,-13,104,13), SHADOW)
	for i in 6:
		button.draw_rect(Rect2(-50+i*17,-11,15,9), MASONRY)
	for i in 2:
		var x := -48 + 48 * i
		if not _works[i].built: continue
		button.draw_rect(Rect2(x,-50,46,37), TIMBER if i == 0 else MASONRY)
		button.draw_rect(Rect2(x+12,-42,21,29), SHADOW)
		button.draw_rect(Rect2(x+15,-39,15,10), gold)
		button.draw_colored_polygon(PackedVector2Array([Vector2(x-4,-50),Vector2(x+23,-72),
			Vector2(x+50,-50)]), Color("4c6b7c"))
		button.draw_polyline(PackedVector2Array([Vector2(x-4,-50),Vector2(x+23,-72),
			Vector2(x+50,-50)]), gold, 2, true)
	if not _works[0].built or not _works[1].built:
		var rect := Rect2(-55,-74,110,66)
		if _works[0].built or _works[1].built:
			rect = Rect2(0 if _works[0].built else -54,-60,54,49)
		button.draw_texture_rect(FRAME, rect, false)
	button.draw_set_transform(Vector2.ZERO)
	if seconds == 0: return
	var caption := "%d с" % (seconds - _elapsed) if seconds > _elapsed else "…"
	var font := UI.face("number")
	var points := clampi(button.get_theme_font_size("font_size"), 18, 26)
	var extent := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, points)
	var pos := (area.get_center() - extent / 2).round()
	button.draw_rect(Rect2(pos, extent).grow(4), UI.DARK)
	button.draw_rect(Rect2(pos, extent).grow(4), gold, 1)
	button.draw_string(font, pos + Vector2(0, font.get_ascent(points)), caption, HORIZONTAL_ALIGNMENT_LEFT,
		-1, points, gold)
