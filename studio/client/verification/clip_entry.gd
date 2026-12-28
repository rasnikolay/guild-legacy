extends "res://verification/repeat_paths.gd"

const Frames := preload("res://r02/map/clip_frames.gd")
const TEAM := ["1","","","",""]


func _frames(room: int, second: bool) -> Array:
	var frames := [{"tick":0,"events":[],"finished":false,"selected":1,"room":room,
		"route_id":3,"difficulty":0,"scene_id":3,"heroes":[{"actor_id":0,"slot":0,"hero_id":"1",
		"hp":40,"max_hp":40,"equipment":{},"selected":1,"brace_remaining":1}],
		"targets":[{"id":1,"hp":28,"max_hp":28,"shield":0,"max_shield":0},
		{"id":4,"hp":28,"max_hp":28,"shield":0,"max_shield":0}]}]
	for tick in range(1,88):
		frames.append({"tick":tick,"events":[],"finished":false})
	var contact := {"kind":"contact","action_id":5,"actor_id":0,"victim_id":1,"attack":"brace_hit" if second else "sweep",
		"tick":76,"start_tick":60,"contact_tick":76,"damage":8,"hp":20}
	frames[77].events = [contact]
	frames[77].targets = [{"id":1,"hp":20},{"id":4}]
	if not second:
		var other := contact.duplicate()
		other.merge({"victim_id":4,"damage":5,"hp":23},true)
		frames[77].events.append(other)
		frames[77].targets[1].hp = 23
	else:
		frames[81].heroes = [{"actor_id":0,"hp":39,"brace_remaining":null}]
		frames[81].events = [{"kind":"contact","action_id":6,"actor_id":1,"victim_id":0,"attack":"counter",
			"tick":80,"start_tick":61,"contact_tick":80,"damage":1,"blocked":2,"raw_damage":3,"hp":39}]
	return frames


func _answer(room: int) -> Dictionary:
	var rows := []
	for i in 2:
		rows.append({"preset":i,"reason":"","name":"Вариант","items":[],"skills":"","role":{"title":"Роль %d" % i,"effect":"Пример"},
			"preview":{"max_hp":40,"group":8,"shielded":8,"opening":{"targets":2,"shield":0}}})
	return JSON.parse_string(JSON.stringify({"hero_id":"1","room":room,"route_id":3,"difficulty":0,"sets":rows,
		"clip":{"room":room,"key":"fresh","slots":TEAM,"left":_frames(room,false),"right":_frames(room,true)}}))


func _press(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event,true)


func _limits() -> bool:
	var request := {"key":"fresh","hero_id":"1","room":1,"slots":TEAM}
	var view := _answer(1)
	var streams := Frames.read(view,request,Vector2i(3,0))
	if streams.size() != 2 or streams[1][81].heroes[0].has("brace_remaining") or streams[1][80].heroes[0].hp != 40:
		return false
	if Frames.interval(streams[0],76,80).events.size() != 2 or not Frames.interval(streams[0],87,91).is_empty():
		return false
	for field in ["key","slots","room","right"]:
		var changed := view.duplicate(true)
		changed.clip.erase(field)
		if not Frames.read(changed,request,Vector2i(3,0)).is_empty():
			return false
	view.clip.right[81].heroes[0].actor_id = 101
	return Frames.read(view,request,Vector2i(3,0)).is_empty()


func _entry() -> bool:
	var view := _view()
	view.company.slots = TEAM
	view.compare_enabled = true
	view.selected = 3
	view.routes[0].merge({"id":3,"scene_id":3,"key":"fresh","openings":[]},true)
	_map.present(view)
	_map.get_node("%Company").pressed.emit()
	var party = _map._party
	if not party._compare.is_visible_in_tree() or party._compare.disabled:
		return false
	party._compare.pressed.emit()
	var page = _map._comparison
	if _calls.size() != 1 or _calls[0].op != "compare_sets" or _calls[0].hero_id != "1":
		return false
	var plain := _answer(1)
	plain.erase("clip")
	_map.receive_comparison(plain)
	if page._play.visible or page._columns[0].get_parsed_text().is_empty():
		return false
	page._rooms[1].pressed.emit()
	_map.receive_comparison(_answer(2))
	if not page._play.is_visible_in_tree():
		return false
	page._play.pressed.emit()
	var player = page._player
	player._rate.pressed.emit()
	for i in 20:
		player._physics_process(0.0)
	_press(KEY_SPACE)
	player._physics_process(0.0)
	if not player._paused or player._tick != 80 or not player._caption.text.contains("№4 · урон 5"):
		return false
	_press(KEY_RIGHT)
	if player._active != 1 or player._fields[1]._last_snapshot != 80 or not player._tabs[1].has_focus() or page._request.room != 2:
		return false
	_press(KEY_SPACE)
	for i in 3:
		player._physics_process(0.0)
	if player._tick != 87 or player.is_physics_processing() or not player._caption.text.contains("блок 2"):
		return false
	_press(KEY_ESCAPE)
	if not page._columns[1].has_focus() or player.visible or _calls.size() != 2:
		return false
	page._play.pressed.emit()
	page.invalidate("Обновите карту")
	return not player.visible and not page._play.visible and page._back.has_focus() and _calls.size() == 2


func _run() -> void:
	root.add_child(_map)
	_map.show()
	_map.party_requested.connect(func(command): _calls.append(command))
	await process_frame
	if not _limits():
		push_error("Не совпадают границы пары или события интервала")
	elif not _entry():
		push_error("Проверить вход из строя, паузу, вкладку и возврат")
	else:
		print("GL_CLIP_ENTRY_OK")
		quit()
		return
	quit(1)
