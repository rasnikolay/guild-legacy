extends SceneTree

const Comparison := preload("res://r02/map/comparison.gd")
const Strip := preload("res://r02/insignia/party_strip.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var panel := Comparison.new()
	root.add_child(panel)
	var sent := []
	panel.requested.connect(func(request: Dictionary): sent.append(request))
	var route := {"id":1, "difficulty":0, "title":"Путь", "condition":"normal", "key":"key"}
	var slots := ["", "4", "", "7", ""]
	var hero := {"id":"4", "name":"А"}
	var sets := []
	for preset in [1, 0]:
		sets.append({"name":"Набор", "preset":preset, "skills":"", "items":[],
			"preview":{"group":8, "max_hp":30, "shielded":8, "opening":{"targets":2, "room":1, "shield":0},
				"sweep":{"hero_id":"4", "tick":76, "hits":[{"victim_id":1, "damage":6, "hp":0},
					{"victim_id":2, "damage":6, "hp":3}]}}})
	var view := {"hero_id":"4", "route_id":1, "difficulty":0, "room":1, "sets":sets}
	panel.open(route, slots, hero, 1, "", false, false, true)
	panel.receive(view, "", slots)
	panel._watch[1].pressed.emit()
	var expected: Dictionary = sent[0].duplicate(true)
	expected.watch_preset = 0
	if sent.size() != 2 or sent[1] != expected or sent[0].has("watch_preset"):
		_fail("Выбор должен отправить номер набора, сохранив зал, героя и строй")
		return
	view.watched_preset = 0
	panel.receive(view, "", slots)
	if not panel._watch[1].disabled or panel._watch[0].disabled or not panel._watch[1].text.contains("Выбрано"):
		_fail("Нулевой номер должен подтверждаться именно в своей колонке")
		return
	panel._watch[0].pressed.emit()
	view.erase("watched_preset")
	panel.receive(view, "", slots)
	if sent.back().get("watch_preset") != 1 or not panel._note.text.contains("не подтверждён"):
		_fail("Ответ без привязки не должен подтверждать выбор")
		return
	panel._rooms[1].pressed.emit()
	if sent.back().has("watch_preset") or sent.back().room != 2 or panel._watch[0].visible:
		_fail("Смена зала должна снять выбор")
		return
	if panel.receive(view, "", slots):
		_fail("Ответ прежнего зала не должен восстанавливать выбор")
		return
	panel.open(route, slots, hero, 1, "", false)
	view.watched_preset = 1
	panel.receive(view, "", slots)
	if panel._watch[0].visible or panel._watch[1].visible:
		_fail("Старая карта не должна предлагать неподдерживаемое действие")
		return
	if not _same_party(slots):
		_fail("Итог должен сохранять гербы отряда без остальных героев двора")
		return
	print("sweep_watch OK")
	quit(0)


func _same_party(slots: Array) -> bool:
	var strip := Strip.new()
	strip.present(slots, ["1", "4", "7"], -1, false, false)
	var before := strip._members.duplicate()
	strip.present(["7", "", "", "4", ""], [], -1, false, true)
	before.reverse()
	var same := before.size() == 2 and before[0] != before[1] and before == strip._members
	strip.free()
	return same


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
