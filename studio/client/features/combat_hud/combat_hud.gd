extends Control

signal speed_requested(value: int)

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
@onready var _targets: Array[Control] = [$Bottom/First, $Bottom/Second]
@onready var _vitals: Array[Vitals] = [$Bottom/First/Vitals, $Bottom/Second/Vitals]
@onready var _status: Label = $Bottom/Status
@onready var _message: Label = $Bottom/Message
@onready var _time: Label = $Bottom/Action/Time
@onready var _charge: ProgressBar = $Bottom/Action/Charge

var _group: Array = []
var _focus_id := 0
var _finished := false
var _tenths := 0


func _ready() -> void:
	resized.connect(queue_redraw)
	_tempo.speed_requested.connect(speed_requested.emit)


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
		if _message.text.is_empty():
			_message.text = "Герой выбирает цель и приём"
		_message.text += "\nПробел — продолжить" if paused else "\nПробел — пауза    ·    1, 2, 4 — скорость"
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


func _present_targets(targets: Array, selected: int) -> void:
	if targets.size() > 2 or not _group.is_empty():
		_group = targets if targets.size() > 2 else []
		_focus_id = selected
		queue_redraw()
	for i in _targets.size():
		var panel := _targets[i]
		panel.visible = _group.is_empty() and i < targets.size()
		if not panel.visible:
			continue
		var target: Dictionary = targets[i]
		var marked: bool = target.id == selected and target.hp > 0
		_vitals[i].modulate = Color("acb8bd") if target.hp <= 0 else Color.WHITE
		_vitals[i].present(target.name, target.hp, target.max_hp, marked)


func _draw_group() -> void:
	# Левая часть нижней панели до x=584. Правая остаётся для статуса и умения.
	var font := get_theme_default_font()
	var pitch := 560.0 / _group.size()
	var width := pitch - 10.0
	for i in _group.size():
		var target: Dictionary = _group[i]
		var at := Vector2(28.0 + pitch * i, $Bottom.position.y + 16)
		var hp := int(target.hp)
		var capacity := maxi(1, int(target.max_hp))
		var marked := int(target.id) == _focus_id and hp > 0
		var tint := GOLD if marked else Color("e1e9e9") if hp > 0 else Color("85959a")
		draw_rect(Rect2(at, Vector2(width, 70)), Color("19303a") if hp > 0 else Color("111d23"))
		if marked:
			draw_rect(Rect2(at, Vector2(width, 70)), GOLD, false, 2)
		draw_string(font, at + Vector2(0, 22), target.name, HORIZONTAL_ALIGNMENT_CENTER, width, 16, tint)
		draw_string(font, at + Vector2(0, 44), "%d / %d" % [hp, capacity], HORIZONTAL_ALIGNMENT_CENTER, width, 16, tint)
		var track := Rect2(at + Vector2(8, 53), Vector2(width - 16, 8))
		draw_rect(track, Color("08151c"))
		track.size.x *= clampf(float(hp) / capacity, 0.0, 1.0)
		draw_rect(track, Color("da7258"))


func _draw() -> void:
	draw_rect($Top.get_rect(), SLATE)
	draw_rect($Bottom.get_rect(), SLATE)
	if not _group.is_empty():
		_draw_group()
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
