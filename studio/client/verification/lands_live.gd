extends SceneTree

# Только новая временная кампания. Путь не принимается снаружи.
const Lands := preload("res://studio/lands/lands.gd")
const TEST_PLOT := 2
var screen: Lands
var bridge: Object
var pending: Array[Dictionary] = []
var failed := false
var copied := false

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, clue: String) -> bool:
	if not condition:
		failed = true
		push_error(clue)
	return condition

func _request(command: Dictionary) -> Dictionary:
	if not _check(bridge.submit(JSON.stringify(command)), "Команда " + command.op):
		return {}
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var raw: String = bridge.poll()
		if raw.is_empty():
			OS.delay_msec(1)
			continue
		var answer: Variant = JSON.parse_string(raw)
		if _check(answer is Dictionary and answer.get("ok") == true, "Ответ " + command.op):
			return answer
		return {}
	_check(false, "Срок ответа " + command.op)
	return {}

func _pump() -> bool:
	if not _check(not pending.is_empty(), "Ожидается запрос"): return false
	while not pending.is_empty():
		var answer := _request(pending.pop_front())
		if answer.is_empty(): return false
		if not screen.receive(answer):
			if not _check(not copied and answer.page == "saves" and answer.view.preview is Dictionary and pending.is_empty(),
					"Перенос должен закрыть карту без повтора приказа"): return false
			copied = true
			var result := _request({"op":"confirm_copy", "key":answer.view.preview.key})
			if not _check(result.get("page") == "home", "Перенос должен вернуть во двор"): return false
			screen.open(TEST_PLOT)
	return true

func _choose(index: int) -> bool:
	if not is_instance_valid(screen._dialog): screen._guard.pressed.emit()
	var dialog := screen._dialog
	if not _check(is_instance_valid(dialog) and index < dialog._choices.size() and not dialog._choices[index].disabled,
			"Доступность спутника"): return false
	dialog._choices[index].pressed.emit()
	dialog.action.pressed.emit()
	return _pump()

func _plot() -> Dictionary:
	return screen._data.plots[TEST_PLOT]

func _run() -> void:
	var home := OS.get_environment("HOME")
	var saves := OS.get_user_data_dir().path_join("lands-%d" % Time.get_ticks_usec())
	if DisplayServer.get_name() != "headless" or not home.begins_with("/private/tmp/gl-") \
			or OS.get_environment("CFFIXED_USER_HOME") != home or not saves.begins_with(home + "/") \
			or DirAccess.dir_exists_absolute(saves) or DirAccess.make_dir_absolute(saves) != OK:
		push_error("Нужен изолированный HOME и новый каталог.")
		quit(1)
		return
	create_timer(95).timeout.connect(func(): quit(1))
	bridge = ClassDB.instantiate(&"GuildStudio")
	var init := {"op":"init", "root":saves.path_join("r02-studio-v4")}
	if _request(init).is_empty():
		quit(1)
		return
	screen = Lands.new()
	root.add_child(screen)
	screen.requested.connect(func(command): pending.append(command))
	if not await _exercise():
		quit(1)
		return
	bridge = ClassDB.instantiate(&"GuildStudio")
	var again := _request(init)
	if not again.is_empty():
		var plot: Dictionary = again.home.lands.plots[TEST_PLOT]
		_check(plot.guard == "" and plot.owned and plot.level == 1, "Повторный вход должен сохранить улучшение и отзыв")
	if not failed: print("GL_LANDS_LIVE_OK")
	quit(1 if failed else 0)

func _exercise() -> bool:
	screen.open(TEST_PLOT)
	if not _pump(): return false
	if not _check(screen._index == TEST_PLOT, "Вход из ячейки ресурса"): return false
	if not _choose(0): return false
	if not _check(screen._data.candidates.size() == 1, "Найм первого спутника"): return false
	if not _choose(0): return false
	if copied and _plot().guard == "":
		if not _choose(0): return false
	var guard: String = _plot().guard
	if not _check(guard != "" and _plot().rate == _plot().base_rate, "Начало караула"): return false
	if not _choose(1) or not _choose(1): return false
	if not _check(_plot().guard != guard and screen._data.candidates[0].free, "Замена должна освободить первого"): return false
	var snapshot := FileAccess.open("user://lands.dat", FileAccess.WRITE)
	snapshot.store_var(screen._data)
	snapshot.close()
	print("GL_LANDS_GUARD_OK")
	while not _plot().can_upgrade:
		await process_frame
		if not pending.is_empty() and not _pump(): return false
	var expected: String = _plot().upgraded_rate
	screen._improve.pressed.emit()
	screen._dialog.action.pressed.emit()
	if not _pump(): return false
	if not _check(_plot().remaining_secs > 0 and not _plot().can_upgrade, "Заказ должен запустить таймер"): return false
	print("GL_LANDS_UPGRADE_OK")
	while _plot().remaining_secs > 0:
		await process_frame
		if not pending.is_empty() and not _pump(): return false
	_check(_plot().rate == expected and _plot().level == 1, "Доход должен обновиться по завершении")
	screen._recall.pressed.emit()
	screen._dialog.action.pressed.emit()
	if not _pump(): return false
	_check(_plot().rate == "0" and _plot().owned, "Отзыв сохраняет землю и останавливает добычу")
	screen._back.pressed.emit()
	return _pump() and not screen.visible
