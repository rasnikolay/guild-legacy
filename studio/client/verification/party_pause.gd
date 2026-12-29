extends SceneTree

# Входные кадры вымышленные. Ход соседнего отряда передаёт сеанс.
const Receipt := preload("res://r02/receipt/receipt.gd")
const Fight := preload("res://r02/fight/fight.gd")
const Field := preload("res://r02/field/field.gd")
const GEAR := {"wide":false, "chest":false, "gloves":false, "boots":false}
var fight: Fight
var requests := []
var failures := []


func _initialize() -> void:
	_run.call_deferred()


func pulse(_speed: int) -> String:
	_fail("Просмотр не должен сам рассчитывать бой")
	return "{}"


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)


func _frame(ids: Array, tick: int, cycle := 1) -> Dictionary:
	var heroes := []
	for i in ids.size():
		var id: String = ids[i]
		heroes.append({"hero_id":id, "actor_id":[0,101,102][i], "slot":i, "hp":28, "max_hp":30,
			"build":{"hero_id":id,"secondary":"cover" if id == "1" else null},
			"equipment":{"shapes":{"blade":"d"}}, "selected":1, "cooldown_ticks":96,
			"secondary_ticks":0, "brace_remaining":0})
	return {"run":{"id":"8","room":2,"scene_id":2,"route_id":2,"cycle":cycle,
			"speed":4,"paused":false,"tick":tick}, "tick":tick, "finished":false, "selected":1,
		"hero_hp":28,"hero_max":30, "heroes":heroes, "windups":[], "events":[],
		"targets":[{"id":1,"hp":18,"max_hp":18,"shield":0,"max_shield":0},
			{"id":2,"hp":19,"max_hp":19,"shield":0,"max_shield":0}]}


func _tap(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		root.push_input(event, true)


func _row(i: int) -> void:
	var hud := fight._party_hud
	var point := hud.global_position + Vector2(115, hud.row_center(i))
	var move := InputEventMouseMotion.new()
	move.position = point
	root.push_input(move, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _run() -> void:
	fight = preload("res://r02/fight/fight.tscn").instantiate()
	root.add_child(fight)
	fight.live = true
	fight.tempo_requested.connect(func(run: Dictionary): requests.append(run))
	fight.failed.connect(func(reason: String): failures.append(reason))
	if "impact" in OS.get_cmdline_user_args():
		await _impact()
		return
	if "guard_audio" in OS.get_cmdline_user_args():
		await _guard_audio()
		return
	if "loot" in OS.get_cmdline_user_args():
		_loot()
		return
	if "condition" in OS.get_cmdline_user_args():
		_condition()
		return
	if "mend" in OS.get_cmdline_user_args():
		await _mend()
		return
	if "cover" in OS.get_cmdline_user_args():
		for speed: int in [1, 4]:
			if not await _cover_at(speed):
				_fail("Прикрытие должно сохранить источник, паузу и темп ×%d" % speed)
				return
		if not _cover_report():
			_fail("Прикрытие должно дать одну строку только автору в подтверждённом зале")
			return
		print("GL_PARTY_COVER_OK")
		quit(0)
		return
	var ids := ["2","1","3"]
	var start := _frame(ids, 83)
	var motion := {"kind":"started","attack":"cover","tick":68,"contact_tick":84,
		"actor_id":101,"victim_id":1,"victim_ids":[1],"target_id":1,"action_id":17}
	start.windups = [motion]
	fight.start(self, 2, start, GEAR, true)
	await process_frame
	var info: Label = fight.get_node("HUD/Bottom/Message")
	var status: Label = fight.get_node("HUD/Bottom/Status")
	if fight._party_hud.paused_line(start.heroes[1], fight._field._contacts, start.windups) != "Подготовка · Прикрытие":
		_fail("Замах до контакта не должен сообщать о получателе")
		return
	var frame := _frame(ids, 87)
	var hit := motion.duplicate()
	hit.merge({"kind":"contact","tick":84,"damage":8,"hp":10,"cover_ids":[0]}, true)
	frame.events = [hit]
	frame.targets[0].hp = 10
	fight.apply_live(frame)
	fight.refresh_live({"gold":"25","metal":"2","heroes":[{"id":"1","name":"А"},{"id":"2","name":"А"}]})
	_row(1)
	if requests != [{"id":"8","speed":4,"paused":true}] or fight._speed != 0:
		_fail("Выбор должен запросить паузу только у наблюдаемого отряда")
		return
	fight.tempo_saved()
	if not status.text.ends_with("№1 А") or not info.text.begins_with("Прикрытие для №2") or fight._pause.text != "▶ ×4":
		_fail("Прикрытие должно указывать получателя по cover_ids, включая actor_id 0")
		return
	var contact = fight._field._contacts.get_child(0)
	var age: int = contact._age
	fight.apply_live(frame)
	await process_frame
	if contact._age != age or info.get_line_count() != 2 or info.get_visible_line_count() != 2:
		_fail("На паузе контакт должен сохраниться, а подпись поместиться в две строки")
		return
	_tap(KEY_LEFT)
	if not status.text.ends_with("№2 А") or info.text.contains("Прикрытие"):
		_fail("Стрелка должна выбрать тёзку без переноса чужого действия")
		return
	_tap(KEY_ESCAPE)
	if fight._observed_actor != -1 or fight._speed != 0 or requests.size() != 1:
		_fail("Обзор должен сохранить паузу без второго запроса")
		return
	_tap(KEY_SPACE)
	if requests.back() != {"id":"8","speed":4,"paused":false} or requests.size() != 2 or fight._speed != 4:
		_fail("Пробел должен вернуть прежний темп")
		return
	fight.tempo_saved()
	if fight._field._contacts.get_children() != [contact]:
		_fail("Продолжение не должно повторять контакт")
		return
	_row(1)
	fight.tempo_saved()
	fight.start(self, 2, _frame(ids, 1, 2), GEAR, true)
	if fight._observed_actor != -1 or fight._field._contacts.get_child_count() != 0:
		_fail("Новый цикл не должен наследовать обзор и контакт")
		return
	_row(1)
	if info.text.contains("для №2") or not info.text.begins_with("Мощный"):
		_fail("В новом цикле без контакта должна остаться только готовность")
		return
	fight.tempo_saved()
	_row(1)
	if fight._observed_actor != -1 or fight._speed != 0:
		_fail("Повторный выбор строки должен открыть обзор без продолжения")
		return
	_pair()


func _pair() -> void:
	var frame := _frame(["2","1"], 64)
	frame.heroes[0].interrupted = 1
	frame.heroes[1].hp = 0
	fight.start(self, 2, frame, GEAR, true)
	var neighbor := {"id":"9","slots":["","","3","",""],"speed":2,"paused":false,"room":1,"title":"Б"}
	var own := {"id":"8","slots":["2","1","","",""],"speed":4,"paused":true,"room":2,"title":"А"}
	var home := {"runs":[own,neighbor],"gold":"25","metal":"2"}
	_row(0)
	fight.tempo_saved()
	fight.refresh_live(home)
	var count := requests.size()
	_tap(KEY_RIGHT)
	neighbor.room = 2
	fight.refresh_live(home)
	var info: Label = fight.get_node("HUD/Bottom/Message")
	if (fight._observed_actor != 0 or not info.text.contains("Сорвано атак 1")
			or not fight.runs.buttons[1].text.contains("зал 2 · ×2") or fight.runs.buttons[1].disabled
			or requests.size() != count or fight._speed != 0 or not fight.accepts_pulse()):
		_fail("Обзор должен пропустить выбывшего и принять ход соседнего отряда")
		return
	var other := _frame(["3"], 64)
	other.run.id = "9"
	other.run.speed = 2
	other.heroes[0].slot = 2
	fight.start(self, 2, other, GEAR, true)
	if fight._observed_actor != -1 or fight._speed != 2 or info.text.contains("Сорвано") or not failures.is_empty():
		_fail("Смена группы должна очистить прежнего героя и сохранить её темп")
		return
	print("GL_PARTY_PAUSE_OK")
	quit(0)


# -- cover. Контакты из arena/balance_tests.rs, остальная сцена модельная.
func _cover_at(speed: int) -> bool:
	var start := _frame(["2","1","3"], 83)
	start.run.speed = speed
	start.targets[1].id = 4
	start.targets[1].hp = 6
	start.hero_hp = 26
	start.heroes[0].hp = 26
	var own := {"id":"8","slots":["2","1","3","",""],"speed":speed,"paused":false,"room":2,"title":"А"}
	var home := {"runs":[own],"gold":"25","metal":"2","heroes":[{"id":"1","name":"А"},{"id":"2","name":"А"}]}
	var cast := {"kind":"contact","attack":"cover","tick":84,"start_tick":68,"contact_tick":84,
		"actor_id":101,"victim_id":4,"target_id":4,"action_id":10,"damage":6,"hp":0,"cover_ids":[0]}
	var block := {"kind":"contact","attack":"counter","tick":86,"start_tick":70,"contact_tick":86,
		"actor_id":1,"victim_id":0,"target_id":1,"action_id":11,"damage":0,"hp":26,"threat":"pressure",
		"blocked":2,"raw_damage":2,"cover_blocked":2,"cover_actor_id":101,"cover_action_id":10}
	requests.clear()
	fight.start(self, 2, start, GEAR, true)
	fight.refresh_live(home)
	await process_frame
	var frame := start.duplicate(true)
	for tick in range(83 + speed, 88, speed):
		frame.tick = tick
		frame.run.tick = tick
		frame.events = []
		if tick > 84:
			frame.targets[1].hp = 0
			frame.heroes[1].useful_actions = {"cover":1}
		if tick - speed <= 84 and tick > 84:
			frame.events.append(cast)
		if tick == 87:
			frame.events.append(block)
		fight.apply_live(frame.duplicate(true))
	_row(1)
	fight.tempo_saved()
	own.paused = true
	fight.refresh_live(home)
	var info: Label = fight.get_node("HUD/Bottom/Message")
	var status: Label = fight.get_node("HUD/Bottom/Status")
	var contacts: Node2D = fight._field._contacts
	var saved := contacts.get_children()
	if (not failures.is_empty() or saved.size() != 2 or not fight.get_node("Field/Frame").is_visible_in_tree()
			or not status.text.ends_with("№1 А") or not info.text.begins_with("Прикрытие · блок для №2")
			or fight._pause.text != "▶ ×%d" % speed):
		return false
	var age: int = saved[1]._age
	fight.apply_live(frame)
	await process_frame
	if saved[1]._age != age or info.get_visible_line_count() != 2 or fight._speed != 0:
		return false
	_tap(KEY_LEFT)
	if not status.text.ends_with("№2 А") or info.text.contains("блок для"):
		return false
	_tap(KEY_RIGHT)
	if not info.text.begins_with("Прикрытие · блок для №2"):
		return false
	_tap(KEY_SPACE)
	fight.tempo_saved()
	own.paused = false
	fight.refresh_live(home)
	if (contacts.get_children() != saved or fight._speed != speed or info.text.contains("блок для")
			or requests != [{"id":"8","speed":speed,"paused":true},{"id":"8","speed":speed,"paused":false}]):
		return false
	# Повторное подключение камеры не воспроизводит контакты.
	frame.events = []
	fight.start(self, 2, frame, GEAR, true)
	fight.refresh_live(home)
	if contacts.get_child_count() != 0 or fight._observed_actor != -1:
		return false
	# Старый ответ без номера исходного действия не подтверждает поставщика.
	block.erase("cover_action_id")
	block.merge({"tick":87,"contact_tick":87,"start_tick":71}, true)
	frame.tick = 88
	frame.run.tick = 88
	frame.events = [block]
	fight.apply_live(frame)
	_row(1)
	fight.tempo_saved()
	if contacts.get_child_count() != 1 or info.text.contains("блок для"):
		return false
	_tap(KEY_SPACE)
	fight.tempo_saved()
	var down := frame.duplicate(true)
	down.tick = 89
	down.run.tick = 89
	down.heroes[1].hp = 0
	down.events = [{"kind":"contact","tick":88,"actor_id":1,"action_id":12,"victim_id":101,
		"target_id":1,"attack":"counter","damage":28,"hp":0,"blocked":0}]
	fight.apply_live(down)
	var cleared: bool = fight._observed_actor == -1 and not info.text.contains("блок для")
	fight.stop()
	return cleared and failures.is_empty()


func _cover_report() -> bool:
	fight.hide()
	var page: Receipt = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(page)
	var battle := {"room":3,"ticks":100,"reason":"Итог зала","advice":"","hero_hp":14,
		"damage_taken":1,"interrupted":0,"blocked":0,"brace_blocked":0,"useful":{},"mastery":{}}
	var members := []
	var rows := []
	for i in 3:
		var hero := {"hero_id":["2","1","3"][i],"actor_id":[0,101,102][i],"name":"А","xp":1}
		hero.merge(battle)
		members.append(hero)
		rows.append({"hero_id":hero.hero_id,"actor_id":hero.actor_id,"name":"А","room":2})
	rows[0].blocked = 3
	rows[1].merge({"useful":{"cover":1},"mastery":{"cover":1}})
	var previous := {"run_id":"8","attempt_id":"8","cycle":1,"battle":{"room":2,"ticks":200,"volley_hits":[{}]},
		"members":rows}
	var report := {"run_id":"8","attempt_id":"8","cycle":1,"room":3,"won":true,
		"seconds":"10 с","steps":"600","has_find":false,"battle":battle,"members":members,"last_room":previous}
	page.present(report)
	var summary: Label = page.get_node("%Battle/Summary")
	var line := "Зал 2 · Прикрытие · мастерство за зал +1"
	if summary.text.contains(line):
		return false
	page._tabs[1].pressed.emit()
	if summary.text.count(line) != 1 or page._sent:
		return false
	previous.cycle = 2
	page.present(report)
	page._tabs[1].pressed.emit()
	if summary.text.contains(line):
		return false
	previous.cycle = 1
	rows[1].erase("mastery")
	page.present(report)
	page._tabs[1].pressed.emit()
	return not summary.text.contains(line)


# -- mend. Два контакта одного действия у разных участников с одинаковым именем.
func _mend() -> void:
	var start := _frame(["2","1","3"], 75)
	start.heroes[1].build.secondary = "mend"
	start.hero_hp = 12
	start.heroes[0].hp = 12
	start.heroes[2].hp = 13
	fight.start(self, 2, start, GEAR, true)
	await process_frame
	var frame := start.duplicate(true)
	frame.tick = 79
	frame.run.tick = 79
	frame.hero_hp = 15
	frame.heroes[0].hp = 15
	frame.heroes[2].hp = 15
	frame.heroes[1].healing = {"given":5,"received":0,"uses":1,"mastery":1}
	var first := {"kind":"heal","attack":"mend","action_id":5,"actor_id":101,"target_id":0,
		"victim_id":0,"start_tick":60,"contact_tick":76,"tick":76,"restored":3,"hp":15}
	var second := first.duplicate()
	second.merge({"target_id":102,"victim_id":102,"restored":2}, true)
	frame.events = [first, second]
	fight.apply_live(frame)
	_row(1)
	fight.tempo_saved()
	fight.refresh_live({"gold":"5","metal":"2","heroes":[{"id":"2","name":"А"},{"id":"3","name":"А"}]})
	await process_frame
	var info: Label = fight.get_node("HUD/Bottom/Message")
	var contacts: Node2D = fight._field._contacts
	if (not failures.is_empty() or requests != [{"id":"8","speed":4,"paused":true}]
			or contacts.get_child_count() != 2 or info.get_visible_line_count() != 2
			or info.text.get_slice("\n", 0) != "Лечение · №2 +3 ОЗ · №3 +2 ОЗ"):
		_fail("На паузе одно лечение должно показать прибавку каждого получателя")
		return
	var other = contacts.get_child(1)
	other.action_id = 6
	var line := fight._party_hud.paused_line(frame.heroes[1], contacts, [])
	if line != "Лечение · №2 +3 ОЗ":
		_fail("Контакт другого действия не должен попасть в ту же строку")
		return
	print("GL_PARTY_MEND_OK")
	quit(0)


func _condition() -> void:
	var frame := _frame(["1", "2"], 15)
	frame.run.difficulty = 1
	frame.location = "Путь"
	var label: Label = fight.get_node("HUD/Top/Location")
	for key in ["fortified", "practice_hard", "", "unknown"]:
		frame.condition = key
		fight.start(self, 2, frame, GEAR, true)
		var expected := "Зал 2 из 3"
		if key == "fortified":
			expected += " · Укрепление"
		elif key == "practice_hard":
			expected += " · Усиленная"
		if label.text != expected + " · Путь" or fight._speed != 4 or not failures.is_empty():
			_fail("Условие должно зависеть только от кадра и не менять темп")
			return
	print("GL_PARTY_CONDITION_OK")
	quit(0)


func _loot() -> void:
	var frame := _frame(["1", "2"], 15)
	frame.run.goal_name = "Клинок +8 · по группе +3"
	frame.run.goal_selected = true
	var info: Label = fight.get_node("HUD/Bottom/Message")
	fight.start(self, 2, frame, GEAR, true)
	var text := "Ищем · Клинок +8 · по группе +3"
	if not info.text.begins_with(text) or fight._pause.accessibility_description != text:
		_fail("До выдачи нужно показать, что ищет наблюдаемый отряд")
		return
	frame.run.id = "9"
	frame.run.goal_selected = false
	fight.start(self, 2, frame, GEAR, true)
	if info.text.contains(text) or not fight._pause.accessibility_description.is_empty() or not failures.is_empty():
		_fail("Название цели не должно переходить к другому отряду")
		return
	print("GL_PARTY_LOOT_OK")
	quit(0)


func _guard_audio() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		_fail("Проверка блока разрешена только с Dummy")
		return
	const Mixer := preload("res://features/sound/mixer.gd")
	const Effects := preload("res://features/sound/effects.gd")
	var settings := ConfigFile.new()
	Mixer.apply(settings, false)
	var before := _frame(["1", "2"], 79)
	before.heroes[0].build.secondary = "brace_hit"
	var after := before.duplicate(true)
	after.tick = 83
	after.run.tick = 83
	after.events = [{"kind":"contact","attack":"counter","tick":80,"start_tick":64,"contact_tick":80,
		"actor_id":1,"victim_id":0,"target_id":1,"action_id":6,"damage":0,"hp":28,"threat":"pressure",
		"blocked":2,"raw_damage":2,"brace_blocked":2,"brace_action_id":5}]
	var player: AudioStreamPlayer = fight.get_node("Sound")._impact
	fight.start(self, 2, after, GEAR, false)
	if player.playing or player.bus != Mixer.EFFECTS:
		_fail("Открытие снимка должно быть тихим, выход только через GL Effects")
		return
	for key in ["effects", "effects_muted", "silent", "local"]:
		settings.set_value("audio", "effects", 0 if key == "effects" else 60)
		settings.set_value("audio", "effects_muted", key == "effects_muted")
		Mixer.apply(settings, key == "silent")
		fight.start(self, 2, before, GEAR, key == "local")
		fight.apply_live(after)
		if player.playing:
			_fail("Выключенный канал не должен запускать клип " + key)
			return
	var waiting := after.duplicate(true)
	waiting.events[0].erase("brace_action_id")
	fight.start(self, 2, before, GEAR, false)
	fight.apply_live(waiting)
	if not player.playing or player.stream != Effects.SCUFF:
		_fail("Общий блок без источника не доказывает применение приёма")
		return
	fight.start(self, 2, before, GEAR, false)
	fight.apply_live(after)
	if not player.playing or player.stream != Effects.BLOCK:
		_fail("На ×4 фактический блок должен прозвучать при переходе 79 → 83")
		return
	fight._set_speed(0)
	fight.tempo_saved()
	fight._set_speed(4)
	fight.tempo_saved()
	fight.apply_live(after)
	if player.playing or not failures.is_empty():
		_fail("Возврат с паузы не должен повторять контакт")
		return
	fight.stop()
	for voice: AudioStreamPlayer in fight.get_node("Sound").get_children():
		voice.stop()
		voice.stream = null
	fight.queue_free()
	fight = null
	# Dummy освобождает завершённые голоса при следующем смешивании.
	await process_frame
	await create_timer(0.15).timeout
	await process_frame
	print("GL_PARTY_GUARD_AUDIO_OK")
	quit(0)


# Два автора на одном силуэте, один из них задевает ещё одну цель.
# Проверяется отрисованный кадр в изолированном окне, без расчёта боя.
func _impact() -> void:
	var start := _frame(["1","2"], 75)
	start.run.attempt_id = "81"
	start.heroes[0].build.secondary = "sweep"
	# Приём начат на 60, его откат заканчивается на 150.
	start.heroes[0].secondary_ticks = 150 - start.tick
	start.targets[0].max_shield = 12
	start.targets[0].shield = 12
	fight.start(self, 2, start, GEAR, true)
	var field: Field = fight._field
	var frame := start.duplicate(true)
	frame.tick = 79
	frame.run.tick = 79
	frame.heroes[0].secondary_ticks = 150 - frame.tick
	frame.targets[0].shield = 0
	frame.targets[0].hp = 14
	frame.targets[1].hp = 14
	var first := {"kind":"contact","attack":"sweep","tick":76,"start_tick":60,"contact_tick":76,
		"actor_id":0,"victim_id":1,"target_id":1,"action_id":5,"damage":0,"hp":18,"shield_loss":8,"shield":4}
	var next := {"kind":"contact","attack":"basic","tick":76,"start_tick":60,"contact_tick":76,
		"actor_id":101,"victim_id":1,"target_id":1,"action_id":6,"damage":4,"hp":14,"shield_loss":4,"shield":0}
	var second := first.duplicate()
	second.merge({"victim_id":2,"target_id":2,"damage":5,"hp":14,"shield_loss":0,"shield":0}, true)
	frame.events = [first, next, second, next.duplicate()]
	var wrong := frame.duplicate(true)
	wrong.run.attempt_id = "82"
	field.present(wrong)
	if field._contacts.get_child_count() != 0:
		_fail("Чужая попытка не должна запускать отклик")
		return
	fight.apply_live(frame)
	await RenderingServer.frame_post_draw
	var hud := fight._party_hud
	if not hud._readiness(hud._heroes[0]).contains("Размах 1,2 с"):
		_fail("После попадания должен отображаться остаток отката приёма")
		return
	var hits := field._contacts.get_children()
	if hits.size() != 3 or not failures.is_empty():
		_fail("Нужны три разных попадания без повтора пакета")
		return
	if (not hits[0].fan or hits[1].fan or not hits[2].fan or hits[0].facet != 0
			or hits[1].facet != 1 or hits[2].facet != -1 or hits[0].broken or not hits[1].broken
			or hits[2].broken or not field._members[0]._model._wide_press):
		_fail("Грани и раскол должны совпасть с получателями и последним снятием щита")
		return
	var advancing := frame.duplicate(true)
	advancing.events = []
	advancing.run.paused = true
	advancing.tick = 83
	advancing.run.tick = 83
	field.present(advancing)
	field.present(frame)
	if hits[0].response != 1.0 or field._contacts.get_children() != hits:
		_fail("Пауза и повторный снимок не меняют отклик")
		return
	advancing.run.paused = false
	for i in range(1, 8):
		advancing.tick = 79 + 4 * i
		advancing.run.tick = advancing.tick
		field.present(advancing)
		if i < 7 and (field._contacts.get_child_count() != 3 or not is_equal_approx(hits[0].response, (7 - i) / 7.0)):
			_fail("Отклик должен угасать по активным кадрам")
			return
	if field._contacts.get_child_count() != 0:
		_fail("После седьмого кадра отклик и старый след должны исчезнуть")
		return
	var blocked := {"kind":"contact","attack":"counter","tick":108,"start_tick":92,"contact_tick":108,
		"actor_id":1,"victim_id":101,"target_id":1,"action_id":9,"damage":0,"hp":28,"threat":"pressure",
		"blocked":2,"raw_damage":2,"cover_blocked":2,"cover_actor_id":0,"cover_action_id":8}
	advancing.events = [blocked]
	advancing.tick = 111
	advancing.run.tick = 111
	field.present(advancing)
	var shield = field._contacts.get_child(0)
	if shield.school == null or shield.school._source != 0 or shield.school._cover != 2 or shield.victim_id != 101:
		_fail("Поглощение должно остаться у получателя с точным автором")
		return
	fight.stop()
	print("GL_PARTY_IMPACT_OK")
	quit(0)
