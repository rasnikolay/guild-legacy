extends "res://verification/battle_slots.gd"

# Те же учебные снимки и настоящий HUD. Между снимками двигаем только
# время подсветки, без адаптера, профиля или зависимости от частоты кадров.
func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.add_child(_stage)
	_stage.size = Vector2(1280, 720)
	_fight = Screen.instantiate() as Fight
	_stage.add_child(_fight)
	_fight.live = true
	_fight._phase = Fight.Phase.ACTIVE
	_fight._speed = 1
	_fight._sync_activity()
	for window in [Vector2i(1710, 1040), Vector2i(1710, 1107)]:
		root.size = window
		root.content_scale_size = Vector2i(roundi(720.0 * window.x / window.y), 720)
		for zoom in [1.0, 1.25]:
			_case = "%d×%d · %d%%" % [window.x, window.y, int(zoom * 100)]
			root.content_scale_factor = zoom
			await process_frame
			var view := root.get_visible_rect().size
			var scale := minf(view.x / _stage.size.x, view.y / _stage.size.y)
			_stage.scale = Vector2.ONE * scale
			_stage.position = (view - _stage.size * scale) * 0.5
			await _once()
			_independent()
			_identity()
			_still()
			_single_belt()
	var last := _sample()
	_show(last)
	_ready_second(last)
	_fight.stop()
	_quiet("Выход должен погасить обод")
	if _failed or _errors.failed:
		quit(1)
		return
	print("GL_BATTLE_READY_OK")
	quit(0)


func _quiet(clue: String) -> void:
	for strip in _fight._party_hud._strips:
		_check(not strip.is_processing() and strip._rim_left.count(0.0) == 5, clue)


func _ready_second(view: Dictionary) -> void:
	# Кадр без событий при ×4. Из трёх отсчётов завершился только первый.
	view.tick += 4
	view.heroes[1].slot_ticks = [0, 85, 56, 0, 0]
	view.heroes[1].secondary_ticks = 0
	_fight._view = view
	_fight._party_hud.present(view, _fight._field._contacts)


func _once() -> void:
	var view := _sample()
	_show(view)
	_quiet("Первый снимок не должен подсвечивать уже готовые навыки")
	var strip := _fight._party_hud._strips[1]
	var bounds := strip.get_rect()
	_ready_second(view)
	_check(strip.is_processing() and strip._rim_left[0] > 0 and strip._rim_left.count(0.0) == 4,
			"Подсветка должна появиться только на завершившемся откате")
	_check(not _fight._party_hud._strips[0].is_processing() and not _fight._party_hud._strips[2].is_processing(),
			"У других участников не должно быть подсветки")
	strip._process(0.02)
	var rising := strip._rim_alpha(0)
	strip._process(0.025)
	var peak := strip._rim_alpha(0)
	_show(view)
	_check(peak > 0.95 and strip._rim_alpha(0) == peak and rising > 0 and rising < peak,
			"Повторный ноль не должен перезапускать плавный отклик")
	_check(strip.get_rect() == bounds and strip.describe(0) == "Размах — без ожидания"
			and strip.describe(1) == SECOND[1], "Подсветка должна сохранить геометрию и соседний отсчёт")
	_bounds(strip)
	strip._process(0.135)
	_check(strip._rim_alpha(0) > 0 and strip._rim_alpha(0) < rising, "К 180 мс обод должен почти погаснуть")
	strip._process(0.05)
	_show(view)
	_quiet("Через 230 мс и при следующем нуле обновления должны прекратиться")
	# Даём Godot нарисовать повторную готовность, когда проверка времени уже закончена.
	_show(_sample())
	_ready_second(view)
	strip._process(0.045)
	await process_frame


func _independent() -> void:
	var view := _sample()
	_show(view)
	var strip := _fight._party_hud._strips[1]
	var row: Dictionary = view.heroes[1]
	row.slot_ticks = [0, 0, 12, 0, 0]
	_show(view)
	strip._process(0.08)
	var remaining := strip._rim_left[1]
	_check(remaining > 0 and remaining == strip._rim_left[0], "Два одновременных отката должны дать два обода")
	row.slot_ticks = [90, 0, 0, 0, 0]
	_show(view)
	_check(strip._rim_left[0] == 0 and strip._rim_left[1] == remaining and strip._rim_left[2] > remaining,
			"Новый отсчёт должен убрать только свой обод, третий навык должен загореться отдельно")
	row.slot_ticks[0] = 0
	view.finished = true
	_show(view)
	_quiet("На последнем шаге зала не должно быть старых или новых ободов")


func _identity() -> void:
	var view := _sample()
	var row: Dictionary = view.heroes[1]
	_show(view)
	row.build.belt[4] = 9
	_ready_second(view)
	_quiet("Замена даже последнего места должна исключить вспышку первого")
	row.hero_id = "12"
	row.build.hero_id = "12"
	row.slot_ticks[1] = 0
	_show(view)
	_quiet("Смена героя не должна сравнивать его время с прежним")
	row.slot_ticks = [0, 0, null, 9, 8]
	view.heroes[2].slot_ticks[1] = 4
	_show(view)
	row.slot_ticks = [0, 0, 0, 0, 0]
	view.heroes[2].slot_ticks[1] = 0
	_show(view)
	_quiet("Пустое место, пассивный навык и неизвестное время не должны вызывать подсветку")
	row.slot_ticks[0] = 1
	_show(view)
	row.hp = 0
	_ready_second(view)
	_quiet("Выбывший герой не должен показывать готовность")


func _still() -> void:
	var view := _sample()
	_show(view)
	_ready_second(view)
	_fight.set_reduced_motion(true)
	_quiet("«Меньше движения» должно сразу убрать текущий эффект")
	_show(_sample())
	_ready_second(view)
	_quiet("При снижении движения новые эффекты запрещены")
	_fight.set_reduced_motion(false)
	_show(view)
	_quiet("Возврат движения не должен повторять завершённый откат")
	_show(_sample())
	_ready_second(view)
	_check(_fight._party_hud._strips[1].is_processing(), "Следующий откат должен снова получить подсветку")
	_fight.hide()
	_quiet("Скрытие экрана должно прекратить обновления")
	_fight.show()
	_show(view)
	_quiet("После возврата не должно быть отложенных вспышек")
	_show(_sample())
	_ready_second(view)
	_fight._set_speed(0)
	_quiet("Пауза должна остановить подсветку")
	_fight._set_speed(1)


func _single_belt() -> void:
	var view := _sample()
	view.erase("heroes")
	view.build.hero_id = 1.0
	_show(view)
	view.slot_ticks[3] = 0
	view.cooldown_ticks = 0
	_show(view)
	var strip := _fight._party_hud._strips[0]
	_check(strip.is_processing() and strip._rim_left[3] > 0, "Одиночный снимок должен учитывать порядок мест")
	_bounds(strip)
	view.build.erase("belt")
	view.erase("slot_ticks")
	_show(view)
	_quiet("Прежний вид без набора не должен оставлять работающий эффект")
