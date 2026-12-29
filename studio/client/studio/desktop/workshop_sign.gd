extends RefCounted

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
	button.caption = "Стройка"
	button.always_label = seconds > 0
	if seconds > 0:
		button.caption += " · " + ("%d с" % (seconds - elapsed) if elapsed < seconds else "…")
	button.tooltip_text = "\n".join(lines)
	button.accessibility_name = button.tooltip_text
	button.queue_redraw()
	return seconds > 0 and elapsed >= seconds
