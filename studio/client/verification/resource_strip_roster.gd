extends "res://verification/lands_entry.gd"

# Тот же путь найма и переноса, что в сценарии земель. Сверяем подписи в
# открытой сводке с ответом адаптера после каждого возвращения на двор.
var panel: Control


func _summary() -> String:
	_show_strip()
	_tap(_pixel(bar.people))
	_key(KEY_TAB)
	await process_frame
	_key(KEY_END)
	await process_frame
	if not _check(panel.visible and panel.body.has_focus() and panel.body.get_v_scroll_bar().value > 0,
			"Tab и End должны открыть нижнюю часть сводки"): return ""
	var text: String = panel.body.get_parsed_text()
	_key(KEY_ESCAPE)
	return text


func _replace() -> bool:
	if not await _from_atlas(): return false
	await process_frame
	_click(screen._guard)
	for i in 2:
		await process_frame
		var dialog := screen._dialog
		if not _check(is_instance_valid(dialog) and not dialog._choices[1].disabled,
				"второй спутник должен быть доступен для найма и назначения"): return false
		_click(dialog._choices[1])
		_click(dialog.action)
		if not await _page("home"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	_key(KEY_ESCAPE)
	return await _returned()


func _recall() -> bool:
	if not await _from_atlas(): return false
	await process_frame
	_click(screen._recall)
	await process_frame
	_click(screen._dialog.action)
	if not await _page("home"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	_key(KEY_ESCAPE)
	return await _returned()


func _guarded(first: Dictionary, second: Dictionary) -> bool:
	var text := await _summary()
	var plot: Dictionary = game.snapshot.lands.plots[PLOT]
	return _check(game.snapshot.runs.is_empty() and plot.guard == second.id
			and text.contains("Свободно 1 · Занято 1 · В карауле 1")
			and text.contains("%s №%s · Резерв · Свободен" % [first.name,first.id])
			and text.contains("%s №%s · Резерв · В карауле · %s" % [second.name,second.id,plot.name])
			and not text.contains("в походе"), "при замене участок должен перейти ко второму спутнику")


func _apart(first: Dictionary, second: Dictionary) -> bool:
	game._send({"op":"map"})
	if not await _page("map"): return false
	var route: Dictionary = game.get_node("Map")._routes[0]
	game._send({"op":"depart","key":route.key,"slots":[first.id,"","","",""],"background":true})
	if not await _page("home"): return false
	var text := await _summary()
	return _check(game.snapshot.runs.size() == 1 and text.contains("Свободно 0 · Занято 2 · В карауле 1")
			and text.contains("№%s · Резерв · В походе · %s" % [first.id,game.snapshot.runs[0].title])
			and text.contains("№%s · Резерв · В карауле · %s" % [second.id,game.snapshot.lands.plots[PLOT].name]),
			"поход первого спутника не должен менять участок второго")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/"), "только изолированный HOME"): return
	if not await _start(): return
	root.size = Vector2i(1280,720)
	screen = game._lands
	panel = game.get_node("Home")._ledger
	bar = panel.bar
	if not await _copy() or not await _assign(): return
	var original: Dictionary = game.snapshot.lands.plots[PLOT]
	root.size = Vector2i(740,720)
	root.content_scale_factor = 1.25
	for i in 3: await process_frame
	if not await _replace(): return
	var candidates: Array = game.snapshot.lands.candidates
	if not _check(candidates.size() == 2 and candidates[0].id == original.guard,
			"для проверки замены нужны оба спутника"): return
	if not await _guarded(candidates[0], candidates[1]): return
	if not await _apart(candidates[0], candidates[1]): return
	if not await _recall(): return
	var text := await _summary()
	if not _check(game.snapshot.lands.plots[PLOT].guard == "" and text.contains("В карауле 0")
			and not text.contains("В карауле ·") and text.contains("№%s · Резерв · Свободен" % candidates[1].id),
			"после отзыва должна исчезнуть прежняя привязка к участку"): return
	print("RESOURCE_STRIP_ROSTER_OK")
	quit(0)
