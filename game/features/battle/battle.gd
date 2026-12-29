extends Node

signal exit_requested
signal completed(battle)
signal step
signal pause_changed(paused: bool)

const StageView := preload("res://features/battle/stage.gd")
const RoomDetails := preload("res://features/room_details/room_details.gd")
const STEP_TICKS := 20
const ENTRY_TICKS := STEP_TICKS * StageView.ENTRY_CYCLES
const PASSAGE_TICKS := STEP_TICKS * StageView.PASSAGE_CYCLES

@onready var _hud = $Interface/HUD
@onready var _stage: StageView = $Stage
var _details := RoomDetails.new()
var _previous_details := RoomDetails.new()
var _passage := preload("res://features/passage/passage.gd").new()
var _sound := preload("res://features/sound/encounter_sound.gd").new()
var _encounter
var settling := false
var _room := 0
var _entry_ticks := ENTRY_TICKS
var _scenery_origin := 0
var _tick: int
var _speed := 1
var _resume := 1
var _state: Dictionary
var _struck := false


func _ready() -> void:
	$PreviousDungeon.add_child(_previous_details)
	$Dungeon.add_child(_details)
	# The new room's left edge is the seam, above both floors and below Stage.
	_passage.hide()
	$Dungeon.add_child(_passage)
	add_child(_sound)
	$Interface/Mute.toggled.connect(_sound.set_muted)
	_hud.speed_requested.connect(_set_speed)
	_hud.target_requested.connect(_select)
	_hud.strike_requested.connect(_strike)
	$Interface/Back.pressed.connect(_leave)
	set_physics_process(false)


func start(view: Dictionary) -> void:
	# Only route's confirmed finish can advance this instance. Retry starts at 1.
	var crossing: bool = _state.get("finished", false) and view.encounter == _room + 1
	if crossing:
		_previous_details.set_room(_room)
	_room = view.encounter
	_details.set_room(_room)
	_entry_ticks = PASSAGE_TICKS if crossing else ENTRY_TICKS
	# Carry the previous frame's light and particles through the change of rooms.
	_scenery_origin = (_scenery_origin + _tick if crossing else 0) + _entry_ticks
	_tick = -_entry_ticks
	_encounter = view.battle
	settling = false
	$Interface/Back.disabled = false
	$Interface.show()
	_speed = _resume
	_sound.reset()
	_sound.set_speed(_speed)
	_struck = false
	var targets: Array[Dictionary] = []
	for enemy in view.targets:
		targets.append({"id": enemy.id, "name": "Паук %d" % enemy.id,
			"hp": enemy.hp, "max_hp": enemy.hp})
	_state = {
		"location": "Каменные своды  ·  %d / 3" % view.encounter, "approaching": true,
		"hp": view.hero_hp, "max_hp": view.hero_hp,
		"targets": targets, "selected": 1, "speed": _speed, "can_strike": true,
		"message": "", "finished": false,
	}
	_stage.reset(view.equipped.wide, targets.size(), crossing)
	_stage.select(_state.selected)
	_show_scenery()
	_hud.present(_state)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if _speed == 0:
		return
	if _tick < 0:
		var advance := mini(_speed, -_tick)
		if posmod(-_tick, STEP_TICKS) < advance:
			step.emit()
		_tick += advance
		_stage.enter(float(_tick + _entry_ticks) / _entry_ticks)
		if _tick == 0:
			_state.approaching = false
			_hud.present(_state)
	elif not _state.finished:
		var events: Array = _encounter.pulse(_speed)
		for event in events:
			_apply(event)
		if not events.is_empty():
			_hud.present(_state)
		_tick += _speed
		_stage.show_tick(_tick - 1)
	else:
		# Display the last impact without issuing additional simulation steps.
		_tick += _speed
		_stage.show_tick(_tick - 1)
		if _tick > _state.last_tick + 24:
			set_physics_process(false)
			settling = false
	_show_scenery()


func _show_scenery() -> void:
	var seconds := (_scenery_origin + _tick) / 60.0
	$Dungeon.position = _stage.position
	$Dungeon.set_time(seconds)
	_details.set_time(seconds)
	var crossing := _entry_ticks == PASSAGE_TICKS and _tick < 0
	$PreviousDungeon.visible = crossing
	_passage.visible = crossing
	if crossing:
		$PreviousDungeon.position = _stage.position - Vector2(StageView.ROOM_WIDTH, 0)
		$PreviousDungeon.set_time(seconds)
		_previous_details.set_time(seconds)
		# Fade the overlap at the screen edges so the resting room doesn't pop.
		var edge_ticks := mini(_tick + _entry_ticks, -_tick)
		_passage.modulate.a = smoothstep(0.0, 30.0, edge_ticks)
		_passage.set_time(seconds)


func _apply(event: Dictionary) -> void:
	_sound.play_event(event)
	match event.kind:
		"selected":
			_state.selected = event.target_id
			_stage.select(event.target_id)
		"queued":
			_state.message = "Усиленный удар подготовлен"
		"rejected":
			if event.has("attack") and event.reason == "target_unavailable":
				_state.can_strike = not _struck
			_state.message = "Цель недоступна" if event.reason == "target_unavailable" else "Удар недоступен"
		"started":
			_stage.windup(event)
			if event.attack == "power_strike":
				_struck = true
				_state.message = "Усиленный удар!"
		"contact":
			if event.attack == "counter":
				_state.hp = event.hp
			else:
				for enemy in _state.targets:
					if enemy.id == event.target_id:
						enemy.hp = event.hp
			_stage.contact(event)
			if _struck:
				_state.message = "Усиленный удар использован"
		"finished":
			_state.finished = true
			_state.last_tick = event.tick
			_state.message = "Сохраняем результат…"
			_stage.select(0)
			$Interface/Back.disabled = true
			settling = true
			completed.emit(_encounter)


func _select(id: int) -> void:
	if _state.finished or not _encounter.select_target(id):
		return
	# Preview the requested target while paused. The next step confirms or rejects it.
	_state.selected = id
	_stage.select(id)
	_hud.present(_state)


func _strike() -> void:
	if _state.finished or not _state.can_strike:
		return
	if _encounter.power_strike(_state.selected):
		_state.can_strike = false
		_state.message = "Удар по цели %d в очереди" % _state.selected
		_hud.present(_state)


func _set_speed(value: int) -> void:
	if _state.finished or value == _speed or value not in [0, 1, 2, 4]:
		return
	_speed = value
	pause_changed.emit(value == 0)
	_sound.set_speed(value)
	if value != 0:
		_resume = value
	_state.speed = _speed
	_hud.present(_state)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE: _leave()
		KEY_SPACE: _set_speed(_resume if _speed == 0 else 0)
		KEY_1, KEY_KP_1: _set_speed(1)
		KEY_2, KEY_KP_2: _set_speed(2)
		KEY_4, KEY_KP_4: _set_speed(4)
		_: return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id: int = _stage.target_at(_stage.get_local_mouse_position())
		if id != 0:
			_select(id)


func _leave() -> void:
	if _state.finished:
		return
	process_mode = Node.PROCESS_MODE_DISABLED
	exit_requested.emit()
