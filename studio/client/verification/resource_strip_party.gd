extends "res://verification/resource_strip_roster.gd"

var team: Array
var report_id: String
var atlas: Control
var party: Control


func _together() -> bool:
	game._send({"op":"map"})
	if not await _page("map"): return false
	game._send({"op":"depart", "key":atlas._routes[0].key, "slots":team.duplicate()})
	if not await _page("fight"): return false
	_key(KEY_4)
	while game.page == "fight" and game.last_error.is_empty():
		await process_frame
	if not await _page("receipt"): return false
	report_id = game._report_id
	_key(KEY_ESCAPE)
	return await _page("home")


func _card() -> bool:
	var yard = game.get_node("Home")
	var reason := "Караул · " + str(game.snapshot.lands.plots[PLOT].name)
	game._send({"op":"select_hero", "id":team[1], "page":"home"})
	if not await _page("home"): return false
	var picker: OptionButton = yard.heroes
	if not _check(picker.get_selected_metadata() == team[1] and picker.text.contains("караул")
			and picker.get_item_text(picker.selected).contains(reason) and picker.tooltip_text.contains(reason),
			"выбор спутника должен показывать его участок"): return false
	_key(KEY_F2)
	if not _check(yard._briefing.visible and yard._briefing.body.get_parsed_text().contains(reason),
			"F2 должен показывать тот же участок"): return false
	_key(KEY_ESCAPE)
	return true


func _draft() -> bool:
	game._send({"op":"map"})
	if not await _page("map"): return false
	if not _check(game.snapshot.runs.is_empty() and atlas._company.slots == team
			and party.slots == [team[0],"","","",""] and not party.prepare_group(team),
			"из прежнего строя должен выйти только защитник, без изменения исходных мест"): return false
	_tap(_pixel(atlas.get_node("%Company")))
	await process_frame
	var i: int = party._ids.find(team[1])
	if not _check(party.visible and i >= 0, "карта должна открыть отряд со спутником"): return false
	_tap(_pixel(party._tabs[i]))
	var site: String = game.snapshot.lands.plots[PLOT].name
	return _check(party._cards[i]._place.text == "В карауле" and party._tabs[i].tooltip_text.contains(site)
			and party._hint.text == "Караул · " + site and party._solo.disabled and party._places[1].disabled,
			"защитник должен видеть причину и не должен вставать в строй")


func _retry() -> bool:
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	game._send({"op":"report", "run_id":report_id})
	if not await _page("receipt"): return false
	game._send({"op":"map"})
	if not await _page("map"): return false
	if not _check(party.visible and party._accept_team.is_visible_in_tree(),
			"для повтора карта должна сразу предложить проверку строя"): return false
	_key(KEY_ESCAPE)
	if not _check(atlas._retry_original == team and party.members() == [team[0]]
			and party.retry_problem.contains("№" + team[1]) and not party.visible
			and not atlas._can_depart(), "повтор должен ждать подтверждения неполного состава"): return false
	_tap(_pixel(atlas.get_node("%Company")))
	await process_frame
	if not _check(party._accept_team.is_visible_in_tree(), "должно быть доступно подтверждение"): return false
	_tap(_pixel(party._accept_team))
	if not await _page("map"): return false
	if not _check(party.retry_problem.is_empty() and party.members() == [team[0]]
			and game.snapshot.runs.is_empty(),
			"подтверждение должно оставить одного участника без автоматической отправки"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	return await _page("home")


func _after_recall() -> bool:
	if not await _recall(): return false
	game._send({"op":"map"})
	if not await _page("map"): return false
	return _check(atlas._company.slots == team and party.slots == team and team[1] in party._free_ids()
			and game.snapshot.runs.is_empty(), "после отзыва спутник должен вернуться на прежнее место")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/"), "только изолированный HOME"): return
	if not await _start(): return
	root.size = Vector2i(1280,720)
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	atlas = game.get_node("Map")
	party = atlas._party
	for i in 3: await process_frame
	if not await _copy(): return
	team = [game.snapshot.founder_id, game.snapshot.lands.candidates[0].id, "", "", ""]
	if not await _together() or not await _assign(): return
	root.size = Vector2i(740,720)
	root.content_scale_factor = 1.25
	for i in 3: await process_frame
	if not await _card() or not await _draft() or not await _retry() or not await _after_recall(): return
	print("RESOURCE_STRIP_PARTY_OK")
	quit(0)
