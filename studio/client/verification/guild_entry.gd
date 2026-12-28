extends SceneTree

# Вымышленные ответы Studio. У меню нет пути к профилю и настоящего адаптера.
class Stub extends Control:
	func set_place(_id: String) -> void: pass
	func set_paused(_value: bool) -> void: pass
	func set_rain(_value: float) -> void: pass
	func discard_sets() -> void: pass
	func set_gear(_data: Dictionary) -> void: pass
	func advance(_delta: float) -> void: pass
	func rainfall() -> float: return 0.0


class Menu extends "res://studio/main.gd":
	var calls := []
	var reply := ""

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		add_child(_settings)
		add_child(_preferences)
		_preferences.add_child(_preferences._delay)
		_settings.hide()
		_screens = {"home":$Home,"progress":$Progress,"bag":$Bag}
		$Progress.skill_requested.connect(_send)
		$Progress.travel.connect(_skill_travel)
		$Bag.requested.connect(_send)
		$Bag.close_requested.connect(_leave)
		_bridge = self

	func _cover() -> void: pass

	func submit(payload: String) -> bool:
		calls.append(JSON.parse_string(payload))
		return true

	func poll() -> String:
		var result := reply
		reply = ""
		return result


var menu := Menu.new()
var progress = preload("res://r02/progress/progress.tscn").instantiate()
var bag := preload("res://r02/bag/bag.gd").new()
var hall
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)


func _escape() -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = down
		root.push_input(event,true)


func _home(gold := "18", metal := "2") -> Dictionary:
	return {"hero_id":"4","gold":gold,"metal":metal,"runs":[],"heroes":[
		{"id":"4","name":"Рен","level":"5","attack":"5","health":"30","busy_reason":"",
			"role":{"title":"Рубака","id":"sweeper","guild_role":"Основатель"}}]}


func _view(stage := "short") -> Dictionary:
	var actions := []
	var goal := {"id":"guild_drill","title":"Учения гильдии","missing":{"gold":42,"metal":4}}
	var view := {"hero_id":"4","focus_enabled":true,"focus":goal,"specialties_enabled":true,
		"skills":{"training":true,"secondary":"sweep","guild_drill":false,"mastery":{"basic":"0","power_strike":"0","sweep":"11"},"actions":actions}}
	for id in ["training","guild_drill","watch","breach","rescue_study","finish_study","joint_study","sweep","brace_hit","cover"]:
		var active: bool = id in ["training","sweep"] or (id == "watch" and stage == "paid")
		var available: bool = (id == "watch" and stage in ["ready","review"]) or (id == "cover" and stage == "paid")
		var row := {"id":id,"category":"secondary" if id in ["sweep","brace_hit","cover"] else "guild",
			"selected":active,"available":available,"key":"key-" + id if available else "","reason":"",
			"title":id,"effect":"Эффект","condition":"Условие","busy_reason":"","ready":true,"focusable":true,
			"source":"","resource_source":{"kind":"none"},"missing_gold":0,"missing_metal":0,
			"gold":0,"metal":0,"all_of":[] if id == "training" else ["training"],"any_of":[]}
		if id == "watch":
			row.title = "Школа Стража"
			row.gold = 18
			row.metal = 3
			if stage == "short":
				row.reason = "Нужен 1 металл."
				row.missing_metal = 1
				row.resource_source = {"kind":"salvage","item_id":"12","metal":1}
			elif stage == "route":
				row.resource_source = {"kind":"route","route_id":2,"difficulty":1,"text":"Путь"}
				row.missing_gold = 1
			elif stage == "review":
				view.skill_offer = {"title":row.title,"effect":row.effect,"gold":18,"metal":3,"key":"pay"}
		if id in ["rescue_study","cover"]:
			row.all_of = ["watch"]
		if id == "finish_study":
			row.all_of = ["breach"]
		if id == "joint_study":
			row.all_of = ["guild_drill"]
			row.any_of = ["rescue_study","finish_study"]
		actions.append(row)
	if stage == "paid":
		view.follow_up = {"hero_id":"4","research_id":"watch","action_ids":["cover"],"saves":[],"reason":""}
	return view


func _stock(code := "ready") -> Dictionary:
	var row := {"id":"12","key":"r","name":"Клинок","rank":"+0","quality":"Серый","color":"#c6cfd3",
		"slot":0,"new":false,"owner":"","reason":"","can_salvage":true,"pinned":false,"can_forge":true,
		"metal":1,"stat":"Атака +1","effect":"","comparison":[],"note":"","shape":"a"}
	var view := {"rows":[row],"metal":"2","revision":"1","message":"","code":code}
	if code == "preview":
		view.offer = {"key":"split","ids":["12"],"metal":1,"count":1}
	if code == "applied":
		view.rows = []
		view.metal = "3"
	return view


func _reply(page: String, home: Dictionary, view: Dictionary) -> void:
	menu.reply = JSON.stringify({"ok":true,"page":page,"home":home,"view":view})
	menu._process(0)


func _start(stage := "short") -> void:
	menu.calls.clear()
	menu._show_page("progress",{"home":_home("17" if stage == "route" else "18","3" if stage == "ready" else "2"),"view":_view(stage)})
	progress._lesson._guild.pressed.emit()
	hall._buttons[hall._ids.find("watch")].grab_focus()
	hall._buttons[hall._ids.find("watch")].pressed.emit()


func _choice() -> void:
	_start()
	var before: Rect2 = hall._buttons[0].get_rect()
	hall._buttons[hall._ids.find("joint_study")].grab_focus()
	_check(hall._needs.text.contains(" или ") and hall._buttons[0].get_rect() == before and menu.calls.is_empty(),
		"Осмотр альтернатив не должен менять расположение или отправлять команду")
	_escape()
	_check(progress._lesson._guild.has_focus(),"Esc к тому же входу")


func _purchase() -> void:
	_start()
	hall._go.pressed.emit()
	_reply("bag",_home(),_stock())
	_check(menu.calls == [{"op":"bag"},{"op":"salvage_preview","ids":["12"]}],"Проверка точного предмета")
	_reply("bag",_home(),_stock("preview"))
	_check(bag._back.has_focus(),"Разбор должен начинаться с отмены")
	bag._review.pressed.emit()
	_reply("bag",_home("18","3"),_stock("applied"))
	_check(menu.calls.slice(2) == [{"op":"confirm","key":"split"},{"op":"progress"}],"После разбора только возврат")
	_reply("progress",_home("18","3"),_view("ready"))
	_check(hall.is_visible_in_tree() and hall._current == "watch" and hall._go.text == "Проверить цену"
		and hall._pinned.text.contains("Учения") and hall._price.text.contains("3 металла"),"Вернуться к школе поверх другой цели")
	hall._go.pressed.emit()
	_reply("progress",_home("18","3"),_view("review"))
	_check(hall._pin.has_focus() and hall._go.text == "Оплатить","Фокус на отмене покупки")
	hall._go.pressed.emit()
	hall._go.pressed.emit()
	_check(menu.calls.slice(4) == [{"op":"skill_preview","key":"key-watch"},{"op":"confirm","key":"pay"}],"Отдельная однократная оплата")
	_reply("progress",_home("0","0"),_view("paid"))
	_check(progress._skills._follow.is_visible_in_tree() and progress._skills._steps.get_child_count() == 1
		and progress._skills._role.text == "Рубака" and menu.calls.size() == 6,"Только предложение следующего действия")


func _cancel() -> void:
	_start()
	hall._go.pressed.emit()
	_reply("bag",_home(),_stock())
	_reply("bag",_home(),_stock("preview"))
	bag._back.pressed.emit()
	_reply("bag",_home(),_stock())
	_reply("progress",_home(),_view())
	_check(menu.calls.slice(2) == [{"op":"bag"},{"op":"progress"}] and hall._current == "watch","Отмена разбора к той же школе")
	_escape()


func _changed() -> void:
	_start()
	hall._go.pressed.emit()
	var changed := _stock()
	changed.rows[0].id = "13"
	_reply("bag",_home(),changed)
	_check(menu.calls == [{"op":"bag"},{"op":"progress"}],"Другую вещь нельзя подставить")
	_reply("progress",_home(),_view())
	_escape()


func _cancel_price() -> void:
	_start("ready")
	hall._go.pressed.emit()
	_reply("progress",_home("18","3"),_view("review"))
	_escape()
	_reply("progress",_home("18","3"),_view("ready"))
	_check(menu.calls == [{"op":"skill_preview","key":"key-watch"},{"op":"progress"}]
		and hall._buttons[hall._ids.find("watch")].has_focus(), "Esc без оплаты возвращает к осмотренному узлу")
	_escape()


func _owner() -> void:
	_start("ready")
	hall._go.pressed.emit()
	var home := _home("18","3")
	home.hero_id = "5"
	home.heroes[0].id = "5"
	var view := _view("review")
	view.hero_id = "5"
	_reply("progress",home,view)
	_check(not hall.is_visible_in_tree() and progress._lesson._offer.is_empty() and menu.calls.size() == 1,
		"Тёзка не должен получить подтверждение прежнего героя")


func _reset() -> void:
	_start("ready")
	hall._go.pressed.emit()
	_reply("progress",_home("18","3"),_view("review"))
	menu._show_page("progress",{"home":_home(),"view":_view()},true)
	_check(not hall.is_visible_in_tree() and progress._skills._reviewed.is_empty() and progress._lesson.visible,
		"Смена кампании с тем же номером героя должна закрыть проверку")


func _income() -> void:
	_start("ready")
	hall._go.pressed.emit()
	_reply("progress",_home("18","3"),_view("review"))
	menu.pending = "settle"
	hall._go.pressed.emit()
	_reply("run_ack",_home("19","3"),{})
	_check(menu.calls == [{"op":"skill_preview","key":"key-watch"},{"op":"progress"}],"Выплата отменяет ожидавшее подтверждение")
	_reply("progress",_home("19","3"),_view("ready"))
	_escape()


func _route() -> void:
	_start("route")
	hall._go.pressed.emit()
	_check(menu._skill_goal.get("source_route") == 2 and menu._skill_goal.get("source_difficulty") == 1
		and menu.calls == [{"op":"home"}] and menu._leaving == "map","Точное направление без старта")


func _mount() -> void:
	for pair in [["Home",preload("res://studio/home.gd").new()],["Progress",progress],["Bag",bag],
			["Chapters",preload("res://studio/chapters/page.gd").new()],
			["Gear",Stub.new()],["Ambience",Stub.new()],["Outdoors",Stub.new()]]:
		pair[1].name = pair[0]
		pair[1].hide()
		menu.add_child(pair[1])
	root.add_child(menu)
	hall = progress._skills._tree


func _run() -> void:
	_mount()
	await process_frame
	_choice()
	_cancel()
	_changed()
	_cancel_price()
	_owner()
	_reset()
	_income()
	_purchase()
	progress.hide()
	_route()
	menu.free()
	if not failed:
		print("GL_GUILD_ENTRY_OK")
	quit(1 if failed else 0)
