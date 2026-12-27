extends Control

signal close_requested()
signal finish_requested()
signal mute_changed(muted: bool)
signal auto_changed(enabled: bool)
signal paused_changed(paused: bool)
signal tempo_requested(run: Dictionary)
signal step()
signal failed(message: String)

enum Phase { OFF, ACTIVE, SETTLING, WAITING, CROSSING }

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

var _bridge: Object
var _phase := Phase.OFF
var _room := 0
var _cross_steps := 0
var _last_step_ms := -STEP_GAP_MS
var _view: Dictionary
var _location: String
var _message: String
var _queued_target := 0
var _speed := 1
var _resume := 1
var _run_id := ""
var _saving := false
var _entry_rate := -1
var _entry_paused := false
var _remaining := 0
var auto_strike := true
var balance: Dictionary = {}


func _ready() -> void:
	_hud.speed_requested.connect(_set_speed)
	_hud.target_requested.connect(_select)
	_hud.strike_requested.connect(_strike)
	_hud.auto_requested.connect(_set_auto)
	_back.pressed.connect(_leave)
	_mute.toggled.connect(_set_muted)
	visibility_changed.connect(_sync_activity)
	stop()


func start(bridge: Object, room: int, view: Dictionary, equipment: Dictionary, muted: bool) -> void:
	if (not is_instance_valid(bridge) or not bridge.has_method(&"pulse")
			or not bridge.has_method(&"select") or not bridge.has_method(&"strike")):
		_fail("Бой недоступен.")
		return
	if room not in [1, 2, 3] or not equipment.has_all(["wide", "chest", "gloves", "boots"]):
		_fail("Не удалось начать бой.")
		return
	if not _valid_view(view, []):
		_fail(str(view.get("error", INVALID_VIEW)))
		return
	var crossing := _phase == Phase.WAITING and room == _room + 1
	_bridge = bridge
	if _bridge.has_method(&"set_auto") and not _bridge.call(&"set_auto", auto_strike):
		_fail("Не удалось настроить умение.")
		return
	_phase = Phase.CROSSING if crossing else Phase.ACTIVE
	_room = room
	_cross_steps = 0
	_remaining = 0
	_view = view
	_view.auto_strike = auto_strike
	_location = "%s  ·  %d / 3" % [view.get("location", "Каменные своды"), room]
	_message = ""
	_queued_target = 0
	var run: Dictionary = view.get("run", {})
	_run_id = run.get("id", "")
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
	_phase = Phase.OFF
	_bridge = null
	_room = 0
	_cross_steps = 0
	_remaining = 0
	_last_step_ms = -STEP_GAP_MS
	_view = {}
	_queued_target = 0
	_resume = 1
	_run_id = ""
	_saving = false
	clear_entry_speed()
	_sound.reset()
	_sync_activity()


func _sync_activity() -> void:
	var visible_fight := _phase != Phase.OFF and is_visible_in_tree()
	var active := _controls_enabled()
	process_mode = PROCESS_MODE_INHERIT if visible_fight else PROCESS_MODE_DISABLED
	mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED if active or between_rooms() else MOUSE_BEHAVIOR_DISABLED
	focus_behavior_recursive = FOCUS_BEHAVIOR_INHERITED if active else FOCUS_BEHAVIOR_DISABLED
	set_process_input(active)
	set_physics_process(visible_fight and not _saving and (_phase == Phase.SETTLING or (active and _speed != 0)))
	_back.disabled = not active
	_mute.disabled = not active
	_sound.set_muted(not visible_fight or _mute.button_pressed)


func _physics_process(_delta: float) -> void:
	if _saving or not is_visible_in_tree():
		return
	if _phase == Phase.CROSSING:
		_advance_crossing()
	elif _phase == Phase.ACTIVE and _speed != 0:
		_pulse(_speed)
	elif _phase == Phase.SETTLING:
		# Доигрываем только анимацию. Последний снимок Rust остаётся неизменным.
		var frame := _view.duplicate()
		_remaining = maxi(0, _remaining - _resume)
		frame.tick = int(_view.tick) + FALL_TICKS - _remaining
		frame.events = []
		_field.present(frame)
		if _remaining == 0:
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
		_present(_view)


func _pulse(rate: int) -> void:
	if not _connected():
		return
	var json := JSON.new()
	var raw: String = _bridge.call(&"pulse", rate)
	if json.parse(raw) != OK or not json.data is Dictionary:
		_fail(INVALID_VIEW)
		return
	var view: Dictionary = json.data
	if not _valid_view(view, _view.targets):
		_fail(str(view.get("error", INVALID_VIEW)))
		return
	_field.present(view)
	# Обратный отсчёт следует за боевыми шагами, включая ускорение.
	if rate != 0 and not view.finished and view.get("events", []).is_empty():
		var changed: bool = view.can_strike != _view.can_strike
		_view = view
		if changed:
			_message = ""
			_show_hud()
		else:
			_hud.cooldown(int(view.get("cooldown_ticks", 0)), int(view.get("cooldown_total", 0)))
		return
	_present(view)


func _valid_view(view: Dictionary, previous: Array) -> bool:
	if not _numbers(view, ["tick", "hero_hp", "hero_max", "selected"]):
		return false
	if not view.get("finished") is bool or not view.get("can_strike") is bool:
		return false
	if not view.get("targets") is Array or view.targets.size() not in [1, 2]:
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
	if not view.get("events", []) is Array:
		return false
	for event in view.get("events", []):
		if not event is Dictionary or not event.has("kind"):
			return false
		if event.kind in ["started", "contact", "queued"]:
			if not _numbers(event, ["target_id", "tick"]) or int(event.target_id) not in ids:
				return false
			if not event.get("attack") is String:
				return false
	return int(view.selected) in ids


func _numbers(data: Dictionary, keys: Array) -> bool:
	for key in keys:
		if typeof(data.get(key)) not in [TYPE_INT, TYPE_FLOAT]:
			return false
	return true


func _present(view: Dictionary) -> void:
	if view.can_strike and not _view.get("can_strike", false):
		_message = ""
	_view = view
	for event: Dictionary in view.get("events", []):
		_sound.play_event(event)
		match event.kind:
			"queued":
				_queued_target = int(event.target_id)
			"rejected":
				if event.get("attack") == "power_strike":
					_queued_target = 0
				var unavailable: bool = event.get("reason") == "target_unavailable"
				_message = "Цель недоступна" if unavailable else "Удар недоступен"
			"started":
				if event.attack == "power_strike":
					_queued_target = 0
					_message = "Усиленный удар!"
			"contact":
				if event.attack == "power_strike":
					_message = "Усиленный удар использован"
	if view.finished:
		_phase = Phase.SETTLING
		_queued_target = 0
		_remaining = FALL_TICKS
		_message = "Сохраняем результат…"
		_sync_activity()
	_show_hud()


func _show_hud() -> void:
	var crossing := _phase == Phase.CROSSING
	var targets: Array[Dictionary] = []
	var selected: Dictionary = {}
	for target: Dictionary in _view.targets:
		var id := int(target.id)
		if id == int(_view.selected):
			selected = target
		targets.append({
			"id": id, "name": "Цель %d" % id,
			"hp": int(target.hp), "max_hp": int(target.max_hp),
		})
	_guard.present(selected, targets.size() == 1)
	var panel := {
		"location": "Переход в зал %d / 3" % _room if crossing else _location,
		"speed": _speed, "resume": _resume, "between_rooms": between_rooms(), "approaching": crossing,
		"message": "Цели следующего зала" if crossing and _message.is_empty() else _message,
		"hp": int(_view.hero_hp), "max_hp": int(_view.hero_max),
		"targets": targets, "selected": int(_view.selected),
		"queued_target": _queued_target,
		"can_strike": _view.can_strike, "finished": _view.finished,
		"cooldown_ticks": int(_view.get("cooldown_ticks", 0)),
		"cooldown_total": int(_view.get("cooldown_total", 0)),
	}
	if _bridge.has_method(&"set_auto"):
		panel.auto_strike = auto_strike
	if balance.has_all(["gold", "metal"]):
		panel.gold = str(balance.gold)
		panel.metal = str(balance.metal)
	_hud.present(panel)


func _set_auto(enabled: bool) -> void:
	if _saving or not _controls_enabled() or not _connected():
		return
	if _bridge.call(&"set_auto", enabled):
		auto_strike = enabled
		_view.auto_strike = enabled
		auto_changed.emit(enabled)
		_message = "Авто включено" if enabled else "Ручное управление"
	_show_hud()


func _controls_enabled() -> bool:
	return _phase in [Phase.ACTIVE, Phase.CROSSING] and is_visible_in_tree()


func _connected() -> bool:
	if is_instance_valid(_bridge):
		return true
	_fail(INVALID_VIEW)
	return false


func _select(id: int) -> void:
	if _saving or not _controls_enabled() or id == int(_view.selected) or not _connected():
		return
	if _bridge.call(&"select", id):
		_pulse(0)
	else:
		_message = "Цель недоступна"
		_show_hud()


func _strike() -> void:
	if _saving or not _controls_enabled() or _queued_target != 0 or not _view.can_strike or not _connected():
		return
	if _bridge.call(&"strike"):
		# На паузе событие queued придёт только после возобновления боя.
		_queued_target = int(_view.selected)
		_pulse(0)
	else:
		_message = "Удар недоступен"
		_show_hud()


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
	return _room < 3 and _phase in [Phase.SETTLING, Phase.WAITING] and is_visible_in_tree()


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
		_hud.show_tempo(0 if _entry_paused else resume, resume)


func _input(event: InputEvent) -> void:
	if not _controls_enabled():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_leave()
		return
	var rate := _tempo_key(event)
	if rate >= 0:
		_set_speed(_resume if rate == 0 and _speed == 0 else rate)
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not _controls_enabled() or not event is InputEventMouseButton:
		return
	if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id: int = _field.target_at(event.position)
		if id != 0:
			accept_event()
			_select(id)


func _leave() -> void:
	if _controls_enabled():
		stop()
		close_requested.emit()


func _fail(message: String) -> void:
	stop()
	failed.emit(message)
