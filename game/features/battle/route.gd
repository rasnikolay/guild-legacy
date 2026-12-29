extends Node

signal returned(state: Dictionary, equipment: bool, error: String)

var _battle = preload("res://features/battle/battle.tscn").instantiate()
var _stage: Node2D = _battle.get_node("Stage")
var _entry_shade := ColorRect.new()
var _summary = preload("res://features/summary/summary.tscn").instantiate()
var _profiles
var _state: Dictionary
var _pending := false


func _ready() -> void:
	# До ответа begin у бойцов ещё нет стартовых координат. Оставляем видимым зал.
	_stage.hide()
	add_child(_battle)
	_battle.completed.connect(_finish)
	_battle.exit_requested.connect(_return.bind(false))
	var overlay := CanvasLayer.new()
	overlay.layer = 2
	add_child(overlay)
	_entry_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_entry_shade.color = Color(0.008, 0.025, 0.044, 0.64)
	overlay.add_child(_entry_shade)
	_entry_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(_summary)
	_summary.retry_requested.connect(_retry)
	_summary.equipment_requested.connect(_return.bind(true))
	_summary.home_requested.connect(_return.bind(false))
	_battle.process_mode = Node.PROCESS_MODE_DISABLED
	_battle.get_node("Interface").hide()
	set_process(false)


func connect_audio(ambience: Node, muted: bool, on_mute: Callable) -> void:
	_battle.step.connect(ambience.step)
	_battle.pause_changed.connect(ambience.set_paused)
	_battle.get_node("Interface/Mute").button_pressed = muted
	_battle.get_node("Interface/Mute").toggled.connect(on_mute)


func begin(profiles, state: Dictionary) -> void:
	_profiles = profiles
	_state = state
	_submit({"op": "begin"})


func _finish(battle) -> void:
	# The native encounter owns its result. No award fields come from the UI.
	_submit({"op": "finish", "battle": battle})


func _submit(request: Dictionary) -> void:
	if _pending:
		return
	if not _profiles.submit(request):
		_return(false, "Хранилище занято. Обновите список кампаний.")
		return
	_pending = true
	set_process(true)


func _process(_delta: float) -> void:
	if _battle.settling:
		return
	var reply: Dictionary = _profiles.poll()
	if reply.is_empty():
		return
	_pending = false
	set_process(false)
	if not reply.ok:
		_return(false, reply.error)
		return

	var previous: int = _state.last.get("elapsed_ticks", 0)
	_state = reply
	if reply.has("battle"):
		_battle.process_mode = Node.PROCESS_MODE_INHERIT
		_battle.start(reply)
		if not _stage.visible:
			_stage.show()
			var reveal := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			reveal.tween_property(_entry_shade, "modulate:a", 0.0, 0.18)
			reveal.tween_callback(_entry_shade.hide)
		# Keep native objects scoped to this route.
		_state.erase("battle")
		_state.erase("targets")
		_state.erase("hero_hp")
	else:
		_battle.process_mode = Node.PROCESS_MODE_DISABLED
		_battle.get_node("Interface").hide()
		var result: Dictionary = reply.last.duplicate()
		result.previous_ticks = previous
		result.write_unconfirmed = reply.get("write_unconfirmed", false)
		_summary.present(result)


func _retry() -> void:
	_summary.hide()
	_stage.hide()
	_entry_shade.modulate.a = 1.0
	_entry_shade.show()
	_submit({"op": "begin"})


func _return(gear: bool, error: String = "") -> void:
	if not _pending:
		process_mode = Node.PROCESS_MODE_DISABLED
		returned.emit(_state, gear, error)
