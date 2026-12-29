extends "res://verification/founder_entry.gd"


func _account(move := "", revision := "7") -> Dictionary:
	var home := _yard("brace_hit",true,true)
	home.campaign_id = "1"
	home.revision = revision
	home.hero_id = "5"
	for row in home.heroes:
		row.role.active_specialty = ""
		row.role.effect = "Описание роли героя"
	var ids := ["cover","mend"]
	ids.erase(move)
	home.briefing = {"title":"Глава","text":"Обычная строка","stage":"complete",
		"lesson":{"training":true,"watch":true,"infirmary":true,"action_ids":[]},
		"help":{"text":"Вопрос","heroes":{"4":{"selected":"mend","action_ids":["cover"]},
			"5":{"selected":move,"action_ids":ids}}}}
	return home


func _options_view(move := "brace_hit", offer := "") -> Dictionary:
	var view := _lesson_view(true,"",move)
	view.hero_id = "5"
	view.focus_enabled = false
	view.support_enabled = true
	view.options_enabled = true
	view.reactions_enabled = true
	view.reserves_enabled = true
	view.skills.merge({"passive":"vigor","branch":"defense","reserve":"sweep" if move == "brace_hit" else "none",
		"reaction":"defense" if move == "brace_hit" else "none"},true)
	for id in ["cover","mend","reserve_sweep","reaction_defense"]:
		var row: Dictionary = view.skills.actions[1].duplicate(true)
		var primary: bool = id in ["cover","mend"]
		row.erase("role_after")
		row.category = "secondary" if primary else id.get_slice("_",0)
		row.id = id
		row.selected = move == id if primary else move == "brace_hit"
		row.available = not row.selected
		row.title = id
		row.effect = "Эффект " + id
		row.key = id if row.available else ""
		view.skills.actions.append(row)
		if id == offer:
			view.skill_offer = {"id":id,"hero_id":"5","title":id,"effect":row.effect,"key":"accept","gold":0,"metal":0}
	return view


func _choose_help(id: String) -> void:
	menu.calls.clear()
	menu._show_page("home",{"home":_account()})
	var yard = menu.get_node("Home")
	yard._show_briefing()
	var card = yard._briefing
	_check(card.body.get_parsed_text().contains("Вопрос") and not card.body.get_parsed_text().contains("Обычная строка"),
		"Для героя с альтернативой вопрос заменяет обычную строку")
	var button: Button = card.route if id == "cover" else card.other
	button.button_down.emit()
	button.pressed.emit()
	_check(menu.calls == [{"op":"progress"}],"Сначала перечитать героя и доступные действия")
	_reply("progress",_account(),_options_view())
	_check(menu.calls == [{"op":"progress"},{"op":"skill_preview","key":id}],"Проверить выбранный приём")


func _set_view(first: String, second: String, offer := "") -> Dictionary:
	var view := _options_view(first, offer)
	view.battle_set = {"hero":"5","locked":"","slots":["power_strike",first,second,"vigor",""],
		"reserve":"","reaction":false,"skills":[],"key":"set","name":"А"}
	for row in view.skills.actions:
		if row.id == second:
			row.selected = true
			row.available = false
			row.key = ""
	return view


func _samples() -> Array:
	var result := []
	for second in ["cover","brace_hit"]:
		var id := "mend" if second == "cover" else "cover"
		var home := _account("cover" if second == "cover" else "")
		var updated := _account(id, "8")
		if second == "cover":
			updated.briefing.help.heroes.erase("5")
		result.append([{"home":home,"view":_set_view("sweep",second)},
			{"home":home,"view":_set_view("sweep",second,id)},{"home":updated,"view":_set_view(id,second)}])
	return result


func _multiple(rows: Array, change := "") -> void:
	var id: String = rows[1].view.skill_offer.id
	var key: String = rows[1].view.skill_offer.key
	menu.calls.clear()
	menu._show_page("home",{"home":rows[0].home})
	var yard = menu.get_node("Home")
	yard._show_briefing()
	var card = yard._briefing
	var button: Button = card.route if id == "cover" else card.other
	button.button_down.emit()
	button.pressed.emit()
	_reply("progress",rows[0].home,rows[0].view)
	if menu.calls.is_empty() or menu.calls.back().op != "skill_preview":
		_check(false,"Приём во втором месте должен учитывать все выбранные строки")
		return
	_reply("progress",rows[1].home,rows[1].view)
	progress._skills._commit.pressed.emit()
	_check(menu.calls.back() == {"op":"confirm","key":key},"Подтверждение должно использовать новое предложение")
	var updated: Dictionary = rows[2].home
	var view: Dictionary = rows[2].view
	match change:
		"slot":
			view.battle_set.slots[2] = ""
		"position":
			view.battle_set.slots[4] = view.battle_set.slots[2]
			view.battle_set.slots[2] = ""
		"reserve":
			view.skills.reserve = "sweep"
			view.battle_set.reserve = "sweep"
		"reaction":
			view.skills.reaction = "defense"
			view.battle_set.reaction = true
		"complete":
			updated.briefing.erase("help")
	_reply("progress",updated,view)
	_check(menu.calls.back() == {"op":"home"},"После ответа открыть свежую карточку")
	if change == "revision":
		updated.revision = str(int(updated.revision) + 1)
	_reply("home",updated,{})
	_check(card.visible and card._hint.visible and card._hint.text.contains("Приём выбран") == (change in ["","complete"]),
		"Показывать успех только после сверки всей панели и новой ревизии")
	if change.is_empty() and id == "mend":
		_check(card.back.has_focus(),"Без новых вариантов должен оставаться доступен возврат")


func _run() -> void:
	_mount()
	menu.add_child(form)
	form.hide()
	var card = menu.get_node("Home")._briefing
	card.help_requested.connect(menu._help_requested)
	await process_frame
	_choose_help("mend")
	_reply("progress",_account(),_options_view("brace_hit","mend"))
	var skills = progress._skills
	_check(skills._preview.has_focus() and skills._detail.text.contains("Снимется резерв")
		and skills._detail.text.contains("Снимется реакция"),"Перед подтверждением видны обе потери")
	_escape()
	_check(menu.calls.back() == {"op":"home"} and menu.calls.size() == 3,"Esc без подтверждения")
	_reply("home",_account(),{})
	_check(card.visible and card._hero_id == "5" and card.other.has_focus(),"Возврат к тому же герою и действию")
	for field in ["revision","offer","busy","reserve","cost"]:
		_choose_help("cover")
		var home := _account()
		var view := _options_view("brace_hit","cover")
		match field:
			"revision": home.revision = "8"
			"offer": view.skill_offer.hero_id = "4"
			"busy": home.heroes[1].busy_reason = "Занят"
			"reserve": view.skills.reserve = "none"
			"cost": view.skill_offer.metal = 0.1
		_reply("progress",home,view)
		_check(menu.calls.back() == {"op":"home"} and menu.calls.size() == 3,"Отклонить изменение · " + field)
		_reply("home",home,{})
		_check(card.visible and card._hint.visible and card._hint.text.contains("изменились"),"Показать отказ · " + field)
	_choose_help("cover")
	_reply("progress",_account(),_options_view("brace_hit","cover"))
	menu.pending = "settle"
	skills._commit.pressed.emit()
	var changed := _account("","8")
	_check(menu._after_settle == {"op":"confirm","key":"accept"},"Подтверждение должно ждать ответа")
	_reply("run_ack",changed,{})
	_check(menu.calls.size() == 3 and menu.calls.back() == {"op":"home"} and menu._after_settle.is_empty(),
		"Завершение соседнего зала снимает отложенное подтверждение")
	_reply("home",changed,{})
	_choose_help("cover")
	_reply("progress",_account(),_options_view("brace_hit","cover"))
	skills._commit.pressed.emit()
	_check(menu.calls.back() == {"op":"confirm","key":"accept"},"Только явное подтверждение")
	var updated := _account("cover","8")
	_reply("progress",updated,_options_view("cover"))
	_reply("home",updated,{})
	_check(card.visible and card.route.disabled and not card.other.disabled and card._hint.text.contains("№5")
		and menu.snapshot.briefing.help.heroes["4"].selected == "mend","Смена для №5 оставляет приём №4")
	var down := InputEventKey.new()
	down.keycode = KEY_DOWN
	down.pressed = true
	menu.get_node("Home")._input(down)
	_check(card.other.has_focus(),"Стрелка вниз должна пропускать уже выбранный приём")
	for rows in _samples():
		_multiple(rows)
	for change in ["slot","position","revision","reserve","reaction","complete"]:
		_multiple(_samples()[0],change)
	menu.free()
	if not failed:
		print("GL_HELP_ENTRY_OK")
	quit(1 if failed else 0)
