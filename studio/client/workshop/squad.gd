extends Control
# Весь сценарий находится в отладочном стенде. Сохранения игрока недоступны.
signal action_requested(action: Dictionary)
signal close_requested()

const ROOMS := {
	"lineup": preload("res://r03/lineup/lineup.tscn"),
	"exchange": preload("res://r03/exchange/exchange.tscn"),
	"battle": preload("res://r03/duet/duet.tscn"),
}
const Lobby := preload("res://workshop/lobby.gd")
const EXCHANGE := 1.4
var room
var page := ""
var body := {}
var previous := ""
var _locked := false
var _speed := 1
var _last_speed := 1
var _phase := 0.0


func present(view: Dictionary) -> void:
	var change: bool = page != view.page
	_locked = false
	body = view.body
	if change:
		if is_instance_valid(room):
			room.hide()
			room.queue_free()
		previous = page
		page = view.page
		room = Lobby.new() if page == "home" else ROOMS[page].instantiate()
		add_child(room)
		room.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		room.close_requested.connect(_back)
		match page:
			"home":
				room.action_requested.connect(_submit)
			"lineup":
				room.apply_requested.connect(_positions)
			"exchange":
				room.action_requested.connect(_transfer)
			"battle":
				room.speed_requested.connect(_tempo)
				_speed = 1
				_last_speed = 1
	if page == "battle":
		_phase = 0.0
		_paint_fight()
	elif page == "home":
		room.show_roster(body, previous if change else "")
	else:
		room.present(body)
	set_process(page == "battle")


func show_error(message: String) -> void:
	_locked = false
	if page == "battle":
		_tempo(0)
	if is_instance_valid(room) and room.has_method("show_error"):
		room.show_error(message)


func _back() -> void:
	if page == "home":
		close_requested.emit()
	else:
		_submit({"back": true})


func _submit(request: Dictionary) -> void:
	if _locked or not is_visible_in_tree():
		return
	_locked = true
	action_requested.emit(request)


func _transfer(command: Dictionary) -> void:
	_submit({"exchange": command})


func _positions(keys: Array) -> void:
	_submit({"positions": keys})


func _tempo(rate: int) -> void:
	if rate not in [0,1,2,4] or page != "battle" or (body.status != "live" and _phase >= 1.0):
		return
	_speed = rate
	if _speed > 0:
		_last_speed = _speed
	_paint_fight()


func _paint_fight() -> void:
	room.present(body, _phase, _speed)


func _process(delta: float) -> void:
	if page != "battle" or _locked or _speed == 0:
		return
	_phase = minf(_phase + delta * _speed / EXCHANGE, 1.0)
	_paint_fight()
	if _phase >= 1.0:
		if body.status == "live":
			_submit({"turn": true})
		else:
			set_process(false)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if page != "battle":
		return
	match event.keycode:
		KEY_1, KEY_KP_1: _tempo(1)
		KEY_2, KEY_KP_2: _tempo(2)
		KEY_4, KEY_KP_4: _tempo(4)
		KEY_SPACE: _tempo(_last_speed if _speed == 0 else 0)
		KEY_ESCAPE: _back()
		_: return
	get_viewport().set_input_as_handled()
