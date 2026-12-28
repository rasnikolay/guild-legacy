extends SceneTree

# Один модельный выбор с одинаковыми именами. Сначала №3 в паре,
# после возвращения тройки его отделяют на другой путь.
const Board := preload("res://r02/map/teams.gd")
var board: Board
var map_page


func _initialize() -> void:
	if "inspect" in OS.get_cmdline_user_args():
		map_page = preload("res://r02/map/map.tscn").instantiate()
		root.add_child(map_page)
		map_page.show()
		board = map_page._party.teams
	else:
		board = Board.new()
		root.add_child(board)
	_run.call_deferred()


func _preview(pair: Array, solo: Array, past: Array) -> void:
	var a := {"id":1, "difficulty":0, "title":"А", "key":"a", "cleared":true, "unlocked":true, "grant_version":1}
	var b := a.duplicate()
	b.merge({"id":7, "title":"Б", "key":"b"}, true)
	var people := []
	for id in ["1", "2", "3"]:
		people.append({"id":id, "name":"А", "items":[], "experience":"100" if id in past[0].slots else "40"})
	var original := ["1","2","","","3"]
	if map_page == null:
		board.open(a, [pair, solo], people, "", original, [b])
	else:
		for person in people:
			person.merge({"level":"1","reason":"","sets":[],"exchanges":[]})
		var panel = map_page._party
		panel.configure({"company":{"limit":3,"heroes":people,"slots":original,"recruits":[]}}, -1, false)
		panel.allow_trial(a, "", [b])
		panel.open("3")
		panel._split.pressed.emit()
	var teams := []
	for i in 2:
		var slots: Array = [pair, solo][i]
		var ids := slots.filter(func(id): return id != "")
		var members := []
		for id in ids:
			var before := 100 if id in past[0].slots else 40
			var reward := 60 if i == 0 else 45
			members.append({"hero_id":id, "xp_before":str(before), "xp":str(reward),
					"xp_after":str(before + reward)})
		board.receive("opening", {"route_id":1,"difficulty":0,"slots":slots,"hero_ids":ids})
		teams.append({"route_id":1 if i == 0 else 7, "difficulty":0, "slots":slots, "reason":"",
				"if_won":{"gold":5,"have_after":{"gold":6,"metal":2},"members":members}})
	var initial := teams.duplicate(true)
	initial[1].route_id = 1
	initial[1].erase("if_won")
	board.receive("teams_preview", {"route_id":1,"difficulty":0,"allowed":false,"teams":initial,"reason":"Выберите путь"})
	board._road.select(1)
	board._road.item_selected.emit(1)
	board.receive("opening", {"route_id":7,"difficulty":0,"slots":solo,"hero_ids":solo.filter(func(id): return id != "")})
	board.receive("teams_preview", {"route_id":1,"difficulty":0,"allowed":true,"key":"ready","teams":teams,"last_split":past})


func _run() -> void:
	var pair := ["1","2","","",""]
	var solo := ["","","","","3"]
	var past := [{"route_id":1,"difficulty":0,"grant_version":1,"slots":pair,"won":true,
			"room":3,"xp":"60","active_units":"480"},
		{"route_id":7,"difficulty":0,"grant_version":1,"slots":solo,"won":false,
			"room":1,"xp":"0","active_units":"240"}]
	if map_page != null:
		if not map_page.is_node_ready():
			await map_page.ready
		map_page.discard()
		if _inspect(pair, solo, past):
			print("GL_SPLIT_INSPECT_OK")
			quit(0)
		else:
			push_error("Осмотр опыта должен сохранить цель, оба строя и выход по Esc без отправки")
			quit(1)
		return
	board.personal = {"hero_id":"3","id":"goal"}
	_preview(["1","","","","3"], ["","2","","",""], past)
	if board._status.text.contains("Прошлый выход") or not board._status.text.contains("№3 · опыт 40 · за две победы тройкой на А и Б → 145 · за победу в группе А → 100"):
		push_error("В паре нужен прогноз героя без итога другого состава")
		quit(1)
		return
	board.personal = {}
	_preview(pair, solo, past)
	var line := board._status.text
	if not line.contains("А победил · в бою 2,0 с · Б №3 один выбыл в зале 1, опыт +0 · в бою 1,0 с") or not line.contains("за победу в группе Б → 85"):
		push_error("У одиночки должны различаться прошлый ноль и условная победа")
		quit(1)
		return
	board.personal = {"hero_id":"2","id":"goal"}
	_preview(pair, solo, past)
	if not board._status.text.contains("А победил · в бою 2,0 с · №2 опыт +60") or board._status.text.contains("№3 опыт +60"):
		push_error("Личная цель должна получить только опыт своей группы")
		quit(1)
		return
	print("GL_SPLIT_EXPERIENCE_OK")
	quit(0)


func _inspect(pair: Array, solo: Array, past: Array) -> bool:
	var goal := {"hero_id":"2","id":"goal"}
	board.personal = goal.duplicate()
	_preview(pair, solo, past)
	var panel = map_page._party
	var original: Array = panel.slots.duplicate()
	var calls := []
	map_page.party_requested.connect(func(request): calls.append(request))
	var choice := board._student
	if not choice.is_visible_in_tree() or choice.item_count != 3 or choice.selected != 1:
		return false
	var token := board._token
	choice.grab_focus()
	choice.select(2)
	choice.item_selected.emit(2)
	if (not board._status.text.contains("№3 · опыт 40") or not board._status.text.contains("в группе Б → 85")
			or not choice.has_focus() or board.personal != goal or board._teams[0].slots != pair
			or board._teams[1].slots != solo or token.is_empty() or board._token != token or not calls.is_empty()):
		return false
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc, true)
	return (not board.visible and panel.slots == original and panel._chosen == "3" and board.personal == goal
			and calls == [{"op":"map","refresh":true}])
