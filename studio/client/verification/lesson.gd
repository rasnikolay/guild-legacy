extends SceneTree

const Lesson := preload("res://r02/progress/lesson.gd")
const Yard := preload("res://places/a/yard.gd")
const Founding := preload("res://r02/insignia/founding.tscn")
const Research := preload("res://r02/progress/research.gd")
const Skills := preload("res://r02/progress/skills.gd")
var _failed := false
var _sent := {}


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	_headers()
	var lesson := Lesson.new()
	root.add_child(lesson)
	lesson.requested.connect(func(request: Dictionary): _sent = request)
	var home := {"hero_id":"4","gold":"5","metal":"2","heroes":[
		{"id":"4","name":"А","level":"1","attack":"3","health":"30","busy_reason":"",
			"role":{"id":"swordsman","title":"Мечник","guild_role":"Основатель"}},
		{"id":"5","name":"А","level":"2","attack":"4","health":"30","busy_reason":"В походе","role":null}],
		"yard":{"heroes":[{"hero_id":"4","equipment":{"wide":false}}]}}
	var training := _action("training","Тренировка")
	training.gold = 5
	training.metal = 2
	var sweep := _action("sweep","Размах")
	var brace := _action("brace_hit","Защитный удар")
	var view := {"hero_id":"4","skills":{"training":false,"secondary":"","actions":[training,sweep,brace]}}
	view.skill_offer = _offer(training)
	lesson.present(view,home,true)
	_expect(lesson._portrait._name.text.begins_with("№4") and lesson.heroes.get_item_text(1).begins_with("№5")
		and home.heroes[0].name == "А", "Тёзки должны отличаться без изменения имён в снимке")
	_expect(lesson._cost.text.contains("Останется   ·   0 золота   ·   0 металла")
		and not lesson._portrait._trying, "Общая оплата должна показать остаток без смены героя")
	_expect(lesson._portrait.get_rect().end.x < lesson._cards[0].position.x
		and lesson._cards[1].get_rect().end.x <= 1240, "Обе карточки должны помещаться рядом со сценой")
	_expect(lesson._cancel.has_focus() and not lesson._back.visible and lesson._apply.text == "Оплатить тренировку"
		and lesson._cost.get_rect().end.x < lesson._cancel.position.x, "Цена и единственная отмена должны быть рядом с оплатой при входе из итога")
	view.erase("skill_offer")
	lesson.present(view,home)
	lesson._proceed()
	_expect(_sent == {"op":"skill_preview","key":"training"}, "Цена должна вести к проверке")
	view.skill_offer = _offer(training)
	lesson.present(view,home)
	lesson.leave()
	_expect(_sent == {"op":"progress"}, "Отмена не должна подтверждать оплату")
	view.erase("skill_offer")
	lesson.present(view,home)
	lesson._proceed()
	view.skill_offer = _offer(training)
	lesson.present(view,home)
	lesson._proceed()
	_expect(_sent == {"op":"confirm","key":"review"}, "Оплата должна использовать ключ проверки")
	view.erase("skill_offer")
	view.skills.training = true
	training.selected = true
	home.gold = "0"
	home.metal = "0"
	sweep.role_after = {"id":"sweeper","title":"Рубака"}
	brace.role_after = {"id":"defender","title":"Защитник","effect":"Пример защитного эффекта"}
	view.follow_up = {"hero_id":"4","research_id":"training","action_ids":["sweep","brace_hit"],"saves":[]}
	lesson.present(view,home)
	_expect(lesson._selected == "sweep" and not lesson._apply.disabled, "Изученное не должно требовать второй оплаты")
	lesson._choose(1)
	lesson._proceed()
	_expect(_sent == {"op":"skill_preview","key":"brace_hit"}, "Выбранный приём должен иметь свой ключ")
	view.erase("follow_up")
	view.skill_offer = _offer(brace)
	lesson.present(view,home)
	_expect(lesson._portrait._trying and lesson._portrait._role.text == "Защитник"
		and home.heroes[0].role.id == "swordsman", "Примерка не должна менять текущую роль")
	_expect(lesson._cost.text == "Смена бесплатна" and lesson._apply.text == "Выбрать " + brace.title
		and lesson._titles[1].text == brace.title and lesson._effects[1].text == brace.effect
		and not lesson._note.text.contains(brace.title),
		"Примерка должна сохранить название и эффект карточки и назвать бесплатное действие")
	lesson.leave()
	_expect(_sent == {"op":"progress"}, "Esc при примерке должен вернуть развитие без подтверждения")
	view.erase("skill_offer")
	lesson.present(view,home)
	_expect(not lesson._portrait._trying and lesson._portrait._role.text == "Мечник", "Отмена должна вернуть прежнюю роль")
	lesson._proceed()
	view.skill_offer = _offer(sweep)
	lesson.present(view,home)
	_expect(lesson._stale and lesson._offer.is_empty(), "Ответ другого приёма не должен вести к подтверждению")
	view.erase("skill_offer")
	brace.selected = true
	view.skills.secondary = "brace_hit"
	home.heroes[0].role = {"id":"defender","title":"Защитник","guild_role":"Основатель"}
	view.follow_up = {"hero_id":"4","research_id":"","action_ids":[],"saves":[
		{"available":true,"same_items":true,"preset":0},{"available":true,"same_items":true,"preset":1}]}
	lesson.present(view,home)
	_expect(lesson._save.visible and lesson._record.preset == 1 and lesson._selected == "brace_hit"
		and lesson._save.text.contains(brace.title) and not lesson._apply.visible,
		"Предложение записи должно указывать на второй набор и применённый приём")
	lesson.save_requested.connect(func(hero: String, move: String, row: Dictionary):
		_sent = {"hero":hero,"move":move,"preset":row.preset})
	_sent = {}
	lesson._choose(0)
	lesson._save_second()
	_expect(_sent.is_empty() and not lesson._save.visible and lesson._apply.visible
		and lesson._selected == "sweep", "При выборе альтернативы запись должна исчезнуть")
	lesson._choose(1)
	lesson._save_second()
	_expect(_sent == {"hero":"4","move":"brace_hit","preset":1},
		"Повторный выбор действующего приёма должен вернуть запись именно его в №2")
	home.hero_id = "5"
	view.hero_id = "5"
	lesson.present(view,home)
	_expect(lesson._apply.disabled and not lesson._save.visible and not lesson._portrait._badge.visible
		and lesson._portrait._name.text.begins_with("№5") and not lesson._portrait._figure.visible,
		"Занятому тёзке нельзя передать ключ и герб прежнего героя")
	lesson.free()
	_yard()
	var cover := Founding.instantiate() as Control
	root.add_child(cover)
	_expect(cover.size == Vector2(544,470) and cover.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Обложка должна оставлять управление полям формы")
	cover.free()
	if not _failed:
		print("STUDIO_LESSON_OK")
	quit(1 if _failed else 0)


func _headers() -> void:
	var page := Skills.new()
	root.add_child(page)
	var found := 0
	_expect(page._back.get_rect().end.x <= 1240, "Рамка возврата должна помещаться до правого поля")
	for node in page.get_children():
		if node is Label and node.text in ["Умения","Сохранённые наборы"]:
			found += 1
			var bounds: Rect2 = node.get_rect()
			if node.text == "Умения":
				_expect(bounds.end.y < page._tabs[0].position.y, "Заголовок должен быть выше вкладок")
			else:
				_expect(bounds.end.y < page._comparisons[0].position.y, "Подпись наборов должна быть выше их содержимого")
	_expect(found == 2, "Обе подписи должны оставаться на экране")
	page.free()
	var actions := {}
	for category in ["reserve","secondary"]:
		for title in ["Размах","Защитный удар"]:
			actions[category + title] = {"title":title,"category":category,"all_of":["training"]}
	var text := Research.opens("training",actions)
	_expect(text.count("Размах") == 1 and text.count("Защитный удар") == 1 and text.contains("резервный"),
		"Одинаковые названия должны быть сгруппированы с сохранением назначения")


func _action(id: String, title: String) -> Dictionary:
	return {"id":id,"title":title,"key":id,"condition":"Условие","reason":"","effect":"Эффект",
		"selected":false,"available":true,"gold":0,"metal":0,"all_of":["training"]}


func _offer(action: Dictionary) -> Dictionary:
	return {"key":"review","title":action.title,"effect":action.effect,"gold":action.gold,"metal":action.metal}


func _yard() -> void:
	var yard := Yard.new()
	var state := {"stage":"complete","left_done":true,"right_done":true}
	for watch in [true,false]:
		state.lesson = {"training":true,"watch":watch,"infirmary":not watch,"action_ids":[]}
		yard.set_briefing(state)
		_expect(yard._paired == watch and yard._bench != watch, "Каждая деталь должна зависеть от своего исследования")
		state.lesson.watch = true
		state.lesson.infirmary = true
		yard.set_briefing(state)
		_expect(yard._bench and yard._paired, "Оба исследования должны отображаться одновременно")
	state.erase("lesson")
	yard.set_briefing(state)
	_expect(not yard._bench and not yard._paired, "Смена снимка без подтверждения должна убрать обе детали")
	yard.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
