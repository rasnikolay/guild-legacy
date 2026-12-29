extends SceneTree

# Ввод через viewport и искусственные ответы, без записи кампании.
const EFFECT := "Размах по двум врагам без щитов · 5 + 2 → 5 + 5, если хватает здоровья. Против одного не срабатывает. Смена ветви бесплатна. Текущая реакция снимется."
var page = preload("res://r02/progress/progress.tscn").instantiate()
var sent := []
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event,true)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _home(paid: bool, hero := "4") -> Dictionary:
	var heroes := []
	for id in ["4","5"]:
		heroes.append({"id":id,"name":"Рен","level":"5","attack":"5","health":"30","busy_reason":"",
			"role":{"id":"sweeper","title":"Рубака","guild_role":"Участник гильдии"}})
	return {"hero_id":hero,"heroes":heroes,"yard":{"heroes":[{"hero_id":"4","equipment":{"shapes":{"blade":"d"}}}]},
		"gold":"5" if paid else "65","metal":"2" if paid else "8"}


func _view(paid: bool, offer := "", uses := 12, selected := false) -> Dictionary:
	var view := {"hero_id":"4","skills":{"training":true,"guild_drill":paid,"secondary":"sweep",
		"branch":"assault" if selected else "","mastery":{"basic":"1","power_strike":"1","sweep":str(uses)},"actions":[]},
		"path":{"hero_id":"4","id":"rally","alternatives":[
			{"hero_id":"4","id":"assault","uses":uses,"level":5,"milestones":[
				{"id":"assault","level":5,"uses":12,"missing_level":0,"missing_uses":12-uses}]}]}}
	for id in ["training","sweep","brace_hit","guild_drill","assault"]:
		var guild: bool = id == "guild_drill"
		var branch: bool = id == "assault"
		var active: bool = paid if guild else (selected if branch else id in ["training","sweep"])
		var available: bool = not active and (not branch or (paid and uses >= 12))
		var row := {"id":id,"title":"Натиск" if branch else id,"selected":active,"available":available,
			"key":"fresh-" + id if available else "","gold":60 if guild else 0,"metal":6 if guild else 0,
			"condition":"Условие","reason":"","source":"","missing_gold":0,"missing_metal":0,
			"effect":EFFECT if branch and not selected else "Эффект","all_of":["guild_drill"] if branch else ["training"],
			"category":"branch" if branch else ("guild" if guild or id == "training" else "secondary")}
		if branch and not selected:
			row.sweep_pair = {"before":[5,2],"after":[5,5]}
		view.skills.actions.append(row)
		if id == offer:
			view.skill_offer = {"title":row.title,"effect":row.effect,"gold":row.gold,"metal":row.metal,"key":"confirm-" + id}
	return view


func _start(view: Dictionary, home: Dictionary) -> void:
	page.hide()
	page.show()
	sent.clear()
	page.present(view,home)
	_expect(page._lesson._branch_link.has_focus(),"Вход с портрета")
	_key(KEY_ENTER)


func _payment() -> void:
	var lesson = page._lesson
	_start(_view(false),_home(false))
	_expect(lesson._drill.guild.has_focus() and lesson._portrait._figure.visible and page.current_skill() == "","Фокус на цене учений")
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_expect(lesson._drill.mastery.has_focus() and sent.is_empty(),"Владение только для осмотра")
	_key(KEY_UP)
	_key(KEY_ENTER)
	lesson._drill.guild.pressed.emit()
	_expect(sent == [{"op":"skill_preview","key":"fresh-guild_drill"}],"Одна проверка общей цены")
	page.present(_view(false,"guild_drill"),_home(false))
	_expect(lesson._cancel.has_focus() and lesson._drill.result.disabled and lesson._cost.text.contains("5 золота")
		and lesson._cost.text.contains("2 металла"),"Отмена и остаток казны")
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_expect(sent.slice(1) == [{"op":"confirm","key":"confirm-guild_drill"}],"Одно подтверждение оплаты")
	var paid := _view(true)
	paid.follow_up = {"hero_id":"4","research_id":"guild_drill","action_ids":["assault"],"reason":"","saves":[]}
	page.present(paid,_home(true))
	lesson._drill.guild.pressed.emit()
	_expect(lesson._drill.result.has_focus() and sent.size() == 2,"После оплаты только личный выбор")
	_key(KEY_ENTER)
	_expect(sent.slice(2) == [{"op":"skill_preview","key":"fresh-assault"}],"Проверка по свежему ключу")
	page.present(_view(true,"assault"),_home(true))
	await process_frame
	_expect(lesson._cancel.has_focus() and lesson._note.text == EFFECT and
		lesson._note.get_visible_line_count() >= lesson._note.get_line_count() and lesson._note.get_rect().end.y < 623,
		"Полный текст предупреждения и фокус на отмене")
	_key(KEY_ESCAPE)
	_expect(sent.slice(3) == [{"op":"progress"}],"Esc не должен применять личный выбор")
	var again := _view(true)
	again.skills.actions[-1].key = "next"
	page.present(again,_home(true))
	_expect(lesson._drill.result.has_focus() and lesson._drill._values[1].text == "2 → 5","Возврат к ветви")
	_key(KEY_ENTER)
	_expect(sent.slice(4) == [{"op":"skill_preview","key":"next"}],"Повторная примерка без покупки")
	page.present(_view(true,"assault"),_home(true))
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	page.present(_view(true,"",12,true),_home(true))
	_key(KEY_ENTER)
	_expect(sent.slice(5) == [{"op":"confirm","key":"confirm-assault"}] and not lesson._apply.visible
		and lesson._portrait._role.text == "Рубака" and lesson._drill._values[1].text.is_empty(),"Применённый выбор не предлагает повторную смену")
	_key(KEY_ESCAPE)
	_expect(lesson._branch_link.has_focus(),"Возврат на портрет")


func _threshold() -> void:
	_start(_view(true,"",11),_home(true))
	_key(KEY_ENTER)
	_expect(sent.is_empty() and not page._lesson._apply.visible,"Владения 11 недостаточно")
	page.present(_view(true),_home(true))
	_key(KEY_ENTER)
	_expect(sent == [{"op":"skill_preview","key":"fresh-assault"}],"При 12 доступна проверка")


func _owner() -> void:
	_start(_view(false),_home(false))
	_key(KEY_ENTER)
	var other := _view(false,"guild_drill")
	other.hero_id = "5"
	page.present(other,_home(false,"5"))
	_expect(page._lesson._stale and not page._lesson._drill.visible and page._lesson._offer.is_empty(),
		"Тёзка не должен получить предложение прежнего героя")


func _balance() -> void:
	var home := _home(false)
	_start(_view(false),home)
	_key(KEY_ENTER)
	page.present(_view(false,"guild_drill"),home)
	home.gold = "66"
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_expect(sent.size() == 1 and page._lesson._stale,"Изменение казны требует новой проверки")


func _follow() -> void:
	_start(_view(false),_home(false))
	var changed := _view(true)
	changed.follow_up = {"hero_id":"5","research_id":"guild_drill","action_ids":["assault"],"reason":"","saves":[]}
	page.present(changed,_home(true))
	page._lesson._drill.result.pressed.emit()
	_expect(sent.is_empty() and page._lesson._stale,"Нельзя продолжить по чужой подсказке")


func _legacy() -> void:
	var view := _view(true)
	view.erase("path")
	view.skills.actions[-1].erase("sweep_pair")
	_start(view,_home(true))
	var board = page._lesson._drill
	_expect(board._uses.text == "Размах 12" and board._values[1].text.is_empty(),"Без данных только текущее владение")


func _list() -> void:
	_start(_view(true),_home(true))
	page._lesson._all.pressed.emit()
	_expect(page._skills._drill_link.is_visible_in_tree(),"Переход из списка")
	page._skills._drill_link.pressed.emit()
	_key(KEY_ESCAPE)
	_expect(page._skills.visible and page.current_skill() == "assault" and sent.is_empty(),"Возврат на тот же пункт")


func _fresh_list(changed: bool) -> void:
	_start(_view(true),_home(true))
	page._lesson._all.pressed.emit()
	page.invalidate_path()
	var skills = page._skills
	skills._tabs[1].pressed.emit()
	skills._choices[0].pressed.emit()
	_expect(skills.selected == "sweep" and not skills._drill_link.disabled,"Повторный выбор после выплаты")
	skills._drill_link.pressed.emit()
	skills._drill_link.pressed.emit()
	_expect(sent == [{"op":"progress"}],"Обновить условия один раз без примерки")
	var view := _view(true)
	view.skills.actions[-1].key = "after-income"
	if changed:
		view.hero_id = "5"
	page.present(view,_home(true,view.hero_id),page.current_skill())
	if changed:
		_expect(not page._lesson._studying and sent.size() == 1,"Не продолжать за тёзку")
	else:
		_expect(page._lesson._drill.result.has_focus() and sent.size() == 1,"Вернуть того же героя без применения")
		_key(KEY_ENTER)
		_expect(sent.slice(1) == [{"op":"skill_preview","key":"after-income"}],"Только новый ключ")


func _samples() -> Dictionary:
	var replies := {}
	for mode in ["first","second","absent","reserve","paid","chosen","busy","other"]:
		var paid: bool = mode in ["paid","chosen","busy"]
		var active: bool = mode not in ["absent","reserve","other"]
		var home := _home(paid,"5" if mode == "other" else "4")
		var view := _view(paid,"",12,mode == "chosen")
		view.hero_id = home.hero_id
		view.skills.secondary = "sweep" if mode == "first" else ("brace_hit" if mode != "other" else "")
		view.skills.reserve = "sweep" if mode == "reserve" else "none"
		for action in view.skills.actions:
			if action.category == "secondary":
				action.selected = active if action.id == "sweep" else mode != "other"
				action.available = not action.selected
				action.key = "" if action.selected else "fresh-" + action.id
		if not active:
			view.skills.actions[-1].erase("sweep_pair")
		if mode == "busy":
			home.heroes[0].busy_reason = "Занят"
			view.skills.actions[-1].available = false
			view.skills.actions[-1].key = ""
		replies[mode] = {"home":home,"view":view}
	return replies


func _positions() -> void:
	var replies := _samples()
	var lesson = page._lesson
	var board = lesson._drill
	for mode in ["first","second","absent","reserve","paid","chosen","busy"]:
		var reply: Dictionary = replies[mode]
		var active: bool = mode not in ["absent","reserve"]
		var branch: Dictionary = reply.view.skills.actions.filter(func(row): return row.id == "assault")[0]
		for target in ["","sweep","assault"]:
			page.hide()
			page.show()
			sent.clear()
			page.present(reply.view,reply.home,target)
			var link: Button = lesson._branch_link if target.is_empty() else page._skills._drill_link
			_expect(link.is_visible_in_tree() == active,"Доступность разбора · " + mode + " · " + target)
			if not active or not link.is_visible_in_tree():
				continue
			link.pressed.emit()
			_expect(board.is_visible_in_tree() and lesson._saved_move == reply.view.skills.secondary,
				"Разбор должен сохранять первое место")
			var pair: Dictionary = branch.get("sweep_pair",{})
			for i in 2:
				var value := "" if pair.is_empty() else "%d → %d" % [pair.before[i],pair.after[i]]
				var name: String = board.result.accessibility_name
				var accessible := not name.contains("→") if value.is_empty() else name.contains(value)
				_expect(board._values[i].text == value and accessible,
					"Разбор должен показывать только переданный расчёт · " + mode)
			if mode in ["busy","chosen"]:
				board.result.pressed.emit()
				_expect(not lesson._apply.visible and sent.is_empty(),"Недоступное действие не должно отправляться")
			elif mode == "paid":
				board.result.pressed.emit()
				_expect(sent == [{"op":"skill_preview","key":branch.key}],"Только текущая проверка")
			elif mode == "second":
				page.present(replies.other.view,replies.other.home)
				_expect(not board.visible and not lesson._branch_link.visible and sent.is_empty(),
					"Другой участник не должен получить прежний расчёт")
			elif mode == "first" and not target.is_empty():
				_key(KEY_ESCAPE)
				_expect(page._skills.visible and page.current_skill() == target, "Вернуться к исходной строке")


func _run() -> void:
	root.add_child(page)
	page.skill_requested.connect(func(request: Dictionary): sent.append(request))
	await process_frame
	if "refresh" in OS.get_cmdline_user_args():
		_fresh_list(false)
		_fresh_list(true)
		page.free()
		if not failed:
			print("GL_DRILL_REFRESH_OK")
		quit(1 if failed else 0)
		return
	await _payment()
	_threshold()
	_owner()
	_balance()
	_follow()
	_legacy()
	_list()
	_positions()
	page.free()
	if not failed:
		print("GL_DRILL_ENTRY_OK")
	quit(1 if failed else 0)
