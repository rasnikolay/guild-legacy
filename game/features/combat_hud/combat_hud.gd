extends Control

signal speed_requested(value: int)
signal target_requested(id: int)
signal strike_requested()

const Vitals := preload("res://features/combat_hud/vitals.gd")
const Tempo := preload("res://features/combat_hud/tempo.gd")
const SLATE := Color("0d171eea")
const BRASS := Color("af8955")
const GOLD := Color("f5cb83")

@onready var _hero: Vitals = $Top/Hero
@onready var _location: Label = $Top/Location
@onready var _tempo: Tempo = $Top/Tempo
@onready var _targets: Array[Button] = [$Bottom/First, $Bottom/Second]
@onready var _vitals: Array[Vitals] = [$Bottom/First/Vitals, $Bottom/Second/Vitals]
@onready var _status: Label = $Bottom/Status
@onready var _message: Label = $Bottom/Message
@onready var _action: Button = $Bottom/Action

var _ids: Array[int] = [0, 0]
var _finished := false


func _ready() -> void:
	resized.connect(queue_redraw)
	_tempo.speed_requested.connect(speed_requested.emit)
	for i in _targets.size():
		_targets[i].pressed.connect(_request_target.bind(i))
	_action.pressed.connect(_request_action)
	_action.draw.connect(_draw_action)


func present(state: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_location.text = state["location"]
	_location.tooltip_text = _location.text
	_hero.present("Герой", state["hp"], state["max_hp"])
	_finished = state["finished"]
	_tempo.present(state["speed"], _finished)
	_present_targets(state["targets"], state["selected"])
	_action.text = "Завершено" if _finished else "Усиленный удар"
	_action.disabled = _finished or not state["can_strike"]
	_action.tooltip_text = "Удар недоступен" if _action.disabled else ""

	if _finished:
		_status.text = "БОЙ ЗАВЕРШЁН"
	elif state["speed"] == 0:
		_status.text = "АКТИВНАЯ ПАУЗА"
	else:
		_status.text = "В ПУТИ" if state.get("approaching", false) else "БОЙ ИДЁТ"
	_message.text = state["message"]
	if _message.text.is_empty() and not _finished:
		_message.text = ("Пробел — продолжить" if state["speed"] == 0
				else "Выберите цель · Пробел — пауза")
	_message.tooltip_text = _message.text


func _present_targets(targets: Array, selected: int) -> void:
	for i in _targets.size():
		var button := _targets[i]
		button.visible = i < targets.size()
		if not button.visible:
			button.disabled = true
			continue
		var target: Dictionary = targets[i]
		_ids[i] = target["id"]
		button.disabled = _finished or target["hp"] <= 0
		var marked := _ids[i] == selected and not button.disabled
		button.theme_type_variation = &"Marked" if marked else &""
		button.tooltip_text = target["name"]
		_vitals[i].modulate = Color("acb8bd") if button.disabled else Color.WHITE
		_vitals[i].present(target["name"], target["hp"], target["max_hp"], marked)


func _request_target(index: int) -> void:
	target_requested.emit(_ids[index])


func _request_action() -> void:
	if not _finished:
		strike_requested.emit()


func _draw() -> void:
	draw_rect($Top.get_rect(), SLATE)
	draw_rect($Bottom.get_rect(), SLATE)
	for y: float in [$Top.size.y - 2, $Bottom.position.y + 1]:
		draw_line(Vector2(0, y), Vector2(size.x, y), BRASS)
		for x: float in [22.0, size.x - 22.0]:
			draw_line(Vector2(x - 14, y), Vector2(x + 14, y), GOLD, 2)

	var center := Vector2(_location.get_rect().get_center().x, 61)
	draw_set_transform(center)
	for side: int in [-1, 1]:
		draw_line(Vector2(11 * side, 0), Vector2(102 * side, 0), BRASS)
		draw_line(Vector2(11 * side, 0), Vector2(38 * side, 0), GOLD, 2)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-7, 0), Vector2(0, -5), Vector2(7, 0), Vector2(0, 5),
	]), GOLD)


func _draw_action() -> void:
	var ink := Color("392512")
	if _action.disabled:
		_action.draw_set_transform(Vector2(39, 31))
		ink = Color("a7b5bd")
		_action.draw_arc(Vector2(0, -3), 7, PI, TAU, 20, ink, 3, true)
		_action.draw_rect(Rect2(-10, -3, 20, 15), ink)
		_action.draw_circle(Vector2(0, 4), 2.5, SLATE)
		return
	_action.draw_set_transform(Vector2(39, 31), PI / 4)
	_action.draw_colored_polygon(PackedVector2Array([
		Vector2(0, -22), Vector2(5, -12), Vector2(4, 8), Vector2(-4, 8), Vector2(-5, -12),
	]), ink)
	_action.draw_line(Vector2(0, -13), Vector2(0, 5), GOLD, 1.5, true)
	_action.draw_line(Vector2(-11, 8), Vector2(11, 8), ink, 4, true)
	_action.draw_line(Vector2(0, 8), Vector2(0, 20), ink, 4, true)
	_action.draw_circle(Vector2(0, 20), 3.5, ink)
