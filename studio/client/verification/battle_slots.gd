extends SceneTree

# Входные снимки подаются в настоящий экран. Часы боя, адаптер и профиль не нужны.
const Fight := preload("res://r02/fight/fight.gd")
const Screen := preload("res://r02/fight/fight.tscn")
const Strip := preload("res://r02/fight/skill_strip.gd")
const ErrorLog := preload("res://verification/desktop_entry.gd").Errors
const FIRST := [
	"Лечение — 1,1 с", "Пусто", "Сосредоточение — пассивный",
	"Мощный удар — 0,3 с", "Пробой — без ожидания",
]
const SECOND := [
	"Размах — 0,1 с", "Защитный удар — 1,5 с", "Прикрытие — 1,0 с",
	"Напор — пассивный", "Стойкость — пассивный",
]
const THIRD := ["Защита строя — пассивный", "Пусто", "Пусто", "Пусто", "Пусто"]

var _errors := ErrorLog.new()
var _failed := false
var _case := ""
var _stage := Control.new()
var _fight: Fight
var _clicked: Array[int] = []


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(_errors)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error("%s · %s" % [_case, message])


func _run() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	root.add_child(_stage)
	_stage.size = Vector2(1280, 720)
	_fight = Screen.instantiate() as Fight
	_stage.add_child(_fight)
	_fight.live = true
	_fight._speed = 0
	_fight._phase = Fight.Phase.ACTIVE
	_fight._sync_activity()
	_fight._party_hud.inspect_requested.connect(func(actor: int): _clicked.append(actor))
	root.notify_mouse_entered()
	for code in range(1, 11):
		var icon := Strip._icon(code)
		_check(icon != null and icon.get_width() > 0, "У навыка %d должен быть значок" % code)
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
			await _party()
			_countdown()
			_fallback()
			await _single()
	_fight.stop()
	if _failed or _errors.failed:
		quit(1)
		return
	print("GL_BATTLE_SLOTS_OK")
	quit(0)


func _member(i: int, belt: Array, ticks: Array, skill: Variant, passive: String, branch: Variant) -> Dictionary:
	return {
		"hero_id": str(i + 1), "actor_id": [0, 101, 102][i], "slot": [0, 1, 3][i],
		"hp": 70, "max_hp": 100, "selected": 1, "brace_remaining": 0,
		"cooldown_ticks": 18 if i == 0 else 0, "secondary_ticks": ticks[0],
		"build": {"hero_id": str(i + 1), "secondary": skill, "passive": passive,
			"branch": branch, "belt": belt},
		"slot_ticks": ticks,
	}


func _sample() -> Dictionary:
	var members := [
		_member(0, [6, 0, 10, 1, 5], [61, 0, 0, 18, 0], "mend", "focus", "medic"),
		_member(1, [2, 3, 4, 7, 8], [1, 89, 60, 0, 0], "sweep", "momentum", "assault"),
		_member(2, [9, 0, 0, 0, 0], [0, 0, 0, 0, 0], null, "formation_guard", null),
	]
	var view := {
		"tick": 120, "finished": false, "hero_hp": 70, "hero_max": 100, "selected": 1,
		"build": members[0].build, "slot_ticks": members[0].slot_ticks,
		"cooldown_ticks": 18, "cooldown_total": 60, "secondary_ticks": 61, "brace_remaining": 0,
		"targets": [{"id": 1, "hp": 100, "max_hp": 100, "shield": 0, "max_shield": 0}],
		"heroes": members, "events": [], "windups": [],
	}
	# Числа адаптера проходят через JSON, а номера участников остаются строками.
	return JSON.parse_string(JSON.stringify(view))


func _show(view: Dictionary) -> void:
	_check(_fight._valid_view(view, []), "Снимок должен соответствовать входу боя")
	_fight._view = view
	_fight._show_hud()


func _expect(strip: Strip, expected: Array) -> void:
	_check(strip.is_visible_in_tree(), "Ряд мест должен быть видим")
	var lines := strip.accessibility_description.split("\n")
	_check(lines.size() == 5, "Диктор должен получить все пять мест")
	for i in 5:
		var text := "%d. %s" % [i + 1, expected[i]]
		_check(i < lines.size() and lines[i] == text, "Место должно сохранять порядок и состояние · " + text)
		_check(strip.get_tooltip(strip.cell(i).get_center()).contains(text), "Нужно полное название · " + text)


func _bounds(strip: Strip) -> void:
	var local := Rect2(Vector2.ZERO, strip.size)
	var top := Rect2(68, 0, 592, 80)
	var box := strip.get_rect()
	box.position += _fight._party_hud.position
	_check(top.encloses(box), "Ряд должен помещаться до названия зала")
	_check(root.get_visible_rect().encloses(strip.get_global_rect()), "Ряд должен быть целиком на экране")
	for i in 5:
		var cell := strip.cell(i)
		_check(local.grow(0.01).encloses(cell) and cell.size.x >= 43, "Все значки и таймеры должны помещаться в ряд")
		if i > 0:
			_check(not cell.intersects(strip.cell(i - 1)), "Соседние места не должны перекрываться")


func _tap(strip: Strip) -> void:
	var at := strip.get_global_transform_with_canvas() * strip.cell(4).get_center()
	var movement := InputEventMouseMotion.new()
	movement.position = at
	movement.global_position = at
	root.push_input(movement, true)
	for down in [true, false]:
		var button := InputEventMouseButton.new()
		button.position = at
		button.global_position = at
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = down
		root.push_input(button, true)


func _party() -> void:
	var view := _sample()
	_show(view)
	await process_frame
	var strips := _fight._party_hud._strips
	for i in 3:
		_expect(strips[i], [FIRST, SECOND, THIRD][i])
		_bounds(strips[i])
		if i > 0:
			_check(not strips[i].get_rect().intersects(strips[i - 1].get_rect()), "Ряды должны быть раздельными")
	_clicked.clear()
	_tap(strips[1])
	_check(_clicked.size() == 1 and _clicked[0] == 101, "Щелчок по значку должен дойти до строки героя")
	_fight._watch_actor(101)
	var message: Label = _fight.get_node("HUD/Bottom/Message")
	_check(message.accessibility_description == strips[1].accessibility_description,
			"Обзор на паузе должен читать места выбранного героя")
	_fight._watch_actor(-1)
	_check(message.accessibility_description.is_empty(), "Выход из обзора должен убрать личную подсказку")


func _countdown() -> void:
	var view := _sample()
	var hud := _fight._party_hud
	var line := hud._strips[1]
	view.tick += 4
	view.heroes[1].slot_ticks = [0, 85, 56, 0, 0]
	view.heroes[1].secondary_ticks = 0
	hud.present(view, _fight._field._contacts)
	_check(line.describe(0) == "Размах — без ожидания" and line.describe(1) == SECOND[1],
			"После четырёх шагов должен освободиться только первый приём")
	view.heroes[1].slot_ticks = [0, 1, 0, 0, 0]
	hud.present(view, _fight._field._contacts)
	_check(line.describe(1) == "Защитный удар — 0,1 с" and line.describe(2) == "Прикрытие — без ожидания",
			"Таймер каждого места должен следовать последнему снимку")
	view.heroes[1].erase("slot_ticks")
	hud.present(view, _fight._field._contacts)
	_check(line.describe(0).contains("неизвестно"), "Отсутствие таймера не должно означать готовность")
	view.heroes[1].hp = 0
	hud.present(view, _fight._field._contacts)
	_check(line.describe(0) == "Размах — Выбыл", "Выбывший не должен показывать готовность")
	view.finished = true
	hud.present(view, _fight._field._contacts)
	_check(hud._strips[0].describe(4).contains("Зал завершён"), "Итог не должен обещать следующий приём")


func _fallback() -> void:
	var view := _sample()
	var hud := _fight._party_hud
	var hero: Dictionary = view.heroes[1]
	hero.build.erase("belt")
	hero.erase("slot_ticks")
	_show(view)
	_check(not hud._strips[1].visible and hud.skill_text(101).is_empty(),
			"Участник без belt не должен наследовать места соседа или прошлого кадра")
	var text := hud._readiness(hero)
	_check(text.contains("Мощный готов") and text.contains("Размах 0,1 с"),
			"Без belt должны остаться прежние два отсчёта")
	_expect(hud._strips[0], FIRST)
	_expect(hud._strips[2], THIRD)


func _single() -> void:
	var view := _sample()
	var hud := _fight._party_hud
	view.heroes.resize(1)
	_show(view)
	await process_frame
	_expect(hud._strips[0], FIRST)
	_bounds(hud._strips[0])
	_check(not hud._strips[1].visible and not hud._strips[2].visible, "Лишние ряды должны исчезнуть")
	view.erase("heroes")
	view.build.hero_id = 1.0
	view.build.belt = [5, 0, 0, 0, 6]
	view.build.secondary = "sunder"
	view.build.passive = null
	view.build.branch = null
	view.slot_ticks = [73, 0, 0, 0, 29]
	view.secondary_ticks = 73
	view.cooldown_ticks = 0
	_show(view)
	await process_frame
	_expect(hud._strips[0], ["Пробой — 1,3 с", "Пусто", "Пусто", "Пусто", "Лечение — 0,5 с"])
	_check(hud._badges[0].visible and view.build.hero_id is float,
			"Числовой номер должен сохранить роль без изменения снимка")
	_bounds(hud._strips[0])
	var action: Control = _fight.get_node("HUD/Bottom/Action")
	var health: Control = _fight.get_node("HUD/Top/Hero")
	_check(not action.visible and not health.visible, "Общий снимок с belt не должен дублировать одиночный HUD")
	view.build.belt = [0, 0, 0, 0, 0]
	view.build.secondary = null
	view.slot_ticks = [0, 0, 0, 0, 0]
	view.secondary_ticks = 0
	_show(view)
	_expect(hud._strips[0], ["Пусто", "Пусто", "Пусто", "Пусто", "Пусто"])
	_check(not action.visible, "Пять пустых мест не должны возвращать старый приём")
	view.build.erase("belt")
	view.erase("slot_ticks")
	_show(view)
	_check(not hud.visible and action.visible and health.visible, "Без строя и belt должен вернуться старый HUD")
