extends SceneTree

# Вход через команды Studio с вымышленными ответами, без профиля и адаптера.
const RUN := "9007199254740993"
const ATTEMPT := "9007199254741007"
const SLOTS := ["","","","3",""]
const REPORT := {"op":"report","run_id":RUN}


class Stub extends Control:
	var party_origin := {}
	func advance(_delta: float) -> void: pass
	func rainfall() -> float: return 0.0
	func set_place(_id: String) -> void: pass
	func set_paused(_value: bool) -> void: pass
	func set_rain(_value: float) -> void: pass
	func path_choices() -> Dictionary: return {}


class Menu extends "res://studio/main.gd":
	var calls := []
	var reply := ""

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		add_child(_settings)
		add_child(_preferences)
		_preferences.add_child(_preferences._delay)
		_screens = {"home":$Home,"receipt":$Receipt,"map":$Map}
		$Receipt.adjust_requested.connect(_adjust_hero)
		$Map.close_requested.connect(_leave)
		$Map.party_requested.connect(_send)
		$Map.depart_requested.connect(_by_key.bind("depart"))
		_bridge = self

	func _cover() -> void: pass

	func submit(payload: String) -> bool:
		calls.append(JSON.parse_string(payload))
		return true

	func poll() -> String:
		var result := reply
		reply = ""
		return result


var _game := Menu.new()
var _receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
var _map = preload("res://r02/map/map.tscn").instantiate()


func _initialize() -> void:
	_run.call_deferred()


func _home(busy := "1") -> Dictionary:
	var heroes := []
	for id in ["1","2","3"]:
		var reason := "В походе" if id == busy else ""
		heroes.append({"id":id,"name":"Ира","reason":reason,"busy_reason":reason,"items":["Клинок"],
			"level":"1","experience":"0","sets":[],"exchanges":[]})
	var data := {"hero_id":"1","heroes":heroes,"gold":"9","metal":"2","runs":[],
		"reports":[{"id":RUN,"attempt_id":ATTEMPT,"room":1,"slots":SLOTS,"won":false,"steps":"675","title":"Путь"}]}
	if not busy.is_empty():
		data.runs.append({"id":"8","title":"Соседи","room":2,"paused":false,"speed":2,"slots":[busy,"","","",""]})
	else:
		data.reports.push_front({"id":"8","attempt_id":"8","won":true,"title":"Соседи","steps":"50"})
	return data


func _loss() -> Dictionary:
	var battle := {"room":1,"ticks":120,"hero_hp":0,"reason":"Поражение","advice":"","damage_taken":40,
		"interrupted":0,"blocked":0,"brace_blocked":0,"mastery":{},"useful":{}}
	var hero := battle.duplicate(true)
	hero.merge({"hero_id":"3","actor_id":103,"name":"Ира","xp":0})
	return {"run_id":RUN,"attempt_id":ATTEMPT,"route_id":7,"difficulty":0,"slots":SLOTS,"won":false,
		"room":1,"seconds":"11 с","steps":"675","battle":battle,"members":[hero]}


func _atlas(home: Dictionary) -> Dictionary:
	return {"company":{"limit":3,"heroes":home.heroes,"recruits":[],"slots":["2","","","",""]},
		"compare_enabled":true,"retry":{"route_id":7,"difficulty":0,"attempt_id":ATTEMPT,"slots":SLOTS,"reason":"","goal_key":""},
		"routes":[{"id":7,"difficulty":0,"scene_id":0,"location_id":0,"title":"Путь","location":"Двор","active":false,
			"unlocked":true,"cleared":false,"wins":"","best":"","detail":"","loot":[],"key":"here","start_speed":1}]}


func _reply(page: String, home: Dictionary, view := {}) -> void:
	_game.reply = JSON.stringify({"ok":true,"page":page,"home":home,"view":view})
	_game._process(0)


func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event,true)


func _return_to_loss() -> bool:
	var jump: Button = _receipt._overview.jump
	if not jump.has_focus() or jump.text != "Подготовить №3" or _receipt._overview._event.text.contains("675"):
		return false
	_key(KEY_ENTER)
	if _game.calls != [REPORT,{"op":"map"}]:
		return false
	_reply("map",_home(),_atlas(_home()))
	var party = _map._party
	if not party.visible or not party._tabs[2].has_focus() or party.slots != SLOTS or _map.selection() != Vector2i(7,0):
		return false
	if party._compare.disabled or party._places[0].disabled or _game.snapshot.hero_id != "1":
		return false
	_game.pending = "settle"
	_reply("run_ack",_home(""))
	_key(KEY_ESCAPE)
	if _game.calls != [REPORT,{"op":"map"},REPORT]:
		return false
	_reply("receipt",_home(""),_loss())
	return jump.has_focus() and _game.snapshot.hero_id == "1" and _game.snapshot.gold == "9" and _game.snapshot.metal == "2"


func _refused(busy: bool) -> bool:
	# Новая карточка перед каждой независимой пробой отказа.
	_game._show_page("receipt",{"home":_home(),"view":_loss()})
	_game.calls.clear()
	_receipt._overview.jump.pressed.emit()
	var home := _home("3" if busy else "1")
	var view := _atlas(home)
	if not busy:
		view.retry.slots = ["3","","","",""]
	_reply("map",home,view)
	if _game.calls != [{"op":"map"},REPORT]:
		return false
	_reply("receipt",home,_loss())
	return _game.page == "receipt" and _receipt._overview.jump.text != "Подготовить №1" and (
		not busy or _receipt._quick.is_empty())


func _changed_party() -> bool:
	_game._show_page("receipt",{"home":_home(),"view":_loss()})
	_game.calls.clear()
	_receipt._overview.jump.pressed.emit()
	var home := _home()
	home.heroes[2].items = ["Другая вещь"]
	var atlas := _atlas(home)
	atlas.routes[0].start_speed = 4
	_reply("map",home,atlas)
	var party = _map._party
	party._places[0].pressed.emit()
	party._compare.pressed.emit()
	var moved := ["3","","","",""]
	if _game.calls != [{"op":"map"},{"op":"compare_sets","hero_id":"3","room":1.0,"slots":moved,"key":"here"}]:
		return false
	_reply("compare_sets",home,{})
	_key(KEY_ESCAPE)
	if not party.visible or party.slots != moved or not party._compare.has_focus():
		return false
	party._back.pressed.emit()
	if not _map._depart.has_focus() or _game.calls.size() != 2:
		return false
	_key(KEY_ESCAPE)
	if _game.calls.back() != REPORT:
		return false
	var other := _loss()
	other.attempt_id = "9"
	_reply("receipt",home,other)
	return _game.pending == "home" and _game.calls.size() == 4 and not _receipt.visible


func _review() -> bool:
	var prior := _loss()
	prior.grant_version = 1
	prior.battle.rules_version = 1
	prior.battle.focused_power = false
	var next := prior.duplicate(true)
	next.previous = prior
	next.attempt_id = "95"
	next.run_id = "94"
	next.retry_attempt_id = ATTEMPT
	next.comparable = true
	_game._review_runs[next.run_id] = {"hero":"3","attempt":ATTEMPT,"origin":prior}
	var home := _home("")
	home.reports[0].id = next.run_id
	home.reports[0].attempt_id = next.attempt_id
	for change in ["same","rules","team","unrelated"]:
		var row := next.duplicate(true)
		if change == "rules":
			row.battle.rules_version = 2
			row.comparable = false
			row.compare_reason = "Другие правила"
		elif change == "team":
			row.slots = ["","","","1",""]
			row.members[0].hero_id = "1"
			row.comparable = false
			row.compare_reason = "Другой состав"
		elif change == "unrelated":
			row.previous.attempt_id = "99"
		_game._show_page("receipt",{"home":home,"view":row})
		if row.has("review_hero") or (_receipt._attempt.get("review_hero") == "3") != (change == "same"):
			return false
	return true


func _cover_adjust() -> bool:
	var home := _home("3")
	home.campaign_id = "17"
	var slots := ["","2","","1",""]
	home.reports[0].slots = slots
	home.reports[0].room = 3
	var record := preload("res://verification/recipient.gd").cover_record()
	record.run_id = RUN
	record.attempt_id = ATTEMPT
	var loss := _loss()
	loss.merge({"slots":slots,"room":3,"cycle":2,"last_room":record}, true)
	loss.battle.room = 3
	loss.members = []
	for row in record.members:
		var hero: Dictionary = loss.battle.duplicate(true)
		hero.merge({"hero_id":row.hero_id,"actor_id":row.actor_id,"name":"Ира","xp":0})
		row.name = "Ира"
		loss.members.append(hero)
	_game.snapshot = home
	_game._read_report(RUN)
	_reply("receipt",home,loss)
	await process_frame
	await process_frame
	_receipt._tabs[0].pressed.emit()
	var battle: VBoxContainer = _receipt.get_node("%Battle")
	for child in battle.get_children():
		if child.has_meta("cover_contact"):
			child.button.pressed.emit()
			break
	if _receipt._person != 1:
		return false
	_receipt._adjust.grab_focus()
	_key(KEY_ENTER)
	if _game.calls != [REPORT,{"op":"map"}]:
		return false
	var atlas := _atlas(home)
	# Первый тёзка в списке не должен заменять выбранного получателя.
	atlas.company.heroes = [home.heroes[1],home.heroes[0],home.heroes[2]]
	atlas.retry.slots = slots
	atlas.retry.goal_key = "selected"
	atlas.routes[0].loot = [{"name":"Вещь","chance":"50 %","percent":50,"goal_key":"selected","stat":"Бонус","detail":"Описание"}]
	_reply("map",home,atlas)
	var party = _map._party
	if (not party.visible or party._chosen != "1" or not party._tabs[1].has_focus()
			or party.slots != slots or _map._goal_index(_map._routes[0]) != 0):
		return false
	_key(KEY_ESCAPE)
	if _game.calls != [REPORT,{"op":"map"},REPORT]:
		return false
	_reply("receipt",home,loss)
	await process_frame
	var focus := root.gui_get_focus_owner()
	if (_receipt._person != 1 or focus == null or not focus.get_parent().has_meta("cover_contact")
			or focus.get_parent().get_meta("cover_contact").room != 2):
		return false
	var current: Dictionary = _receipt._attempt
	current.receipt_home.campaign_id = "18"
	if _receipt._cover_problem("1").is_empty():
		return false
	current.receipt_home.campaign_id = home.campaign_id
	current.slots = ["2","","","1",""]
	if _receipt._cover_problem("1").is_empty():
		return false
	current.slots = slots
	if not _receipt._cover_problem("1").is_empty():
		return false
	# Между просмотром и нажатием этот участник стал занят.
	_receipt._attempt.receipt_home.heroes[0].busy_reason = "В походе"
	_receipt._adjust.pressed.emit()
	return (_game.calls.size() == 3 and _game.page == "receipt" and _receipt._person == 1
		and not _receipt.get_node("%Message").text.is_empty())


func _run() -> void:
	_game.add_child(preload("res://studio/home.gd").new())
	_game.get_child(0).name = "Home"
	_receipt.name = "Receipt"
	_map.name = "Map"
	_game.add_child(_receipt)
	_game.add_child(_map)
	for id in ["Progress","Ambience","Outdoors","Chapters"]:
		var node := Stub.new()
		node.name = id
		node.hide()
		_game.add_child(node)
	root.add_child(_game)
	if "cover_adjust" in OS.get_cmdline_user_args():
		if await _cover_adjust():
			print("GL_COVER_ADJUST_OK")
			quit(0)
		else:
			push_error("Отмена должна вернуть получателя к тому же прикрытию без отправки")
			quit(1)
		return
	_game.snapshot = _home()
	_game._read_report(RUN)
	_reply("receipt",_home(),_loss())
	await process_frame
	await process_frame
	if not _return_to_loss():
		push_error("Enter и Esc должны вернуть ту же попытку и фокус после завершения соседнего похода")
	elif not _refused(false):
		push_error("Нельзя подставлять другие места")
	elif not _refused(true):
		push_error("Нельзя подставлять тёзку вместо занятого героя")
	elif not _review():
		push_error("Для личного сравнения нужны подтверждённая попытка и сопоставимые условия")
	elif not _changed_party():
		push_error("Сравнение должно брать новый строй, а возврат не должен открывать чужую попытку")
	else:
		print("GL_ADJUST_ENTRY_OK")
		quit()
		return
	quit(1)
