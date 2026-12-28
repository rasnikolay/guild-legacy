extends SceneTree

# Внешняя проверка меню. Ответы заданы здесь, без хранилища и игрового моста.
class Replies extends RefCounted:
	var calls := []
	var pulses := 0
	var answer := ""

	func submit(payload: String) -> bool:
		calls.append(JSON.parse_string(payload))
		return true

	func poll() -> String:
		var result := answer
		answer = ""
		return result

	func pulse(frames: int) -> String:
		pulses += frames
		return "{}"


class Stub extends Control:
	func advance(_delta: float) -> void: pass
	func rainfall() -> float: return 0.0
	func set_rain(_value: float) -> void: pass
	func set_place(_value: String) -> void: pass
	func set_paused(_value: bool) -> void: pass
	func equipped(_value: bool) -> void: pass
	func stop() -> void: pass
	func discard() -> void: pass


class Menu extends "res://studio/main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		_screens = {"home":$Home, "bag":$Bag}
		$Home.requested.connect(_navigate)
		$Bag.requested.connect(_send)
		$Bag.close_requested.connect(_leave)
		muted = true

	func _cover() -> void: pass
	func _present_home(_data: Dictionary, _reset: bool) -> void: pass


var _game := Menu.new()
var _wire := Replies.new()
var _failed := false
var _snapshot := {"storage_hold":true,"away_pending":false,"guild":"А","founder":"Б","level":"1","weapon":"В",
	"attack":"3","health":"30","gold":"0","metal":"0","room":1,"last":false,"forge":true,
	"runs":[{"id":"7","speed":2,"paused":false,"title":"А","room":1,"scene_id":0,"slots":["1","","","",""]}]}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		push_error(clue)
		_failed = true


func _reply(answer: Dictionary) -> void:
	_wire.answer = JSON.stringify(answer)
	_game._process(0.0)


func _run() -> void:
	var home := preload("res://studio/home.gd").new()
	var bag := preload("res://r02/bag/bag.gd").new()
	home.name = "Home"
	bag.name = "Bag"
	_game.add_child(home)
	_game.add_child(bag)
	for id in ["Outdoors", "Ambience", "Fight", "Map"]:
		var stub := Stub.new()
		stub.name = id
		_game.add_child(stub)
	root.add_child(_game)
	_game._bridge = _wire
	_game.pending = "settle"
	_game._live_dirty = true
	_game._after_settle = {"op":"begin"}
	var failure := {"ok":false,"page":"home","code":"storage_full","home":_snapshot,"error":"Недостаточно места"}
	_reply(failure)
	_game._physics_process(1.0)
	_check(_game.page == "home" and not _game._live_dirty and _game._after_settle.is_empty() and _wire.calls.is_empty(),
		"Восстановление должно сбросить ожидание без повтора")
	_check(home._buttons.bag.has_focus() and home.runs.buttons[0].disabled, "Доступна сумка, поход остановлен")
	home._buttons.bag.pressed.emit()
	_check(_wire.calls == [{"op":"bag"}], "Сумка должна открыться из двора за одно действие")
	_reply({"ok":true,"page":"bag","home":_snapshot,"view":{"message":"","rows":[],"code":"ready","metal":"0"}})
	_game._physics_process(1.0)
	_check(_game.page == "bag" and bag._mode.visible and (not bag._forge.visible or bag._forge.disabled),
		"При удержании должна остаться ручная разгрузка")
	bag._back.pressed.emit()
	_reply({"ok":true,"page":"home","home":_snapshot})
	_game._physics_process(1.0)
	_check(_wire.pulses == 0 and _wire.calls == [{"op":"bag"},{"op":"home"}], "Повторный вход не должен давать такт")
	home._buttons.begin.pressed.emit()
	home._buttons.begin.pressed.emit()
	_check(_wire.calls.size() == 3 and _wire.calls.back() == {"op":"resume_storage"}, "Возобновление должно быть явным и однократным")
	_reply(failure)
	_game._physics_process(1.0)
	_check(_wire.pulses == 0 and not home._buttons.bag.disabled, "При нехватке доступ к сумке должен сохраниться")
	home._buttons.begin.pressed.emit()
	_snapshot.storage_hold = false
	_reply({"ok":true,"page":"home","home":_snapshot})
	_game._physics_process(1.0)
	_check(_wire.pulses == 1, "После разрешения должен пройти ровно один новый кадр")
	_game.pending = "settle"
	_snapshot.storage_hold = true
	failure.erase("code")
	_reply(failure)
	_check(_game.page == "blocked" and home._buttons.bag.disabled, "Обычная ошибка должна блокировать изменения")
	if not _failed:
		print("GL_STORAGE_HOLD_OK")
	quit(1 if _failed else 0)
