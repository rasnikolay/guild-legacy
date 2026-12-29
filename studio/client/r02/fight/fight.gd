extends Control

signal close_requested()
signal finish_requested()
signal mute_changed(muted: bool)
signal paused_changed(paused: bool)
signal tempo_requested(run: Dictionary)
signal step()
signal failed(message: String)

enum Phase { OFF, ACTIVE, SETTLING, WAITING, CROSSING }

const Navigator := preload("res://r02/map/navigator.gd")
const Runs := preload("res://studio/runs.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var runs := Runs.new()
const PartyHUD := preload("res://r02/fight/party_hud.gd")
const FALL_TICKS := 24
const STEP_TICKS := 20
const CROSS_TICKS := 12 * STEP_TICKS
const STEP_GAP_MS := 250
const INVALID_VIEW := "Не удалось получить состояние боя."

@onready var _field = $Field
@onready var _hud = $HUD
@onready var _guard = $Guard
@onready var _back: Button = $Back
@onready var _mute: Button = $Mute
@onready var _sound = $Sound
@onready var _tempo: HBoxContainer = $HUD/Top/Tempo
@onready var _pause: Button = $HUD/Top/Tempo/Pause
@onready var _rates: Array[Button] = [$HUD/Top/Tempo/Normal, $HUD/Top/Tempo/Double, $HUD/Top/Tempo/Fast]

var _party_hud := PartyHUD.new()
var _bridge: Object
var _phase := Phase.OFF
var _room := 0
var _cross_steps := 0
var _last_step_ms := -STEP_GAP_MS
var _view: Dictionary
var _location: String
var _loot_goal := ""
var _message: String
var _speed := 1
var _resume := 1
var _run_id := ""
var _cycle := 0
var live := false
var _saving := false
var _entry_rate := -1
var _entry_paused := false
var _remaining := 0
var balance: Dictionary = {}
var _shown_rate := -1
var _shown_resume := -1
var _observed_actor := -1
var _names := {}
var _reduced_motion := false


func _ready() -> void:
	runs.mount(self, true)
	_hud.add_child(_party_hud)
	_layout_watch()
	_field._focus.observed_actor_changed.connect(_watch_actor)
	_party_hud.draw.connect(_mark_member)
	_party_hud.inspect_requested.connect(_inspect)
	_hud.speed_requested.connect(_set_speed)
	_back.pressed.connect(_leave)
	_mute.toggled.connect(_set_muted)
	visibility_changed.connect(_sync_activity)
	stop()


func set_reduced_motion(value: bool) -> void:
	_reduced_motion = value
	_sync_ready_effect()


func _sync_ready_effect() -> void:
	_party_hud.set_ready_effect(not _reduced_motion and _phase == Phase.ACTIVE
			and _speed > 0 and is_visible_in_tree())


func _inspect(actor: int) -> void:
	if _phase != Phase.ACTIVE or not _field._focus.is_visible_in_tree():
		return
	if actor == _observed_actor and _speed == 0:
		_field._focus.release_focus()
		return
	_field._focus.grab_focus()
	if _field._focus.has_focus():
		_field._focus._select(actor)
		_set_speed(0)


func _watch_actor(id: int) -> void:
	_observed_actor = id
	_party_hud.queue_redraw()
	if _phase == Phase.ACTIVE and not _view.is_empty() and _speed == 0:
		_show_hud()


func _mark_member() -> void:
	if _observed_actor < 0:
		return
	var heroes: Array = _view.get("heroes", [])
	for i in heroes.size():
		if int(heroes[i].actor_id) != _observed_actor:
			continue
		var tip := Vector2(586, _party_hud.row_center(i))
		if heroes.size() > 1:
			_party_hud.draw_rect(Rect2(1, tip.y - 12, 580, 24), Color("#92ffff22"))
		_party_hud.draw_polyline(PackedVector2Array([
			tip + Vector2(6, -6), tip, tip + Vector2(6, 6),
		]), Color("#92ffff"), 3, true)
		return


func _layout_watch() -> void:
	Interface.apply(self)
	Interface.apply(_hud)
	Interface.button(_back, "back")
	_back.position = Vector2(12, 18)
	_back.size = Vector2(48, 44)
	Interface.button(_mute, "secondary")
	_party_hud.offset_left = 68
	$HUD/Top/Hero.position.x = 72
	for row: Control in [$HUD/Top/Location, $HUD/Top/Resources]:
		row.offset_left = 666
		row.offset_right = -322
	Interface.label($HUD/Top/Location, "title")
	$HUD/Top/Location.add_theme_font_size_override("font_size", 19)
	$HUD/Top/Location.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for label: Label in [$HUD/Top/Resources/Gold, $HUD/Top/Resources/Metal,
			$HUD/Bottom/Status, $HUD/Bottom/Message, $HUD/Bottom/Action/Skill, $HUD/Bottom/Action/Time]:
		Interface.label(label, "body")
	$HUD/Top/Resources/Gap.hide()
	$HUD/Top/Resources.add_theme_constant_override("separation", 4)
	$HUD/Top/Resources/Gold.add_theme_color_override("font_color", Color("#ffda95"))
	$HUD/Top/Resources/Metal.add_theme_color_override("font_color", Color("#c6dced"))
	$HUD/Bottom/Status.add_theme_color_override("font_color", Color("#ffda95"))
	_tempo.offset_left = -308
	_tempo.offset_right = -14
	_tempo.offset_top = 14
	_tempo.offset_bottom = 66
	_tempo.add_theme_constant_override("separation", 6)
	_pause.custom_minimum_size = Vector2(96, 52)
	for rate: Button in _rates:
		rate.custom_minimum_size = Vector2(60, 52)
	for node: Button in [_pause, _rates[0], _rates[1], _rates[2]]:
		node.add_theme_font_size_override("font_size", 19)
		Interface.button(node, "secondary")
	_pause.text = "Пауза"
	$HUD/Bottom/Status.clip_text = true
	$HUD/Bottom/Status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _mark_tempo(speed: int, resume: int) -> void:
	# Tempo управляет вводом и доступностью. Обновляем оформление только
	# при смене состояния, включая выбор во время перехода между залами.
	var shown := -1 if _pause.disabled else speed
	if shown == _shown_rate and resume == _shown_resume:
		return
	_shown_rate = shown
	_shown_resume = resume
	_pause.text = "▶ ×%d" % resume if shown == 0 else "Пауза"
	Interface.button(_pause, "primary" if shown == 0 else "secondary")
	for i in _rates.size():
		Interface.button(_rates[i], "primary" if shown == [1, 2, 4][i] else "secondary")


static func valid_stage(room: int, view: Dictionary) -> bool:
	if room != 4:
		return room in [1, 2, 3] and not view.get("bonus", false)
	var run: Dictionary = view.get("run", {})
	return view.get("order") == "blueprint" and view.get("bonus") == true \
		and int(view.get("room", -1)) == 4 and int(view.get("route_id", -1)) == 4 \
		and int(run.get("route_id", -1)) == 4 and int(run.get("difficulty", -1)) == 0


func start(bridge: Object, room: int, view: Dictionary, equipment: Dictionary, muted: bool) -> void:
	if not is_instance_valid(bridge) or not bridge.has_method(&"pulse"):
		_fail("Бой недоступен.")
		return
	if not valid_stage(room, view) or not equipment.has_all(["wide", "chest", "gloves", "boots"]):
		_fail("Не удалось начать бой.")
		return
	if not _valid_view(view, []):
		_fail(str(view.get("error", INVALID_VIEW)))
		return
	# При повторном входе те же герой и набор могут быть уже в другом зале.
	_party_hud.set_ready_effect(false)
	# При подключении к начатой встрече Field.start восстановит замахи из windups.
	var run: Dictionary = view.get("run", {})
	var same_run := _run_id == str(run.get("id", ""))
	var same := same_run and _cycle == int(run.get("cycle", 0))
	var crossing := same and _phase == Phase.WAITING and room == _room + 1 and int(view.tick) in range(4)
	if not same and _phase != Phase.OFF:
		if not same_run or _phase != Phase.WAITING:
			clear_entry_speed()
		if _field.has_method(&"stop"):
			_field.stop()
	_names.clear()
	_cycle = int(run.get("cycle", 0))
	_bridge = bridge
	_phase = Phase.CROSSING if crossing else Phase.ACTIVE
	_room = room
	_cross_steps = 0
	_remaining = 0
	_view = view
	_location = "Зал %d из 3" % room
	if view.get("condition") is String:
		var condition := Navigator.condition(view)
		if condition != view.condition and not condition.is_empty():
			_location += " · " + condition
	_location += " · " + str(view.get("location", "Каменные своды"))
	if room == 4:
		_location = "За чертежом · награда сохранена"
	elif view.get("order") == "blueprint":
		_location += " · За чертежом"
	elif view.get("order") == "mining":
		_location += " · Добыча"
	elif view.get("order") == "escort":
		_location += " · Охрана"
	_message = ""
	_run_id = run.get("id", "")
	if run.get("repeat", false):
		_location += " · Повтор %d" % _cycle
	_loot_goal = ""
	if run.get("goal_selected") == true:
		if run.get("goal_name") is String and not run.goal_name.strip_edges().is_empty():
			_loot_goal = "Ищем · " + run.goal_name
		_location += " · " + (_loot_goal if not _loot_goal.is_empty() else "Цель")
	_pause.accessibility_description = _loot_goal
	var rate := int(run.get("speed", _resume))
	var paused: bool = run.get("paused", false)
	if rate not in [1, 2, 4]:
		_fail(INVALID_VIEW)
		return
	# Цифра снимает паузу, пробел без цифры переключает сохранённое состояние.
	_resume = _entry_rate if _entry_rate > 0 else rate
	var stop_here := _entry_paused if _entry_rate > 0 else paused != _entry_paused
	_speed = 0 if stop_here else _resume
	clear_entry_speed()
	_mute.set_pressed_no_signal(muted)
	_sound.reset()
	_sound.set_speed(_speed)
	_sync_activity()
	if crossing:
		_field.cross_to(room, view, equipment)
		_field.cross_at(0)
		_show_hud()
	else:
		_field.start(room, view, equipment)
		_present(view)
	paused_changed.emit(stop_here)
	if _resume != rate or paused != stop_here:
		_save_tempo()


func stop() -> void:
	if _field.has_method(&"stop"):
		_field.stop()
	_cycle = 0
	_phase = Phase.OFF
	_bridge = null
	_room = 0
	_cross_steps = 0
	_remaining = 0
	_last_step_ms = -STEP_GAP_MS
	_view = {}
	_resume = 1
	_run_id = ""
	_saving = false
	clear_entry_speed()
	_sound.reset()
	_sync_activity()


func _sync_activity() -> void:
	_sync_ready_effect()
	var visible_fight := _phase != Phase.OFF and is_visible_in_tree()
	var active := _controls_enabled()
	process_mode = PROCESS_MODE_INHERIT if visible_fight else PROCESS_MODE_DISABLED
	mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED if active or between_rooms() else MOUSE_BEHAVIOR_DISABLED
	focus_behavior_recursive = FOCUS_BEHAVIOR_INHERITED if active else FOCUS_BEHAVIOR_DISABLED
	set_process_input(active)
	set_physics_process(visible_fight and not _saving and (_phase == Phase.SETTLING or (active and _speed != 0 and (not live or _phase == Phase.CROSSING))))
	runs.set_busy(not active or _saving)
	_back.disabled = not active
	_mute.disabled = not active
	_sound.set_muted(not visible_fight or _mute.button_pressed)


func _physics_process(_delta: float) -> void:
	if _saving or not is_visible_in_tree():
		return
	if _phase == Phase.CROSSING:
		_advance_crossing()
	elif not live and _phase == Phase.ACTIVE and _speed != 0:
		_pulse(_speed)
	elif _phase == Phase.SETTLING:
		# Доигрываем только анимацию. Последний снимок Rust остаётся неизменным.
		var frame := _view.duplicate()
		_remaining = maxi(0, _remaining - _resume)
		frame.tick = int(_view.tick) + FALL_TICKS - _remaining
		frame.events = []
		_field.present(frame)
		if _remaining == 0:
			finish_if_settling()


func finish_if_settling() -> void:
	# При закрытии окна можно пропустить остаток анимации, но не запись зала.
	if _phase != Phase.SETTLING:
		return
	_phase = Phase.WAITING
	_sync_activity()
	finish_requested.emit()


func _advance_crossing() -> void:
	# Только поле движется. Время следующей встречи принадлежит мосту.
	var end := mini(_cross_steps + _speed, CROSS_TICKS)
	while _cross_steps < end:
		if _cross_steps % STEP_TICKS == 0:
			var now := Time.get_ticks_msec()
			if now - _last_step_ms >= STEP_GAP_MS:
				_last_step_ms = now
				step.emit()
				if _phase != Phase.CROSSING or _speed == 0 or not is_visible_in_tree():
					return
		_cross_steps += 1
		_field.cross_at(_cross_steps)
	if _cross_steps == CROSS_TICKS:
		_phase = Phase.ACTIVE
		_sync_ready_effect()
		_present(_view)


func _pulse(rate: int) -> void:
	if not _connected():
		return
	var json := JSON.new()
	var raw: String = _bridge.call(&"pulse", rate)
	if json.parse(raw) != OK or not json.data is Dictionary:
		_fail(INVALID_VIEW)
		return
	_apply_frame(json.data, rate)


func refresh_live(home: Dictionary) -> void:
	_names.clear()
	for person: Dictionary in home.get("heroes", []):
		if person.get("id") is String and person.get("name") is String:
			_names[person.id] = person.name
	balance = {"gold":home.gold, "metal":home.metal}
	runs.present(home, _run_id)
	runs.set_busy(not _controls_enabled() or _saving)
	if not _view.is_empty():
		_show_hud()


func observing() -> bool:
	return _phase != Phase.OFF and is_visible_in_tree()


func defer_tempo(desired: Dictionary) -> void:
	# Пока другой отряд сохранялся, последняя часть такта завершила наш зал.
	if desired.id == _run_id and between_rooms():
		_entry_rate = int(desired.speed)
		_entry_paused = desired.paused
	tempo_saved()


func background_only() -> bool:
	# Фаза камеры и личная пауза не меняют темп остальных назначений.
	return _phase in [Phase.CROSSING, Phase.SETTLING] and is_visible_in_tree()


func accepts_pulse() -> bool:
	return _phase == Phase.ACTIVE and not _saving and is_visible_in_tree()


func apply_live(view: Dictionary) -> void:
	var run: Dictionary = view.get("run", {})
	if (run.get("id") != _run_id or int(run.get("cycle", -1)) != _cycle
			or int(run.get("room", -1)) != _room
			or run.get("attempt_id") != _view.get("run", {}).get("attempt_id")):
		_fail(INVALID_VIEW)
		return
	if _speed != 0 or view.get("finished", false) or int(view.get("tick", -1)) != int(_view.tick):
		_apply_frame(view, _speed)


func _apply_frame(view: Dictionary, rate: int) -> void:
	if not valid_stage(_room, view) or not _valid_view(view, _view.targets):
		_fail(str(view.get("error", INVALID_VIEW)))
		return
	_field.present(view)
	# Восстановление и переход показывают снимок через _present без звука.
	# У ускоренного кадра несколько новых шагов, у повторного — ни одного.
	if rate > 0 and _phase == Phase.ACTIVE and view.tick > _view.tick:
		for event: Dictionary in view.get("events", []):
			if event.kind == "finished" or (event.has("tick") and _view.tick <= event.tick and event.tick < view.tick):
				_sound.play_event(event)
	# Обратный отсчёт следует за боевыми шагами, включая ускорение.
	if rate != 0 and not view.finished and view.get("events", []).is_empty():
		_view = view
		if PartyHUD.uses_rows(view) != _party_hud.visible:
			_show_hud()
		elif _party_hud.visible:
			_party_hud.present(view, _field._contacts)
		else:
			_hud.cooldown(int(view.get("cooldown_ticks", 0)), int(view.get("cooldown_total", 0)))
		return
	_present(view)


func _valid_view(view: Dictionary, previous: Array) -> bool:
	if not _numbers(view, ["tick", "hero_hp", "hero_max", "selected"]):
		return false
	if not view.get("finished") is bool:
		return false
	if not view.get("targets") is Array or view.targets.is_empty() or view.targets.size() > 5:
		return false
	if not previous.is_empty() and previous.size() != view.targets.size():
		return false
	var ids: Array[int] = []
	for i in view.targets.size():
		var target: Variant = view.targets[i]
		if not target is Dictionary:
			return false
		if not _numbers(target, ["id", "hp", "max_hp", "shield", "max_shield"]):
			return false
		var id := int(target.id)
		if id <= 0 or id in ids or (not previous.is_empty() and id != int(previous[i].id)):
			return false
		ids.append(id)
	if not previous.is_empty() and _view.has("heroes") != view.has("heroes"):
		return false
	if view.has("heroes") and not _valid_party(view.heroes, ids, not previous.is_empty()):
		return false
	if previous.is_empty():
		if not view.get("windups", []) is Array:
			return false
		for motion in view.get("windups", []):
			if not motion is Dictionary or motion.get("kind") != "started":
				return false
			if not _numbers(motion, ["tick", "contact_tick", "target_id", "actor_id", "action_id"]):
				return false
			if not _valid_recipient(motion, ids, view.get("heroes", [])) or int(motion.tick) > int(view.tick):
				return false
	if not view.get("events", []) is Array:
		return false
	for event in view.get("events", []):
		if not event is Dictionary or not event.has("kind"):
			return false
		if event.kind == "shield_raised":
			if not _numbers(event, ["tick", "actor_id", "target_id", "shield"]):
				return false
			if event.actor_id != event.target_id or int(event.target_id) not in ids or event.shield <= 0:
				return false
		elif event.kind in ["started", "contact", "interrupted", "heal"]:
			if not _numbers(event, ["target_id", "tick"]) or not _valid_recipient(event, ids, view.get("heroes", [])):
				return false
			if not event.get("attack") is String:
				return false
	return int(view.selected) in ids


func _valid_recipient(event: Dictionary, targets: Array[int], heroes: Array) -> bool:
	if event.get("attack") != "mend":
		return event.kind != "heal" and int(event.target_id) in targets
	if not _numbers(event, ["actor_id", "action_id", "victim_id"]):
		return false
	var actors := []
	for member in heroes:
		actors.append(int(member.actor_id))
	var patient := int(event.victim_id)
	if int(event.actor_id) not in actors or patient not in actors or patient != int(event.target_id):
		return false
	if event.kind == "heal":
		return _numbers(event, ["restored", "hp"]) and event.restored >= 0 and event.hp >= 0
	return event.kind in ["started", "interrupted"] and event.get("victim_ids") is Array and event.victim_ids.size() == 1 and event.victim_ids[0] == event.victim_id


func _valid_party(heroes: Variant, targets: Array[int], follow: bool) -> bool:
	if not heroes is Array or heroes.size() < 1 or heroes.size() > 3:
		return false
	var prior: Array = _view.get("heroes", []) if follow else []
	if follow and prior.size() != heroes.size():
		return false
	var seen := []
	var last_slot := -1
	for i in heroes.size():
		var row: Variant = heroes[i]
		if not row is Dictionary or not row.get("hero_id") is String or not row.get("build") is Dictionary:
			return false
		if not _numbers(row, ["slot","actor_id","hp","max_hp","selected","cooldown_ticks","secondary_ticks","brace_remaining"]):
			return false
		if int(row.slot) <= last_slot or int(row.slot) >= 5 or int(row.actor_id) != [0,101,102][i]:
			return false
		if row.hero_id.is_empty() or row.hero_id in seen or int(row.selected) not in targets:
			return false
		if follow and (prior[i].hero_id != row.hero_id or prior[i].slot != row.slot):
			return false
		seen.append(row.hero_id)
		last_slot = int(row.slot)
	return true


func _numbers(data: Dictionary, keys: Array) -> bool:
	for key in keys:
		if typeof(data.get(key)) not in [TYPE_INT, TYPE_FLOAT]:
			return false
	return true


# Номер цели в подписи относится к сорванному замаху. Текущая цель
# героя могла смениться за оставшиеся шаги ускоренного кадра.
func _interrupt_caption(view: Dictionary, event: Dictionary) -> String:
	if event.get("attack") != "counter" or event.get("actor_id") != event.target_id:
		return ""
	if not _numbers(event, ["by_actor_id", "by_action_id", "victim_id"]):
		return ""
	var source := ""
	var recipient := false
	for hero in view.get("heroes", []):
		if hero.actor_id == event.by_actor_id:
			source = hero.hero_id
		if hero.actor_id == event.victim_id:
			recipient = true
	if source.is_empty() or not recipient:
		return ""
	for hit in view.events:
		if (hit.kind == "contact" and hit.attack != "counter" and hit.tick == event.tick
				and hit.get("actor_id") == event.by_actor_id and hit.get("action_id") == event.by_action_id
				and hit.get("victim_id") == event.actor_id and hit.target_id == event.actor_id):
			var line := "№%s сорвал замах цели %d" % [source, int(event.actor_id)]
			if int(event.get("pair_ticks", 0)) > 0:
				line += " · откат −%d" % int(event.pair_ticks)
			return line
	return ""


func _present(view: Dictionary) -> void:
	_view = view
	var outcome := ""
	for event: Dictionary in view.get("events", []):
		if event.kind == "shield_raised":
			outcome = "Цель №%d подняла щит · %d" % [int(event.target_id), int(event.shield)]
		elif event.kind == "started" and event.get("slot") == "reserve":
			outcome = "Резерв · Размах" if event.attack == "sweep" else "Резерв · Защитный удар"
		elif event.kind == "started" and event.get("reaction") == "assault" and event.get("victim_ids", []).size() == 2:
			outcome = "Натиск · вторая цель №%d" % int(event.victim_ids[1])
		elif event.kind == "contact" and event.get("reaction") == "defense" and int(event.get("brace_blocked", 0)) > 0:
			for guardian in view.get("heroes", []):
				if guardian.actor_id == event.get("brace_actor_id"):
					outcome = "Герой №%s прикрыл союзника · %d" % [guardian.hero_id, event.brace_blocked]
					break
		elif event.kind == "interrupted" and event.get("reason") == "stagger" and event.has("by_actor_id"):
			var interruption := _interrupt_caption(view, event)
			if not interruption.is_empty():
				outcome = interruption
		elif event.kind == "contact" and int(event.get("pair_blocked", 0)) > 0:
			outcome = "Связка поглотила %d урона" % int(event.pair_blocked)
		if event.kind == "started" and event.attack == "mend":
			_message = "Подготовка лечения"
		elif event.kind == "heal":
			_message = "Восстановлено здоровья · +%d" % int(event.restored) if event.restored > 0 else ""
		elif event.kind == "interrupted" and event.attack == "mend":
			_message = "Лечение прервано"
		elif event.kind == "started" and event.attack == "power_strike":
			_message = "Мощный удар по группе" if event.get("victim_ids", []).size() > 1 else "Мощный удар"
		elif event.kind == "started" and event.attack == "sweep":
			_message = "Размах по двум целям"
		elif event.kind == "started" and event.attack == "brace_hit":
			_message = "Защитный удар"
		elif event.kind == "interrupted":
			_message = "Цель недоступна" if event.get("reason") == "target_unavailable" else "Атака прервана"
		elif event.kind == "started" and event.attack == "basic":
			_message = ""
	if not outcome.is_empty():
		_message = outcome
	if view.finished:
		_phase = Phase.SETTLING
		_remaining = FALL_TICKS
		_message = "Сохраняем результат…"
		_sync_activity()
	_show_hud()


func _show_hud() -> void:
	_party_hud.present(_view, _field._contacts)
	var crossing := _phase == Phase.CROSSING
	var targets: Array[Dictionary] = []
	var selected: Dictionary = {}
	for target: Dictionary in _view.targets:
		var id := int(target.id)
		if id == int(_view.selected):
			selected = target
		var next_target: bool = id == int(_view.selected) and int(target.hp) > 0 and _party_hud.changed_target(id)
		targets.append({
			"id": id, "name": ("Далее №%d" if next_target else "Цель %d") % id,
			"hp": int(target.hp), "max_hp": int(target.max_hp),
		})
	_guard.present(selected, targets.size() == 1)
	var caption := _message
	if caption.is_empty() and _view.get("rear_window") is Dictionary:
		var source: Dictionary = _view.get("run", {}).duplicate()
		source.rear_window = _view.rear_window
		source.tick = _view.tick
		var window := preload("res://r02/receipt/episodes.gd").rear(source)
		if not window.is_empty():
			var outcome := "обход отменён" if window.reply.hp == 0 else "потеря %d" % window.reply.rear_loss
			caption = "В фоне · зал %d · тыл №%s · %s" % [window.room, window.hero_id, outcome]
	if caption.is_empty() and _phase == Phase.ACTIVE and _speed > 0:
		caption = _loot_goal
	if crossing and caption.is_empty():
		caption = "Цели следующего зала"
	elif not _view.has("heroes") and not crossing and not _view.finished and int(_view.get("brace_remaining", 0)) > 0:
		caption = "Прикрытие · осталось ударов %d" % int(_view.brace_remaining)
	if _view.get("escort_failed", false) and not _view.finished:
		caption = "Охрана не удалась · обычная награда за победу"
	var transition := "За чертежом · награда сохранена" if _room == 4 else "Переход в зал %d из 3" % _room
	var panel := {
		"location": transition if crossing else _location,
		"speed": _speed, "resume": _resume, "between_rooms": between_rooms(), "approaching": crossing,
		"message": caption,
		"hp": int(_view.hero_hp), "max_hp": int(_view.hero_max),
		"targets": targets, "selected": int(_view.selected),
		"finished": _view.finished,
		"cooldown_ticks": int(_view.get("cooldown_ticks", 0)),
		"cooldown_total": int(_view.get("cooldown_total", 0)),
	}
	if balance.has_all(["gold", "metal"]):
		panel.gold = str(balance.gold)
		panel.metal = str(balance.metal)
	_hud.present(panel)
	if _view.has("heroes") and caption.is_empty() and not _view.finished:
		# Оставляем штатную подсказку управления без общей фразы о выборе цели.
		var message: Label = $HUD/Bottom/Message
		message.text = message.text.get_slice("\n", 1)
	# У общего HUD широкая строка сумм. Здесь часть её занимает отряд.
	# Полные значения остаются в подсказках общего HUD.
	for amount: Label in [$HUD/Top/Resources/Gold, $HUD/Top/Resources/Metal]:
		if amount.custom_minimum_size.x > 112:
			amount.custom_minimum_size.x = 112
			amount.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mark_tempo(_speed, _resume)
	$HUD/Top/Hero.visible = not _party_hud.visible
	$HUD/Bottom/Action.visible = not _party_hud.visible
	# В старых одиночных снимках справа остаётся прежняя шкала.
	var grouped := _party_hud.visible
	_mute.anchor_top = 1.0 if grouped else 0.0
	_mute.anchor_bottom = _mute.anchor_top
	_mute.offset_top = -72 if grouped else 96
	_mute.offset_bottom = -28 if grouped else 140
	for label: Label in [$HUD/Bottom/Message, $HUD/Bottom/Status]:
		label.offset_right = -226 if grouped else -312
	_watch_caption()


func _watch_caption() -> void:
	var status: Label = $HUD/Bottom/Status
	var info: Label = $HUD/Bottom/Message
	status.tooltip_text = ""
	info.accessibility_description = ""
	info.tooltip_text = info.text
	if _phase != Phase.ACTIVE or _view.get("heroes", []).size() < 2:
		return
	if _speed != 0:
		if not info.text.contains("\n"):
			info.text = "Строка героя — пауза отряда\n" + info.text
			info.tooltip_text = info.text
		return
	status.text = "ПАУЗА ОТРЯДА"
	info.text = "Выберите героя на поле или стрелками\nПробел — продолжить ×%d" % _resume
	for hero: Dictionary in _view.heroes:
		if hero.actor_id != _observed_actor or hero.hp <= 0:
			continue
		status.text = "ПАУЗА ОТРЯДА · №%s %s" % [hero.hero_id, _names.get(hero.hero_id, "")]
		status.tooltip_text = status.text
		var line := _party_hud.paused_line(hero, _field._contacts, _view.get("windups", []))
		info.text = line + "\n← → герой   ·   Esc обзор   ·   Пробел ×%d" % _resume
		info.accessibility_description = _party_hud.skill_text(_observed_actor)
		break
	info.tooltip_text = info.text
	if not info.accessibility_description.is_empty():
		info.tooltip_text += "\n" + info.accessibility_description


func _controls_enabled() -> bool:
	return _phase in [Phase.ACTIVE, Phase.CROSSING] and is_visible_in_tree()


func _connected() -> bool:
	if is_instance_valid(_bridge):
		return true
	_fail(INVALID_VIEW)
	return false


func _set_speed(value: int) -> void:
	if between_rooms():
		_queue_entry(value)
		return
	if not _controls_enabled() or value == _speed or value not in [0, 1, 2, 4]:
		return
	var was_paused := _speed == 0
	_speed = value
	if value != 0:
		_resume = value
	_sound.set_speed(value)
	_sync_activity()
	_show_hud()
	if was_paused != (_speed == 0):
		paused_changed.emit(_speed == 0)
	_save_tempo()


func _save_tempo() -> void:
	if _run_id.is_empty():
		return
	_saving = true
	_sync_activity()
	tempo_requested.emit({"id":_run_id, "speed":_resume, "paused":_speed == 0})


func tempo_saved() -> void:
	_saving = false
	_sync_activity()


func _set_muted(muted: bool) -> void:
	if _controls_enabled():
		_sound.set_muted(muted)
		mute_changed.emit(muted)


func between_rooms() -> bool:
	var continues: bool = _room < 3 or (_room == 3 and _view.get("order") == "blueprint") or bool(_view.get("run", {}).get("repeat", false))
	return continues and _phase in [Phase.SETTLING, Phase.WAITING] and is_visible_in_tree()


func clear_entry_speed() -> void:
	_entry_rate = -1
	_entry_paused = false


func _tempo_key(event: InputEvent) -> int:
	if not event is InputEventKey or not event.pressed or event.echo:
		return -1
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return -1
	match event.keycode:
		KEY_SPACE: return 0
		KEY_1, KEY_KP_1: return 1
		KEY_2, KEY_KP_2: return 2
		KEY_4, KEY_KP_4: return 4
	return -1


func request_entry_speed(event: InputEvent) -> bool:
	var rate := _tempo_key(event)
	if rate < 0:
		return false
	_queue_entry(rate)
	return true


func _queue_entry(rate: int) -> void:
	if rate == 0:
		_entry_paused = not _entry_paused
	else:
		_entry_rate = rate
		_entry_paused = false
	if between_rooms():
		var resume := _entry_rate if _entry_rate > 0 else _resume
		var speed := 0 if _entry_paused else resume
		_hud.show_tempo(speed, resume)
		_mark_tempo(speed, resume)


func _input(event: InputEvent) -> void:
	if not _controls_enabled():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if _speed == 0 and _observed_actor >= 0 and _view.get("heroes", []).size() > 1:
			_field._focus.release_focus()
			return
		_leave()
		return
	var rate := _tempo_key(event)
	if rate >= 0:
		_set_speed(_resume if rate == 0 and _speed == 0 else rate)
		get_viewport().set_input_as_handled()


func _leave() -> void:
	if _controls_enabled():
		stop()
		close_requested.emit()


func _fail(message: String) -> void:
	stop()
	failed.emit(message)
