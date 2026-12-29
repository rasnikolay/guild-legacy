extends "res://verification/founder_entry.gd"

var residents := preload("res://places/a/residents.gd").new()


func _account_for(id: String) -> Dictionary:
	var data := _yard("brace_hit",true,true)
	data.hero_id = id
	data.revision = "19"
	data.gold = "60"
	data.metal = "6"
	data.yard.heroes = [{"hero_id":"4","free":true,"brace_capacity":1},{"hero_id":"5","free":true}]
	data.practice = null
	if id == "4":
		data.practice = {"hero_id":id,"skill_title":"Защитный удар","uses":"12","required_uses":12,
			"cost":{"gold":60,"metal":6},"effect":"Два заряда","reason":"","missing_level":0,
			"missing_uses":0,"missing_xp":0,"return_step":{"hero_id":id,"id":"defense","status":"ready",
				"kind":"skill","action_id":"guild_drill","title":"Учения гильдии","reached":true}}
	return data


func _fresh_view(data: Dictionary) -> Dictionary:
	var view := _view()
	view.skills.secondary = "brace_hit"
	view.skills.mastery.brace_hit = "12"
	for row in view.skills.actions:
		if row.id == "guild_drill":
			row.gold = 60
			row.metal = 6
			row.available = true
			row.key = "fresh"
			row.title = data.practice.return_step.title
		if row.id in ["sweep","brace_hit"]:
			row.selected = row.id == "brace_hit"
	view.path = {"hero_id":"4","id":"defense","skill":"brace_hit","effect":data.practice.effect,
		"return_step":data.practice.return_step,"next":{"id":"guild_drill","cost":data.practice.cost,"available":true}}
	return view


func _run() -> void:
	_mount()
	menu.add_child(form)
	form.hide()
	root.add_child(residents)
	var yard = menu.get_node("Home")
	yard.heroes.requested.connect(menu._send)
	yard.requested.connect(menu._navigate)
	await process_frame
	var data := _account_for("4")
	menu._show_page("home",{"home":data})
	yard._menu.pressed.emit()
	var button: Button = yard._buttons.practice
	for id in ["5","4"]:
		yard.heroes._choose(1 if id == "5" else 0)
		_check(menu.calls.back().get("id") == id,"Выбор по номеру")
		_reply("home",_account_for(id),{})
		residents.present(menu.snapshot.yard.heroes,false,0.0,menu.snapshot.hero_id)
		_check(button.is_visible_in_tree() == (id == "4") and residents._chosen == residents._placements[id],"Кольцо и действие текущего героя")
	_check(button.accessibility_name.contains("60 зол.") and residents._brace_capacity[residents._chosen] == 1,"Цена до личного выбора")
	for line in yard._practice_lines:
		var font: Font = line.get_theme_font("font")
		var points: int = line.get_theme_font_size("font_size")
		_check(font.get_string_size(line.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x <= line.size.x,"Строка помещается во дворе")
	button.button_down.emit()
	var changed: Dictionary = JSON.parse_string(JSON.stringify(data))
	changed.revision = "20"
	menu._settled({"ok":true,"page":"run_ack","home":changed})
	button.pressed.emit()
	_check(menu.calls.size() == 2,"Отказ прежнего нажатия после изменения")
	button.button_down.emit()
	button.pressed.emit()
	_check(menu.calls.back() == {"op":"progress"},"Сначала обновить развитие")
	var view := _fresh_view(changed)
	_reply("progress",changed,view)
	_check(menu.calls.back() == {"op":"skill_preview","key":"fresh"},"Только проверка со свежим ключом")
	view.skill_offer = {"title":"Учения гильдии","key":"pay","effect":"Выбор отдельно","gold":60,"metal":6}
	_reply("progress",changed,view)
	menu.pending = "settle"
	_check(progress._skills._commit.is_visible_in_tree() and not progress._skills._commit.disabled,"Подтверждение доступно до ответа")
	progress._skills._commit.pressed.emit()
	_check(menu._after_settle == {"op":"confirm","key":"pay"} and menu.calls.size() == 4,"Подтверждение ждёт результата зала")
	changed.revision = "21"
	_reply("run_ack",changed,{})
	_check(menu._after_settle.is_empty() and menu.pending == "progress","Очередь снята, запрошен пересчёт")
	_check(menu.calls.size() == 5 and menu.calls.back() == {"op":"progress"} and progress._skills._offer.is_empty(),"Отменить подтверждение до пересчёта")
	residents.free()
	menu.free()
	await process_frame
	if not failed:
		print("GL_PRACTICE_ENTRY_OK")
	quit(1 if failed else 0)
