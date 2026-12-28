extends "res://verification/guild_entry.gd"

const Story := preload("res://studio/founder_story.gd")
const Role := preload("res://r02/insignia/role.gd")
var form = preload("res://r02/saves/saves.tscn").instantiate()


func _yard(move := "", paid := false, twin := false) -> Dictionary:
	var home := _home("0" if paid else "5","0" if paid else "2")
	var id: String = Role.SECONDARY.get(move,"swordsman")
	var role := {"id":id,"title":Role.ROLES[id],"guild_role":"Основатель"}
	home.merge({"guild":"Дом","founder_id":"4","founder":"Рен","level":"1","room":0,
		"wins":"1","last":false,"forge":false,"briefing":{"founder_id":"4","role":role,
			"stage":"pass","title":"Путь","text":"Дорога"},"yard":{"training":paid,
			"heroes":[{"hero_id":"4","equipment":{"shapes":{"blade":"d"}}}]}})
	home.heroes[0].role = role
	if twin:
		var other: Dictionary = home.heroes[0].duplicate(true)
		other.id = "5"
		home.heroes.append(other)
	return home


func _lesson_view(paid: bool, preview := "", move := "") -> Dictionary:
	var view := _view()
	view.focus = null
	view.skills.training = paid
	view.skills.secondary = move
	view.skills.actions = view.skills.actions.filter(func(row): return row.id in ["training","sweep","brace_hit"])
	for row in view.skills.actions:
		var training: bool = row.id == "training"
		row.selected = paid if training else move == row.id
		row.available = not row.selected and (training or paid)
		row.key = row.id if row.available else ""
		row.title = {"training":"Тренировка","sweep":"Размах","brace_hit":"Защитный удар"}[row.id]
		row.effect = "Эффект " + row.title
		if training:
			row.gold = 5
			row.metal = 2
			row.all_of = []
		elif row.available:
			var id: String = Role.SECONDARY[row.id]
			row.role_after = {"id":id,"title":Role.ROLES[id]}
		if row.id == preview:
			view.skill_offer = {"key":"accept-" + preview,"effect":row.effect,"title":row.title,"gold":row.gold,"metal":row.metal}
	return view


func _create() -> void:
	menu.calls.clear()
	menu.page = "saves"
	menu.get_node("Home").hide()
	form.show()
	form.present({"rows":[]})
	form._new.pressed.emit()
	form._guild.text = "Дом"
	form._founder.text = "Рен"
	form._founder.text_submitted.emit("Рен")
	form._create.pressed.emit()
	_check(menu.calls == [{"op":"create","guild":"Дом","founder":"Рен"}],"Только одно создание")
	var start := _yard()
	start.gold = "0"
	start.metal = "0"
	start.wins = "0"
	_reply("home",start,{})
	_check(menu.get_node("Home")._info.text.contains(Story.INTRO),"Первое обращение после create")


func _pay() -> void:
	menu.get_node("Home")._buttons.progress.pressed.emit()
	_reply("progress",_yard(),_lesson_view(false))
	progress._lesson._all.pressed.emit()
	progress._skills._overview.pressed.emit()
	_check(hall._needs.text.contains(Story.TRAINING) and hall._go.visible,"Реплика рядом с обычной ценой")
	hall._go.pressed.emit()
	_reply("progress",_yard(),_lesson_view(false,"training"))
	_check(hall._pin.has_focus(),"Перед оплатой фокус на отмене")
	hall._go.pressed.emit()
	var view := _lesson_view(true)
	view.follow_up = {"research_id":"training","hero_id":"4","action_ids":["sweep","brace_hit"],"reason":"","saves":[]}
	_reply("progress",_yard("",true),view)
	_check(menu.calls.slice(1) == [{"op":"progress"},{"op":"skill_preview","key":"training"},{"op":"confirm","key":"accept-training"}],
		"Учения только отдельным подтверждением")
	var lesson = progress._lesson
	_check(lesson.visible and lesson._mission.text == Story.PAID and lesson._portrait._role.text == "Мечник"
		and menu.snapshot.gold == "0" and menu.snapshot.metal == "0","Обучение не меняет роль")


func _visit(move: String, twin: bool, cancel := false) -> void:
	_create()
	_pay()
	var lesson = progress._lesson
	lesson._cards[0 if move == "sweep" else 1].pressed.emit()
	lesson._apply.pressed.emit()
	_reply("progress",_yard("",true,twin),_lesson_view(true,move))
	_check(lesson._mission.text == Story.TRIAL[move] and lesson._cancel.has_focus()
		and lesson._portrait._role.text == Role.ROLES[Role.SECONDARY[move]],"Примерка по role_after")
	if cancel:
		_escape()
		_reply("progress",_yard("",true,twin),_lesson_view(true))
		_check(menu.calls.slice(4) == [{"op":"skill_preview","key":move},{"op":"progress"}],"Esc без применения")
	else:
		lesson._apply.pressed.emit()
		_reply("progress",_yard(move,true,twin),_lesson_view(true,"",move))
		_check(menu.calls.slice(4) == [{"op":"skill_preview","key":move},{"op":"confirm","key":"accept-" + move}],
			"Личный выбор требует собственного подтверждения")
	_escape()
	var home := _yard("" if cancel else move,true,twin)
	_reply("home",home,{})
	var info: Label = menu.get_node("Home")._info
	_check(menu.page == "home" and info.text.contains("Вот теперь иду!") == (not cancel),"Результат только при возврате после выбора")
	if not cancel:
		_check(info.text.contains("Рен") != twin,"Тёзку различаем без обращения по имени")
	menu._send({"op":"home"})
	_reply("home",home,{})
	_check(not info.text.contains("Вот теперь иду!"),"Повторный вход не повторяет финал")


func _invalidated(reason: String) -> void:
	var story := Story.new()
	story.receive("create",{"ok":true,"page":"home","home":_yard()})
	story.receive("skill_preview",{"ok":true,"page":"progress","home":_yard(),"view":_lesson_view(false,"training")})
	var view := _lesson_view(true)
	view.follow_up = {"research_id":"training","hero_id":"4"}
	story.submitted({"op":"confirm","key":"accept-training"},"progress")
	story.receive("confirm",{"ok":true,"page":"progress","home":_yard("",true),"view":view})
	story.receive("skill_preview",{"ok":true,"page":"progress","home":_yard("",true),"view":_lesson_view(true,"sweep")})
	story.submitted({"op":"confirm","key":"stale" if reason == "key" else "accept-sweep"},"progress")
	story.receive("confirm",{"ok":true,"page":"progress","home":_yard("sweep",true),"view":_lesson_view(true,"","sweep")})
	var home := _yard("brace_hit" if reason == "set" else "sweep",true,true)
	if reason == "hero":
		home.hero_id = "5"
	var answer := {"ok":true,"page":"home","home":home}
	story.receive("open" if reason == "campaign" else "home",answer)
	_check(not answer.has("yard_line"),"Нельзя переносить завершение · " + reason)


func _run() -> void:
	_mount()
	form.name = "Saves"
	menu.add_child(form)
	menu._screens.saves = form
	form.requested.connect(menu._send)
	menu.get_node("Home").requested.connect(menu._navigate)
	progress.close_requested.connect(menu._leave)
	await process_frame
	_visit("sweep",false)
	_visit("brace_hit",true)
	_visit("sweep",false,true)
	for reason in ["key","set","hero","campaign"]:
		_invalidated(reason)
	for title in ["Рубака","Очень длинное имя основателя"]:
		var home := _yard("sweep",true)
		home.heroes[0].name = title
		_check(not Story._ending(home,home.heroes[0]).contains(title),"Не подставлять роль или длинное имя в реплику")
	menu.free()
	if not failed:
		print("GL_FOUNDER_ENTRY_OK")
	quit(1 if failed else 0)
