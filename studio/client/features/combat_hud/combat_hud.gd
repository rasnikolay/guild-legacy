extends Control

signal speed_requested(value: int)
signal target_requested(id: int)
signal strike_requested()
signal auto_requested(enabled: bool)

const Vitals := preload("res://features/combat_hud/vitals.gd")
const Tempo := preload("res://features/combat_hud/tempo.gd")
const SLATE := Color("0d171eea")
const BRASS := Color("af8955")
const GOLD := Color("f5cb83")
const TICKS_PER_SECOND := 60

@onready var _hero: Vitals = $Top/Hero
@onready var _location: Label = $Top/Location
@onready var _resources: HBoxContainer = $Top/Resources
@onready var _gold: Label = $Top/Resources/Gold
@onready var _metal: Label = $Top/Resources/Metal
@onready var _tempo: Tempo = $Top/Tempo
@onready var _targets: Array[Button] = [$Bottom/First, $Bottom/Second]
@onready var _vitals: Array[Vitals] = [$Bottom/First/Vitals, $Bottom/Second/Vitals]
@onready var _status: Label = $Bottom/Status
@onready var _message: Label = $Bottom/Message
@onready var _action: Button = $Bottom/Action
@onready var _time: Label = $Bottom/Action/Time
@onready var _charge: ProgressBar = $Bottom/Action/Charge
@onready var _auto: Button = $Bottom/Auto

var _ids: Array[int] = [0, 0]
var _finished := false
var _tenths := 0


func _ready() -> void:
	resized.connect(queue_redraw)
	_tempo.speed_requested.connect(speed_requested.emit)
	for i in _targets.size():
		_targets[i].pressed.connect(_request_target.bind(i))
	_action.pressed.connect(_request_action)
	_action.draw.connect(_draw_action)
	_auto.toggled.connect(auto_requested.emit)


func present(state: Dictionary) -> void:
	if not is_node_ready():
		await ready
	_location.text = state["location"]
	_location.tooltip_text = _location.text
	_present_resources(state)
	_hero.present("Герой", state["hp"], state["max_hp"])
	_finished = state["finished"]
	_tempo.present(state["speed"], _finished and not state.get("between_rooms", false), int(state.get("resume", 0)))
	_present_targets(state["targets"], state["selected"])
	var paused: bool = state["speed"] == 0
	var approaching: bool = state.get("approaching", false)
	var queued := int(state.get("queued_target", 0))
	_present_action(state["selected"], state["can_strike"], paused, queued, approaching)
	_auto.disabled = _finished or not state.has("auto_strike")
	_auto.set_pressed_no_signal(state.get("auto_strike", false))
	cooldown(int(state.get("cooldown_ticks", 0)), int(state.get("cooldown_total", 0)))

	if _finished:
		_status.text = "БОЙ ЗАВЕРШЁН"
	elif approaching:
		_status.text = "В ПУТИ  ·  ПАУЗА" if paused else "В ПУТИ"
	elif paused:
		_status.text = "АКТИВНАЯ ПАУЗА"
	else:
		_status.text = "БОЙ ИДЁТ"
	_message.text = state["message"]
	if not _finished:
		if queued > 0:
			_message.text = ("При входе — удар по цели %d" if approaching
					else "Удар по цели %d в очереди") % queued
		elif _message.text.is_empty():
			_message.text = ("Выбрана цель %d" % state["selected"] if paused
					else "Выберите цель · Пробел — пауза")
		if paused:
			_message.text += "\nПробел — продолжить"
	_message.tooltip_text = _message.text


func show_tempo(speed: int, resume: int) -> void:
	_tempo.present(speed, false, resume)


func _present_resources(state: Dictionary) -> void:
	var show_row := state.has("gold") and state.has("metal")
	if _resources.visible != show_row:
		_resources.visible = show_row
		_location.offset_top = 3.0 if show_row else 9.0
		_location.offset_bottom = 39.0 if show_row else 55.0
		queue_redraw()
	if show_row:
		_present_amount(_gold, "Золото", state["gold"])
		_present_amount(_metal, "Металл", state["metal"])


func _present_amount(label: Label, caption: String, amount: String) -> void:
	var line := caption + "  " + amount
	if label.text == line:
		return
	label.text = line
	label.tooltip_text = line
	# Из 520 пикселей ряда 96 занимают иконки и отступы. Полное число остаётся в подсказке.
	var font := label.get_theme_font(&"font")
	var points := label.get_theme_font_size(&"font_size")
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	label.custom_minimum_size.x = minf(212.0, ceilf(width) + 2.0)


func cooldown(ticks: int, total: int) -> void:
	# Остаток приходит из боя. На паузе у HUD нет собственного отсчёта.
	var charging := not _finished and ticks > 0 and total > 0
	if _time.visible != charging:
		_time.visible = charging
		_charge.visible = charging
		_action.queue_redraw()
	if not charging:
		return
	var remaining := mini(ticks, total)
	if _charge.max_value != total:
		_charge.max_value = total
	_charge.value = total - remaining
	# До последнего тика показываем хотя бы одну десятую.
	var tenths := ceili(remaining * 10.0 / TICKS_PER_SECOND)
	if _tenths != tenths:
		_tenths = tenths
		_time.text = ("%.1f с" % (tenths / 10.0)).replace(".", ",")


func _present_action(selected: int, available: bool, paused: bool, queued: int,
		approaching: bool) -> void:
	_action.disabled = _finished or not available or queued > 0
	_action.text = "Усиленный удар"
	if _finished:
		_action.text = "Завершено"
		_action.tooltip_text = "Бой завершён"
	elif queued > 0:
		_action.tooltip_text = "Удар по цели %d в очереди. Смена цели не изменит приказ." % queued
	elif not available:
		_action.tooltip_text = "Удар недоступен"
	elif approaching:
		_action.text = "Удар в очередь"
		_action.tooltip_text = "При входе в следующий зал герой усилит первую атаку по цели %d." % selected
	elif paused:
		_action.text = "Удар в очередь"
		_action.tooltip_text = ("После паузы герой нанесёт усиленный удар по цели %d\n"
				+ "при следующей атаке.") % selected
	else:
		_action.tooltip_text = "Следующая атака героя — усиленный удар по цели %d." % selected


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
	if not _action.disabled:
		strike_requested.emit()


func _draw() -> void:
	draw_rect($Top.get_rect(), SLATE)
	draw_rect($Bottom.get_rect(), SLATE)
	for y: float in [$Top.size.y - 2, $Bottom.position.y + 1]:
		draw_line(Vector2(0, y), Vector2(size.x, y), BRASS)
		for x: float in [22.0, size.x - 22.0]:
			draw_line(Vector2(x - 14, y), Vector2(x + 14, y), GOLD, 2)

	if _resources.visible:
		return
	var center := Vector2(_location.get_rect().get_center().x, 61)
	draw_set_transform(center)
	for side: int in [-1, 1]:
		draw_line(Vector2(11 * side, 0), Vector2(102 * side, 0), BRASS)
		draw_line(Vector2(11 * side, 0), Vector2(38 * side, 0), GOLD, 2)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-7, 0), Vector2(0, -5), Vector2(7, 0), Vector2(0, 5),
	]), GOLD)


func _draw_action() -> void:
	if _time.visible:
		return
	var ink := Color("392512")
	if _action.disabled:
		_action.draw_set_transform(Vector2(31, 31))
		ink = Color("a7b5bd")
		_action.draw_arc(Vector2(0, -3), 7, PI, TAU, 20, ink, 3, true)
		_action.draw_rect(Rect2(-10, -3, 20, 15), ink)
		_action.draw_circle(Vector2(0, 4), 2.5, SLATE)
		return
	_action.draw_set_transform(Vector2(31, 31), PI / 4)
	_action.draw_colored_polygon(PackedVector2Array([
		Vector2(0, -22), Vector2(5, -12), Vector2(4, 8), Vector2(-4, 8), Vector2(-5, -12),
	]), ink)
	_action.draw_line(Vector2(0, -13), Vector2(0, 5), GOLD, 1.5, true)
	_action.draw_line(Vector2(-11, 8), Vector2(11, 8), ink, 4, true)
	_action.draw_line(Vector2(0, 8), Vector2(0, 20), ink, 4, true)
	_action.draw_circle(Vector2(0, 20), 3.5, ink)
