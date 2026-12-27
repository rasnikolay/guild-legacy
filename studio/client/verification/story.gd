extends SceneTree

var _game
var _folder: String
var _shot := false
var _failed := false
var _limit := 0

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
		_press(home._buttons.journal)
		if not await _page("journal"): return
		if not _check(journal._blank.visible and journal._entries.is_empty() and journal._reader==null,
				"В справочнике появилась неподтверждённая запись"): return
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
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
		if fight.auto_strike:
			_press(fight._hud._auto)
		if not _check(not fight.auto_strike, "Не включён ручной режим"): return
		if not _check(hero._blade_trim!=Vector2.ZERO and hero._blade_trim==fight._field._hero._model._blade_trim,
				"В бою показан другой предмет"): return
		await _picture("paused")
		await physics_frame
		if not _check(fight._speed==0 and tick==int(fight._view.tick),"Пауза двигает бой"): return
		_press(fight._hud._action)
		if not _check(not fight._view.can_strike,"Усиленный удар не принят"): return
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
			if _game.page!="fight" or int(_game.snapshot.room)==2:
				break
		if not _check(pause_sent and fight._speed==0 and fight._cross_steps==0,
				"Пауза при записи должна остановить начало перехода"): return
		if not _check(fight._hud._targets[1].is_visible_in_tree() and not fight._hud._action.disabled,
				"Во время прохода пропали цель и приказ"): return
		if not _check(fight._hud._location.text.contains("Переход в зал 2")
				and fight._hud._status.text.contains("ПАУЗА")
				and fight._hud._action.tooltip_text.contains("входе"),
				"На паузе не объяснено, что приказ действует со следующего зала"): return
		_press(fight._hud._targets[1])
		_press(fight._hud._action)
		if not _check(int(fight._view.selected)==2 and fight._queued_target==2
				and fight._hud._action.disabled and not fight._view.can_strike,
				"Не принят приказ на вторую цель во время прохода"): return
		_press(fight._hud._targets[0])
		if not _check(int(fight._view.selected)==1 and fight._queued_target==2
				and int(fight._view.tick)==0 and fight._cross_steps==0,
				"Смена цели перенесла приказ или ускорила бой"): return
		if not _check(fight._hud._message.text.begins_with("При входе — удар по цели 2"),
				"При смене цели потерян получатель отложенного приказа"): return
		_press(fight._hud._tempo._pause)
		if not _check(_game.page=="fight" and int(_game.snapshot.room)==2 and fight._speed==4,"Не получен второй зал. Экран %s, зал %d, скорость %d, шаг %s, команда %s, фаза %d, причина %s" % [_game.page,_game.snapshot.room,fight._speed,fight._view.get("tick",-1),_game.pending,fight._phase,_game.last_error]): return
		for _frame in 60:
			if fight._cross_steps >= 200: break
			await process_frame
		_tap(KEY_SPACE)
		var foe = fight._field._targets[2]
		var point: Vector2 = foe.global_position + Vector2(0, -25)
		if not _check(fight._field.target_at(point)==2,"Поле не учитывает движение камеры"): return
		_click(point)
		if not _check(int(fight._view.selected)==2 and foe._selected and int(fight._view.tick)==0,
				"Выбор мышью потерян на подходе к залу"): return
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		var revision: String=_game.snapshot.revision
		if not _check(int(_game.snapshot.room)==2 and _game.snapshot.gold=="0","Неверная точка после выхода"): return
		_press(home._buttons.journal)
		if not await _page("journal"): return
		if not _check(journal._entries.size()==1 and journal._entries[0].observations.size()==1
				and not journal._entries[0].body.is_empty() and journal._entries[0].sources.is_empty(),
				"Справочник показал чужой этап"): return
		_tap(KEY_ESCAPE)
		if not await _page("home"): return
		if not _check(journal._rows.is_empty() and journal._reader==null and _game.snapshot.revision==revision,
				"После закрытия сохранены старые строки или изменилась запись"): return
		_press(home._buttons.begin)
		if not await _page("fight"): return
		if not _check(_game.snapshot.revision==revision and int(_game.snapshot.room)==2,"Продолжение изменило запись"): return
		if not _check(fight._view.can_strike and fight._queued_target==0 and int(fight._view.selected)==1,
				"За покинутой встречей сохранился приказ"): return
		_tap(KEY_4)
		for frame in 1100:
			if not _game.pending.is_empty():
				OS.delay_msec(2)
			await process_frame
			if _game.page!="fight" or int(_game.snapshot.room)==3:
				break
		if not _check(int(_game.snapshot.room)==3,"Не получен третий зал"): return
		for _frame in 90:
			if fight._cross_steps >= 116: break
			await process_frame
		if not _check(fight._cross_steps in range(116,124) and int(fight._view.tick)==0,
				"Бой начался до конца перехода или камера пропустила стык"): return
		_tap(KEY_SPACE)
		var frozen: int = fight._cross_steps
		if not _check(is_equal_approx(fight._field._hero._health,
				float(fight._view.hero_hp) / float(fight._view.hero_max)),
				"Здоровье над героем осталось от прежней встречи"): return
		for _frame in 6:
			await process_frame
		if not _check(frozen==fight._cross_steps and _game.get_node("Ambience")._paused,
				"Пауза не остановила шаги и движение"): return
		_press(fight._hud._action)
		if not _check(fight._queued_target==1 and not fight._view.can_strike
				and int(fight._view.tick)==0 and fight._cross_steps==frozen,
				"Приказ на паузе не сохранился до входа"): return
		if not _check(fight._hud._location.text.contains("Переход в зал 3")
				and fight._hud._message.text.begins_with("При входе — удар по цели 1")
				and fight._hud._message.get_line_count() == 2,
				"В проходе потеряна подсказка о следующем зале или переносится текст"): return
		await _picture("crossing")
		_tap(KEY_2)
		for _frame in 90:
			if fight._cross_steps==240: break
			await process_frame
		if not _check(fight._cross_steps==240 and not _game.get_node("Ambience")._paused,
				"Проход не завершён на второй скорости"): return
		_tap(KEY_4)
		_tap(KEY_SPACE)
		if not _check(fight._view.targets[0].shield>0,"Не показан щит"): return
		if not _check(fight._queued_target==1 and not fight._view.can_strike,
				"Приказ пропал при входе в зал"): return
		if not _check(not fight._hud._location.text.contains("Переход")
				and fight._hud._message.text.begins_with("Удар по цели 1 в очереди"),
				"После входа осталась подсказка из прохода"): return
		await _picture("guard")
		_tap(KEY_SPACE)
		for _frame in 32:
			if fight._queued_target==0: break
			await process_frame
		if not _check(fight._queued_target==0 and not fight._view.can_strike
				and fight._message.begins_with("Усиленный удар"),
				"Приказ из прохода не начал атаку после входа"): return
		if not await _page("receipt",16): return
		if not _check(_game.snapshot.gold=="5" and _game.snapshot.wins=="1" and _game.snapshot.metal=="2","Нет награды после подтверждения"): return
		var shape: String = _game.get_node("Receipt")._appearance.shape
		await _picture("receipt")
		_press(_game.get_node("Receipt").get_node("%Gear"))
		if not await _page("gear"): return
		var prize: String=gear._selected_id
		if not _check(not shape.is_empty() and shape==gear._chosen().shape,
				"Рисунок награды изменился в снаряжении"): return
		if not _check(gear._chosen().stat.contains("8"),"Не выбрана полученная вещь"): return
		await _picture("gear")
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
		_press(home._buttons.journal)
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
