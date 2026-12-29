extends Control

signal close_requested()
signal speed_requested(speed: int)

const Field := preload("res://r03/duet/field.gd")
const Member := preload("res://r03/duet/member.gd")
const ROWS := ["Передний ряд · 1", "Передний ряд · 2", "Задний ряд · 1", "Задний ряд · 2", "Задний ряд · 3"]
const RESULTS := {"won": "Победа", "lost": "Поражение", "limit": "Лимит обменов исчерпан"}
const PAPER := Color("fbefd9")
const MUTED := Color("bed2d8")
const TRIM := Color("9d8057")
const HEADING_LEFT := 462
const HEADING_WIDTH := 336

@export var title_font: Font
@onready var _field: Field = $Field
@onready var _tempo = $Tempo

var _frame: Dictionary
var _turn := -1
var _speed := -1
var _stage := -1
var _ended := false


func _ready() -> void:
	$Location.set_environment(0.0, 0.82, 0.0, 0.3)
	$Back.pressed.connect(close_requested.emit)
	_tempo.speed_requested.connect(speed_requested.emit)


func present(frame: Dictionary, phase: float, speed: int) -> void:
	var turn := int(frame.turn)
	var changed: bool = turn != _turn or (not is_same(frame, _frame) and frame != _frame)
	var t := clampf(phase, 0.0, 1.0)
	if changed:
		_turn = turn
		_frame = frame
		_field.prepare(frame)
	if changed or t != _field.phase:
		_field.present(t)
	var ended: bool = frame.status != "live" and t >= 1.0
	if _speed != speed or _ended != ended:
		_speed = speed
		_ended = ended
		_tempo.present(speed, ended)
		queue_redraw()

	# Надписи и шкалы в рамке меняются только в моменты событий.
	var stage := 0
	if turn > 0:
		for i in _field.count:
			if t >= _field.members[i].strike:
				stage += 1
		if t >= Member.REPLY:
			stage += 1
		if t >= Member.RESTORE:
			stage += 1
	if changed or stage != _stage:
		_stage = stage
		queue_redraw()


func _draw() -> void:
	if _turn < 0:
		return
	draw_rect(Rect2(0, 0, 1280, 80), Color("0d1921f7"))
	draw_rect(Rect2(0, 79, 1280, 1), TRIM)
	draw_rect(Rect2(0, 606, 1280, 114), Color("0d1921f7"))
	draw_rect(Rect2(0, 606, 1280, 1), TRIM)
	_heading()
	if _field.count == 2:
		_hero(28, 382, _field.members[0])
		_hero(432, 382, _field.members[1])
		_foe(856, 396)
	else:
		_hero(78, 510, _field.members[0])
		_foe(692, 510)


func _text(x: float, y: float, width: float, value: String, px: int, tint: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, title: bool = false) -> void:
	var face: Font = title_font if title else get_theme_default_font()
	draw_string(face, Vector2(x, y), value, align, width, px, tint)


func _heading() -> void:
	_text(30, 40, 218, "Обмен  %d / 16" % _turn, 23, PAPER, HORIZONTAL_ALIGNMENT_LEFT, true)
	for i in 16:
		draw_rect(Rect2(30 + 12 * i, 54, 9, 4), Field.GOLD if i < _turn else Color("42515a"))
	if _speed == 0 and not _ended:
		_text(814, 47, 84, "Пауза", 20, Field.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	if _ended:
		_text(HEADING_LEFT, 48, HEADING_WIDTH, "Бой завершён", 21, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		_result()
	elif _field.target != null:
		var hero: Dictionary = _field.target.data
		_text(HEADING_LEFT, 29, HEADING_WIDTH, "Следующая цель врага", 16, Field.GOLD,
				HORIZONTAL_ALIGNMENT_CENTER)
		_text(HEADING_LEFT, 59, HEADING_WIDTH, hero.name, 24, PAPER, HORIZONTAL_ALIGNMENT_CENTER, true)
	else:
		var label: String = "Цель не выбрана" if _frame.status == "live" else "Последний обмен"
		_text(HEADING_LEFT, 48, HEADING_WIDTH, label, 21, MUTED, HORIZONTAL_ALIGNMENT_CENTER)


func _result() -> void:
	var color: Color = Field.GOLD if _frame.status == "won" else PAPER
	draw_rect(Rect2(370, 105, 540, 80), Color("0d1921f7"))
	draw_rect(Rect2(374, 109, 532, 72), TRIM, false, 1)
	for side: int in [-1, 1]:
		var at := Vector2(640 + side * 266, 145)
		draw_set_transform(at, PI * 0.25)
		draw_rect(Rect2(-8, -8, 16, 16), Field.INK)
		draw_rect(Rect2(-6, -6, 12, 12), color, false, 2)
		draw_rect(Rect2(-2, -2, 4, 4), color)
	draw_set_transform(Vector2.ZERO)
	_text(396, 156, 488, RESULTS[_frame.status], 32, color, HORIZONTAL_ALIGNMENT_CENTER, true)


func _hero(x: int, width: int, member: Member) -> void:
	var hero: Dictionary = member.data
	var marker: bool = member == _field.target
	if marker:
		draw_rect(Rect2(x - 9, 615, width + 18, 96), Color("342d25"))
		draw_rect(Rect2(x - 9, 615, width + 18, 96), TRIM, false, 1)
		draw_rect(Rect2(x - 9, 615, 3, 96), Field.GOLD)
	_text(x + 6, 646, width - 146, hero.name, 22, Field.GOLD if marker else PAPER,
			HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(x, 645, width - 6, "%d / %d" % [member.hp, hero.max], 18, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	_field_bar(Rect2(x + 6, 657, width - 12, 9), member.hp, int(hero.max), Field.JADE)
	_text(x + 6, 695, 168, ROWS[int(hero.slot)], 16, MUTED)
	var right := x + width - 6
	if _turn > 0 and _field.phase >= member.strike:
		_text(right - 202, 695, 94, "Удар %d" % hero.attack, 16, Field.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	if _field.phase >= Member.REPLY and int(hero.hit) > 0:
		_text(right - 105, 695, 53, "−%d" % hero.hit, 18, Field.RED, HORIZONTAL_ALIGNMENT_RIGHT)
	if _field.phase >= Member.RESTORE and int(hero.heal) > 0:
		_text(right - 51, 695, 51, "+%d" % hero.heal, 18, Field.JADE, HORIZONTAL_ALIGNMENT_RIGHT)


func _foe(x: int, width: int) -> void:
	var enemy: Dictionary = _field.enemy
	draw_line(Vector2(x - 21, 623), Vector2(x - 21, 701), Color("536169"), 1)
	_text(x, 646, width - 150, "Противник", 22, PAPER, HORIZONTAL_ALIGNMENT_LEFT, true)
	_text(x, 645, width, "%d / %d" % [_field.hp, enemy.max], 18, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
	_field_bar(Rect2(x, 657, width, 9), _field.hp, int(enemy.max), Field.RED)
	if int(enemy.max_shield) > 0:
		_text(x, 695, 65, "Щит", 16, Field.SKY)
		_field_bar(Rect2(x + 62, 683, width - 178, 7), _field.shield, int(enemy.max_shield), Field.SKY)
		_text(x, 695, width, "%d / %d" % [_field.shield, enemy.max_shield], 16, Field.SKY,
				HORIZONTAL_ALIGNMENT_RIGHT)


func _field_bar(rect: Rect2, value: int, maximum: int, tint: Color) -> void:
	draw_rect(rect.grow(1), Color("576166"))
	draw_rect(rect, Color("081118"))
	rect.size.x *= clampf(float(value) / maxi(1, maximum), 0.0, 1.0)
	draw_rect(rect, tint)
	rect.size.y = 2
	draw_rect(rect, Color("fff7db70"))
