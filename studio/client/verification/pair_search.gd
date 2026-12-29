extends "res://verification/guild_entry.gd"


func _pair_view() -> Dictionary:
	var view := _view()
	view.merge({"hero_name":"Рен","targets_enabled":true,"pairs_enabled":true,"pairs":[],"loadouts":[]})
	for i in 2:
		var empty := {"id":"none","title":"Нет","condition":"","before":"","after":"","reason":"","key":"","selected":true}
		var choice := {"id":"guard","title":"Защита","condition":"Две вещи","before":"","after":"Блок",
			"reason":"Нет обуви","key":"","selected":false,"items":["Броня",null],"missing_slot":3}
		view.pairs.append({"name":"Набор","preset":i,"choices":[empty,choice]})
		var item := {"hero_id":"4","preset":i,"previous_id":"","slot":3,"route_id":1,"difficulty":0,
			"condition":"normal","name":"Обувь","title":"Путь","percent":30,"previous":"","before":"",
			"owner":"","key":"row-%d" % i,"reason":"","repeat_reason":"","sharpen":null,"miss_three_percent":null}
		view.loadouts.append({"name":"Набор","items":[],"skills":"","targets":[item]})
	return JSON.parse_string(JSON.stringify(view))


func _run() -> void:
	_mount()
	await process_frame
	var view := _pair_view()
	menu._show_page("progress",{"home":_home(),"view":view})
	progress._lesson._all.pressed.emit()
	progress._skills.pairs_button.pressed.emit()
	var pairs = progress._pairs
	pairs._tabs[1].pressed.emit()
	pairs._choices[1].pressed.emit()
	_check(pairs.is_visible_in_tree() and pairs._apply.text == "Найти обувь" and not pairs._apply.disabled,"Только пустое место второго набора")
	pairs._apply.pressed.emit()
	var targets = progress._targets
	_check(targets.visible and targets._preset.selected == 1 and targets._slot.selected == 3 and targets._row.get("key") == "row-1" and menu.calls.is_empty(),"Фильтр без назначения")
	_escape()
	_check(pairs.visible and pairs._preset == 1 and pairs._choices[1].has_focus() and menu.calls.is_empty(),"Esc восстанавливает связку")
	var row: Dictionary = view.loadouts[1].targets[0]
	row.hero_id = "5"
	pairs._render()
	_check(pairs._apply.disabled,"Исключить чужую цель")
	row.hero_id = "4"
	row.key = ""
	pairs._render()
	_check(pairs._apply.disabled,"Пустой ключ")
	row.key = "fresh"
	pairs._render()
	pairs._apply.pressed.emit()
	targets._source.pressed.emit()
	_check(menu.calls == [{"op":"set_target","key":"fresh","stop":false}],"Только выбранная цель без отправки")
	menu.free()
	await process_frame
	if not failed:
		print("GL_PAIR_SEARCH_OK")
	quit(1 if failed else 0)
