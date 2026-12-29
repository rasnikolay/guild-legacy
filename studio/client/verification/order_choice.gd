extends SceneTree

const Orders := preload("res://r02/map/orders.gd")
const HEROES := [{"id":"1","name":"Ира"},{"id":"2","name":"Ира"},{"id":"3","name":"Ира"}]
var _panel := Orders.new()
var _choices := []


func _initialize() -> void:
	_run.call_deferred()


# Модель ответа smith/workshop::options. Ключи непрозрачны для клиента.
func _row(id: String, key: String) -> Dictionary:
	return {"id":"escort","protected_hero_id":id,"allowed":not key.is_empty(),"key":key,
		"reason":"" if not key.is_empty() else "Недоступно","risk":"Условие","alloy":1,"plan":"plan_escort"}


func _open(rows: Array) -> Array[Button]:
	var data: Array = JSON.parse_string(JSON.stringify(rows))
	_panel.open(data, HEROES, {"title":"Путь"})
	var buttons: Array[Button] = []
	for node in _panel._list.get_children():
		if node is Button and node.text.begins_with("Охрана"):
			buttons.append(node)
	return buttons


func _check() -> String:
	var initial := _open([_row("1","a"),_row("2","b")])
	if initial.size() != 2 or not initial[0].text.contains("№1") or not initial[1].text.contains("№2"):
		return "Тёзки должны различаться по номеру"
	initial[1].pressed.emit()
	if _choices.size() != 1 or _choices[0].protected_hero_id != "2" or _choices[0].key != "b":
		return "У второго героя должен быть собственный ключ"
	_panel.invalidate()
	initial[0].pressed.emit()
	if not initial[1].disabled or not _panel._close.has_focus() or _choices.size() != 1:
		return "После изменения условий должна остаться доступна отмена"
	var current := _open([_row("1",""),_row("3","c")])
	if current.size() != 2 or not current[0].disabled or current[1].disabled:
		return "Доступность должна соответствовать новому ответу"
	initial[1].pressed.emit()
	current[0].pressed.emit()
	current[1].pressed.emit()
	if _choices.size() != 2 or _choices[1].protected_hero_id != "3" or _choices[1].key != "c":
		return "При смене участника доступен только свежий разрешённый выбор"
	var ambiguous := _open([_row("1","d"),_row("3","d")])
	if ambiguous.size() != 2 or not ambiguous[0].disabled or not ambiguous[1].disabled:
		return "Общий ключ двух разных героев недопустим"
	return ""


func _run() -> void:
	root.add_child(_panel)
	_panel.picked.connect(func(row: Dictionary) -> void: _choices.append(row))
	var failure := _check()
	_panel.queue_free()
	await process_frame
	if failure.is_empty():
		print("GL_ORDER_CHOICE_OK")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)
