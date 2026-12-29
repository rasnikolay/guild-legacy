extends SceneTree

var _game
var _folder: String
var _shot := false
var _failed := false
var _limit := 0
var _paused_frames := 0

func _initialize() -> void:
	_limit=Time.get_ticks_msec()+40000
	_run.call_deferred()

func _check(condition: bool, clue: String) -> bool:
	if condition:
		return true
	if not _failed:
		push_error(clue)
		_failed=true
		quit(1)
	return false

func _page(expected: String, wait := 8) -> bool:
	for frame in 2200:
		if not _game.pending.is_empty():
			OS.delay_msec(2)
		await process_frame
		if _game.page=="blocked" or not _game.last_error.is_empty() or Time.get_ticks_msec()>_limit:
			break
		if _game.page==expected and _game.pending.is_empty():
			for _i in wait:
				await process_frame
			return true
	return _check(false,"Не открыт %s, сейчас %s, %s. %s" % [expected,_game.page,_game.pending,_game.last_error])

func _picture(title: String) -> void:
	if not _shot:
		return
	for _i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image!=null and image.save_png(_folder.path_join(title+".png"))==OK,"Не записан тестовый кадр")

func _tap(key: Key) -> void:
	for state in [true,false]:
		var event=InputEventKey.new()
		event.keycode=key
		event.pressed=state
		root.push_input(event,true)

func _press(button: Button) -> void:
	if not _check(button!=null and button.is_visible_in_tree() and not button.disabled,"Недоступна кнопка %s" % button):
		return
	_click(button.get_global_rect().get_center())


func _click(point: Vector2) -> void:
	var move:=InputEventMouseMotion.new()
	move.position=point
	root.push_input(move,true)
	for state in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=point
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=state
		root.push_input(event,true)


func _crossing(fight: Control, target: int, budget: int) -> bool:
	# Движение начинается после подтверждения скорости и идёт по тактам физики.
	if not await _page("fight", 0): return false
	for _frame in budget:
		if fight._cross_steps >= target: break
		await physics_frame
	return _check(fight._cross_steps >= target, "Переход остановился на %d из %d" % [fight._cross_steps, target])


func _saved_body() -> Dictionary:
	var path: String = _game.studio_root.path_join("studio-current.bin")
	var record: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return record.body if record is Dictionary and record.get("body") is Dictionary else {}


func _count_pause() -> void:
	# Во дворе и справочнике поход получает один такт за кадр физики без команды.
	if _game.page in ["home", "journal"] and _game.pending.is_empty():
		_paused_frames += 1


func _journal(home: Control) -> void:
	if not home._sheet.visible: _press(home._menu)
	_press(home._buttons.journal)


func _paused_journal(home: Control, journal: Control, tick: int) -> bool:
	_paused_frames = 0
	physics_frame.connect(_count_pause)
	_tap(KEY_ESCAPE)
	if not await _page("home"): return false
	var expected := _saved_body()
	var runs: Array = _game.snapshot.runs.duplicate(true)
	var revision: String = _game.snapshot.revision
	if not _check(int(_game.snapshot.room) == 2 and _game.snapshot.gold == "0" and runs.size() == 1
			and runs[0].paused and runs[0].speed == 4 and runs[0].tick == tick,
			"Неверная точка после выхода"): return false
	if not _check(expected.get("revision") == int(revision) and expected.get("samples") is Array
			and expected.samples.size() == 1 and expected.samples[0] is Dictionary
			and expected.samples[0].get("time") is Array and not expected.samples[0].time.is_empty()
			and expected.samples[0].get("paused") != null,
			"Не сохранён один приостановленный поход"): return false
	_journal(home)
	if not await _page("journal"): return false
	if not _check(journal._entries.size() == 1 and journal._entries[0].observations.size() == 1
			and not journal._entries[0].body.is_empty() and journal._entries[0].sources.is_empty(),
			"Справочник показал чужой этап"): return false
	if not _check(_game.snapshot.revision == revision and _game.snapshot.runs == runs and _saved_body() == expected,
			"Открытие справочника изменило запись или поход"): return false
	physics_frame.disconnect(_count_pause)
	_tap(KEY_ESCAPE)
	if not await _page("home"): return false
	if not _check(journal._rows.is_empty() and journal._reader == null and journal._entries.is_empty(),
			"После закрытия сохранены старые строки справочника"): return false
	# Возврат записывает накопленное время один раз. В секунде 240 единиц, такт даёт 4.
	if not _check(_paused_frames > 0, "На паузе не прошло ни одного такта"): return false
	expected.revision += 1
	expected.samples[0].time[0] += 4 * _paused_frames
	expected.samples[0].paused += 4 * _paused_frames
	revision = str(int(expected.revision))
	if not _check(_game.snapshot.revision == revision and _game.snapshot.runs == runs and _saved_body() == expected,
			"При возврате должна сохраниться только пауза за %d тактов и одна ревизия" % _paused_frames): return false
	if not home._sheet.visible: _press(home._menu)
	_press(home.runs.buttons[0])
	if not await _page("fight"): return false
	return _check(_game.snapshot.revision == revision and int(_game.snapshot.room) == 2
			and _game.snapshot.runs == runs and _saved_body() == expected, "Продолжение изменило запись")


func _run() -> void:
	var args:=OS.get_cmdline_user_args()
	if not _check(args.size()>=2,"Нужна отдельная пустая папка для проверки"):
		return
	_folder=args[0].simplify_path()
	_shot="frames" in args
	if not _check(_folder.is_absolute_path() and _folder.get_file().begins_with("gl-studio-")
			and FileAccess.file_exists(_folder.path_join(".gl-test")),"Нет метки тестовой папки"):
		return
	var packed=load("res://studio/main.tscn")
	if not _check(packed!=null,"Студия не загружена"):
		return
	_game=packed.instantiate()
	_game.muted=true
	_game.studio_root=_folder.path_join("r02-studio-v4")
	root.add_child(_game)
	if not await _page("home"):
		return
	var home=_game.get_node("Home")
	var gear=_game.get_node("Gear")
	var hero=_game.get_node("Outdoors/Actors/Hero")
	var journal=_game.get_node("Journal")
	var forge=_game.get_node("Forge")
	var fight=_game.get_node("Fight")
	if args[1]=="reopen":
		if not _check(_game.snapshot.wins=="1" and _game.snapshot.gold=="2" and _game.snapshot.metal=="0"
				and _game.snapshot.attack=="9","Изменение не восстановилось"):
			return
		_press(home._buttons.gear)
		if not await _page("gear"): return
		if not _check(gear._worn().rank=="+1" and gear._worn().shape==_game.snapshot.equipment.shapes.blade
				and hero._blade_trim==hero.BLADE_TRIM[gear._worn().shape],
				"После запуска потеряна заточка или форма"): return
		print("GL_STUDIO_REOPEN_OK")
	elif args[1]=="play":
		if not _check(_game.snapshot.wins=="0" and _game.snapshot.attack=="5","Исходная копия отличается"): return
		await _picture("home")
		_journal(home)
		if not await _page("journal"): return
		if not _check(journal._blank.visible and journal._entries.is_empty() and journal._reader==null,
				"В справочнике появилась неподтверждённая запись"): return
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		if home._sheet.visible: _tap(KEY_ESCAPE)
		_press(home._buttons.progress)
		if not await _page("progress"): return
		await _picture("progress")
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		_press(home._buttons.trial)
		if not await _page("trial"): return
		await _picture("trial")
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		_press(home._buttons.begin)
		if not await _page("map"): return
		_press(_game.get_node("Map")._depart)
		_tap(KEY_SPACE)
		if not await _page("fight"): return
		var tick: int=fight._view.tick
		if not _check(tick==0 and fight._speed==0,"Пауза при входе должна опередить первый шаг"): return
		if not _check(hero._blade_trim!=Vector2.ZERO and hero._blade_trim==fight._field._hero._model._blade_trim,
				"В бою показан другой предмет"): return
		await _picture("paused")
		await physics_frame
		if not _check(fight._speed==0 and tick==int(fight._view.tick),"Пауза двигает бой"): return
		_tap(KEY_4)
		if not _check(fight._speed==4,"Скорость не переключена"): return
		var pause_sent := false
		for frame in 1100:
			if not pause_sent and fight.between_rooms():
				_tap(KEY_SPACE)
				pause_sent = true
			if not _game.pending.is_empty():
				OS.delay_msec(2)
			await process_frame
			if _game.page!="fight" or fight._room==2:
				break
		if not _check(pause_sent and fight._speed==0 and fight._cross_steps==0,
				"Пауза при записи должна остановить начало перехода"): return
		if not _check(fight._hud._group.size() == 5 and fight._party_hud.is_visible_in_tree()
				and fight._hud._status.text.contains("ПАУЗА") and fight._resume == 4,
				"Переход должен сохранить темп и показать участников"): return
		_press(fight._hud._tempo._pause)
		if not _check(_game.page=="fight" and int(_game.snapshot.room)==2 and fight._speed==4,"Не получен второй зал. Экран %s, зал %d, скорость %d, шаг %s, команда %s, фаза %d, причина %s" % [_game.page,_game.snapshot.room,fight._speed,fight._view.get("tick",-1),_game.pending,fight._phase,_game.last_error]): return
		if not await _crossing(fight, 200, 60): return
		_tap(KEY_SPACE)
		var arrival_tick := int(fight._view.tick)
		var foe = fight._field._targets[2]
		var point: Vector2 = foe.global_position + Vector2(0, -25)
		var focus_before: int = fight._view.selected
		_click(point)
		if not _check(int(fight._view.selected)==focus_before and int(fight._view.tick)==arrival_tick and arrival_tick in range(4),
				"Щелчок не должен менять решение героя"): return
		if not await _paused_journal(home, journal, arrival_tick): return
		if not _check(fight._speed == 0 and fight._resume == 4 and fight._view.tick == arrival_tick,
				"Продолжение должно сохранить паузу и скорость"): return
		_tap(KEY_4)
		for frame in 1100:
			if not _game.pending.is_empty():
				OS.delay_msec(2)
			await process_frame
			if _game.page!="fight" or fight._room==3:
				break
		if not _check(int(_game.snapshot.room)==3,"Не получен третий зал"): return
		if not await _crossing(fight, 116, 90): return
		if not _check(fight._cross_steps in range(116,124) and int(fight._view.tick) in range(4),
				"Бой начался до конца перехода или камера пропустила стык"): return
		_tap(KEY_SPACE)
		var frozen: int = fight._cross_steps
		if not _check(is_equal_approx(fight._field._hero._health,
				float(fight._view.hero_hp) / float(fight._view.hero_max)),
				"Здоровье над героем осталось от прежней встречи"): return
		if not await _page("fight", 0): return
		for _frame in 6:
			await physics_frame
		if not _check(frozen==fight._cross_steps and _game.get_node("Ambience")._paused,
				"Пауза не остановила шаги и движение"): return
		await _picture("crossing")
		_tap(KEY_2)
		if not await _crossing(fight, 240, 90): return
		if not _check(fight._cross_steps==240 and not _game.get_node("Ambience")._paused,
				"Проход не завершён на второй скорости"): return
		_tap(KEY_4)
		_tap(KEY_SPACE)
		if not _check(fight._view.targets[0].shield>0,"Не показан щит"): return
		await _picture("guard")
		_tap(KEY_SPACE)
		if not await _page("receipt",16): return
		if not _check(_game.snapshot.gold=="5" and _game.snapshot.wins=="1" and _game.snapshot.metal=="2","Нет награды после подтверждения"): return
		var shape: String = _game.get_node("Receipt")._appearance.shape
		var prize: String = _game.get_node("Receipt")._attempt.find_id
		await _picture("receipt")
		_press(_game.get_node("Receipt").get_node("%Gear"))
		if not await _page("gear"): return
		if not _check(not shape.is_empty() and shape==gear._chosen().shape,
				"Рисунок награды изменился в снаряжении"): return
		if not _check(not prize.is_empty() and gear._selected_id == prize and gear._chosen().stat.contains("8"),
				"Не выбрана полученная вещь"): return
		await _picture("gear")
		if not _check(gear._review.visible and gear._review._right.id == prize,
				"Сравнение открыто для другой находки"): return
		_press(gear._review._full)
		if not await _page("gear"): return
		if not _check(not gear._review.visible and gear._selected_id == prize,
				"Потерян выбор при переходе ко всем вещам"): return
		_press(gear._trial)
		if not await _page("trial"): return
		await _picture("try")
		_tap(KEY_ESCAPE)
		if not await _page("gear"): return
		if not _check(gear._selected_id==prize,"Потерян выбор после тренировки"): return
		_press(gear._pin)
		if not await _page("gear"): return
		if not _check(gear._chosen().pinned,"Вещь не закреплена"): return
		_press(gear._forge)
		if not await _page("forge"): return
		if not _check(not forge._view.salvage.allowed,"Закреплённая вещь доступна для разбора"): return
		await _picture("forge")
		_press(forge._review)
		await process_frame
		await _picture("confirm")
		_press(forge._confirm)
		if not await _page("forge"): return
		if not _check(_game.snapshot.gold=="2" and _game.snapshot.metal=="0","Неверная стоимость заточки"): return
		await _picture("done")
		if not _check(forge._message.text.contains("+1") and forge._offer.heading.ends_with("+2"),
				"Не разделены подтверждённая и следующая ступени"): return
		var applied: Label = forge.get_node("Item").find_child("SharpenResult", true, false)
		var forecast: Label = forge.get_node("Forecast").find_child("ForecastHeading", true, false)
		if not _check(applied != null and applied.is_visible_in_tree()
				and applied.text == "Заточено до +1." and forecast != null
				and forecast.text == "Следующая заточка до +2"
				and forecast.get_line_count() == 1 and applied.get_line_count() == 1
				and forge._item.scroll_vertical == 0,
				"Итог нужно показать у предмета отдельно от следующего предложения"): return
		if not _check(not forge._forecast.get_v_scroll_bar().visible and forge._review.disabled,
				"Нехватка ресурсов должна быть видна без прокрутки"): return
		_tap(KEY_ESCAPE)
		if not await _page("gear"): return
		if not _check(gear._selected_id==prize and gear._chosen().rank=="+1","Нет заточки на выбранной вещи"): return
		_press(gear._equip)
		if not await _page("gear"): return
		if not _check(_game.snapshot.attack=="9" and gear._worn().id==prize,"Заточенная вещь не надета"): return
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		if not _check(shape==gear._worn().shape and shape==_game.snapshot.equipment.shapes.blade
				and hero._blade_trim==hero.BLADE_TRIM[shape],
				"Во дворе не видна новая вещь"): return
		_journal(home)
		if not await _page("journal"): return
		if not _check(journal._rows.size()==2 and journal._entries[0].observations.size()==2
				and journal._entries[1].sources.size()==1 and journal._entries[1].body.is_empty(),
				"Неверное содержание справочника после победы"): return
		if not _check(not journal._reader.get_v_scroll_bar().visible, "Страница не помещается"): return
		await _picture("journal")
		_press(journal._rows[1])
		for _frame in 12:
			await process_frame
		if not _check(journal._current==1 and not journal._reader.get_v_scroll_bar().visible,
				"Не показана вторая страница целиком"): return
		await _picture("second_page")
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		await _picture("back")
		print("GL_STUDIO_PLAY_OK")
	else:
		_check(false,"Неизвестный шаг")
		return
	_game.queue_free()
	await process_frame
	await process_frame
	quit(1 if _failed else 0)
