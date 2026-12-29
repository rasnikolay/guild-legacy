extends SceneTree

const Role := preload("res://r02/insignia/role.gd")

# Внешний сценарий для PCK. Только свежая кампания в проверенной песочнице.
var _game
var _deadline: int
var _confirmations: Array[String] = []


func _initialize() -> void:
	_deadline = Time.get_ticks_msec() + 19000
	_run.call_deferred()


func _check(ok: bool, clue: String) -> bool:
	if not ok:
		push_error(clue)
		quit(1)
	return ok


func _wait(page: String) -> bool:
	while Time.get_ticks_msec() < _deadline:
		await process_frame
		if _game.page == "blocked" or not _game.last_error.is_empty():
			break
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		elif _game.page == page:
			for frame in 14:
				await process_frame
			return _check(_game.page == page and _game.pending.is_empty() and _game.last_error.is_empty(),
				"Переход не завершён: " + page)
	return _check(false, "Не открыт экран " + page)


func _click(button: Button) -> bool:
	if not _check(button.is_visible_in_tree() and not button.disabled, "Недоступно действие " + str(button.name)):
		return false
	var move := InputEventMouseMotion.new()
	move.position = button.get_global_rect().get_center()
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = move.position
		event.pressed = pressed
		root.push_input(event, true)
	return true


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		root.push_input(event, true)


func _unspent() -> bool:
	return _game.snapshot.wins == "1" and _game.snapshot.gold == "5" and _game.snapshot.metal == "2" and _confirmations.is_empty()


func _price(lesson) -> bool:
	return (lesson.is_visible_in_tree() and lesson._selected == "training" and not lesson._training
		and lesson._cancel.is_visible_in_tree() and lesson._cancel.has_focus()
		and lesson._apply.is_visible_in_tree() and not lesson._apply.disabled
		and lesson._apply.text == "Открыть первые умения" and not lesson._offer.get("key", "").is_empty()
		and int(lesson._offer.gold) == 5 and int(lesson._offer.metal) == 2
		and lesson._cost.is_visible_in_tree() and lesson._cost.text.contains("5 золота")
		and lesson._cost.text.contains("2 металла") and lesson._cost.text.contains("Останется")
		and not lesson._offer.effect.is_empty() and lesson._offer.effect == lesson._actions.training.effect
		and lesson._note.is_visible_in_tree() and lesson._note.text.contains("Откроются два приёма")
		and not lesson._actions.sweep.available and _unspent())


# Только проверка ссылок на вымышленных ответах, без изменения кампании.
func _lesson_links() -> bool:
	const Briefing := preload("res://studio/briefing.gd")
	var lesson := {"training":false, "watch":false, "infirmary":false, "action_ids":["training"]}
	var chapter := {"stage":"complete", "lesson":lesson}
	var home := {"briefing":chapter}
	var action := {"id":"training", "selected":false, "available":false}
	var view := {"skills":{"actions":[action]}, "support_enabled":true}
	if not _check(Briefing.fresh_lesson("training", home, view), "При нехватке средств условия должны остаться видны"):
		return false
	lesson.training = true
	lesson.action_ids = ["watch", "infirmary"]
	for id in ["watch", "infirmary"]:
		action.id = id
		if not _check(Briefing.fresh_lesson(id, home, view), "Нужна точная ссылка на выбранный урок"):
			return false
		lesson[id] = true
		if not _check(not Briefing.fresh_lesson(id, home, view), "Оплаченное действие не должно открыться повторно"):
			return false
	lesson.action_ids = []
	return _check(Briefing.lessons(chapter).is_empty() and Briefing.lessons({}).is_empty(),
		"Без актуальных условий не должно быть ссылок на уроки")


func _front_focus(fight) -> bool:
	var field = fight._field
	var origin: Vector2 = field._members[0].position
	return _check(field._focus._pick(origin + Vector2.UP * 114) == 0
		and field._focus._pick(origin + Vector2.UP * 116) == -1,
		"Одиночный герой должен выбираться в пределах увеличенной фигуры")


func _battle_role(fight) -> bool:
	var party = fight._party_hud
	if not _check(party.is_visible_in_tree() and party._heroes.size() == 1
			and party._badges[0].is_visible_in_tree() and party._badges[0].accessibility_name == "Мечник",
			"Первый бой должен показать класс участника до тренировки"): return false
	var member: Dictionary = party._heroes[0].duplicate(true)
	member.build = {"hero_id":member.hero_id, "secondary":"mend"}
	if not _check(Role.from_build(member) == "healer", "Класс должен определяться набором боя"): return false
	member.build.hero_id = "99"
	if not _check(Role.from_build(member) == "", "Чужой набор не должен менять класс героя"): return false
	member.build = {"hero_id":member.hero_id}
	return _check(Role.from_build(member) == "", "Старый снимок без приёма не доказывает класс")


func _interrupt_target(fight) -> bool:
	var event := {"attack":"counter", "tick":16, "actor_id":2, "target_id":2,
		"victim_id":101, "by_actor_id":0, "by_action_id":7}
	var hit := {"kind":"contact", "tick":16, "actor_id":0, "action_id":7,
		"attack":"power_strike", "victim_id":2, "target_id":2}
	var frame := {"heroes":[{"actor_id":0,"hero_id":"3","selected":1},
		{"actor_id":101,"hero_id":"1"}], "events":[event,hit]}
	event.kind = "interrupted"
	event.reason = "stagger"
	if not _check(fight._interrupt_caption(frame,event) == "№3 сорвал замах цели 2",
			"Подпись должна различать автора, союзника и прежнюю цель"): return false
	for field in ["tick", "action_id", "actor_id", "victim_id"]:
		hit[field] += 1
		if not _check(fight._interrupt_caption(frame,event) == "",
				"Чужой контакт не должен подтверждать срыв по полю " + field): return false
		hit[field] -= 1
	return true


func _isolated(folder: String) -> bool:
	var home := OS.get_environment("HOME")
	if not home.begins_with("/private/tmp/gl-") or home != home.simplify_path() \
			or home != OS.get_environment("CFFIXED_USER_HOME") or not OS.get_user_data_dir().begins_with(home + "/") \
			or folder != home.path_join("gl-studio-study_entry"):
		return false
	var parent := DirAccess.open("/private/tmp")
	for part in home.trim_prefix("/private/tmp/").split("/"):
		if parent == null or parent.is_link(part) or parent.change_dir(part) != OK:
			return false
	var work := DirAccess.open(home)
	if work == null or work.is_link(folder):
		return false
	var campaign := DirAccess.open(folder)
	if campaign == null or campaign.is_link(".gl-test"):
		return false
	campaign.include_hidden = true
	if not campaign.get_directories().is_empty() or campaign.get_files() != PackedStringArray([".gl-test"]):
		return false
	var marker := FileAccess.open(folder.path_join(".gl-test"), FileAccess.READ)
	return marker != null and marker.get_length() == 0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name() == "headless" and args.size() == 2 and args[1] == "check"
			and _isolated(args[0]), "Нужна изолированная проверка"):
		return
	var scene := load("res://studio/main.tscn") as PackedScene
	if not _check(scene != null, "Не загружена обычная сцена"): return
	_game = scene.instantiate()
	_game.studio_root = args[0].path_join("r02-studio-v4")
	_game.muted = true
	root.add_child(_game)
	if not await _wait("home"): return
	if not _check(_game.snapshot.wins == "0", "Нужна новая кампания"): return
	if not _click(_game.get_node("Home")._buttons.begin): return
	if not await _wait("map"): return
	if not _click(_game.get_node("Map")._depart): return
	if not await _wait("fight"): return
	if not _battle_role(_game.get_node("Fight")): return
	if not _front_focus(_game.get_node("Fight")): return
	if not _interrupt_target(_game.get_node("Fight")): return
	_tap(KEY_4)
	if not await _wait("receipt"): return
	var receipt = _game.get_node("Receipt")
	if not _check(_unspent() and receipt.research_id == "training", "Первый итог должен предложить доступное улучшение"): return
	var origin: Dictionary = receipt._attempt
	var links: Dictionary = receipt._overview.links
	if not _check(links.size() == 1, "После первой победы нужно одно доступное направление"): return
	var choice: Button = links.keys()[0]
	var pair: Vector2i = links[choice]
	receipt.get_node("%Scroll").ensure_control_visible(choice)
	await process_frame
	if not _click(choice) or not await _wait("map"): return
	var screen = _game.get_node("Map")
	if not _check(screen.selection() == pair and not screen._retrying and screen._cards[screen._selected].has_focus()
			and _game.snapshot.runs.is_empty() and _unspent(), "Цель должна открыть карту без повтора и затрат"): return
	_tap(KEY_ESCAPE)
	if not await _wait("receipt"): return
	if not _check(receipt._attempt.run_id == origin.run_id and receipt._attempt.attempt_id == origin.attempt_id
			and receipt._overview.links.get(root.gui_get_focus_owner()) == pair and _unspent(),
			"Esc должен вернуть фокус к направлению исходного итога"): return
	var progress = _game.get_node("Progress")
	progress.skill_requested.connect(func(request: Dictionary):
		if request.op == "confirm":
			_confirmations.append(request.key)
	)
	var training: Button = receipt._training
	if not _check(training.text == "К умениям" and receipt.research_id == "training"
			and receipt.get_node("%Scroll").scroll_vertical == 0 and not receipt.get_node("%Bag").visible,
			"После возврата первые умения должны быть доступны сразу в кратком итоге"): return
	if not _click(training): return
	if not await _wait("progress"): return
	var lesson = progress._lesson
	if not _check(_price(lesson), "Первый просмотр должен показать цену до списания"): return
	var old: String = lesson._offer.key
	_tap(KEY_ESCAPE)
	if not await _wait("progress"): return
	if not _check(_unspent() and lesson._offer.is_empty() and lesson._selected == "training"
			and not lesson._training and not lesson._cancel.visible and lesson._apply.has_focus()
			and lesson._apply.text == "Проверить стоимость", "Отмена должна сохранить средства и выбор"): return
	if not _click(lesson._apply): return
	if not await _wait("progress"): return
	if not _check(_price(lesson) and lesson._offer.key != old, "Нужен повторный просмотр с новым ключом"): return
	var fresh: String = lesson._offer.key
	if not _click(lesson._apply): return
	if not await _wait("progress"): return
	if not _check(_confirmations == [fresh] and _game.snapshot.gold == "0" and _game.snapshot.metal == "0"
			and _game.snapshot.wins == "1" and lesson._training and lesson._offer.is_empty(),
			"Должно пройти одно подтверждение по свежей цене"): return
	if not _click(lesson._cards[lesson.IDS.find("sweep")]): return
	if not _check(lesson._selected == "sweep" and lesson._actions.sweep.available
			and lesson._apply.is_visible_in_tree() and not lesson._apply.disabled
			and lesson._apply.text == "Примерить приём" and _confirmations == [fresh],
			"Должна открыться проверка нового действия"): return
	if not _lesson_links(): return
	print("GL_STUDY_ENTRY_CHECK_OK")
	quit(0)
