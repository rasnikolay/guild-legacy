extends Control

const YARD := preload("res://r02/trial/yard.svg")
const TARGET := preload("res://r02/trial/target.svg")
const SHIELD := preload("res://r02/trial/shield.svg")
const GOLD := Color("#ebc58a")
const PAPER := Color("#f8ecd5")
const SOFT := Color("#bdcfd2")
const RULE := Color("#40545b")
const STEEL := Color("#7dbdd6")
const HEALTH := Color("#da8865")
const END := HORIZONTAL_ALIGNMENT_RIGHT

@onready var _face := get_theme_default_font()
var _heading := SystemFont.new()
var _title: String
var _item_name: String
var _comparison: String
var _stats: Array
var _contacts: Array
var _guarded := false
var _mirrored := false
var _hit: Dictionary
var _index := 0
var _phase := 1.0
var _motion: Tween


func _ready() -> void:
	_heading.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_heading.font_weight = 700


func setup(view: Dictionary, row: Dictionary, side: String) -> void:
	_title = view[side + "_label"]
	var item: Variant = view.get(side + "_name")
	_item_name = item.strip_edges() if item is String else ""
	_mirrored = side == "after"
	var run: Dictionary = row[side]
	var other: Dictionary = row.before if _mirrored else row.after
	var difference := int(run.hits) - int(other.hits)
	if difference == 0:
		_comparison = "Поровну"
	elif difference < 0:
		_comparison = "На %d меньше" % absi(difference)
	else:
		_comparison = "На %d больше" % difference
	_contacts = run.contacts
	_guarded = row.id == "shield"
	_stats = [
		["Атака", "%d" % int(view.attack[side])],
		["Здоровье героя", "%d" % int(view.start_hp[side])],
		["Прогноз 1-го удара", "%d" % int(row.forecast[side])],
		["Всего ударов", "%d" % int(run.hits)],
	]
	if _guarded:
		var count := int(run.shield_hits)
		var following := "—" if count == _contacts.size() else "%d" % int(_contacts[count].hp_loss)
		_stats.append(["Ударов до пробития", "%d" % count])
		_stats.append(["Урон следующего удара", following])


func display(index: int, animate: bool) -> void:
	settle()
	_index = mini(index, _contacts.size() - 1)
	_hit = _contacts[_index]
	if animate and index == _index:
		_set_phase(0.0)
		_motion = create_tween()
		_motion.tween_method(_set_phase, 0.0, 1.0, 0.48)


func settle() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
	_set_phase(1.0)


func _set_phase(value: float) -> void:
	_phase = value
	queue_redraw()


func _text(x: float, y: float, text: String, px := 18, tint := SOFT,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, limit := 330) -> void:
	var width := _face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	while width > limit and px > 14:
		px -= 1
		width = _face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if align == END:
		x -= minf(width, limit)
	draw_string(_face, Vector2(roundf(x), y), text, HORIZONTAL_ALIGNMENT_LEFT, limit, px, tint)


func _draw() -> void:
	if _hit.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#101d24"))
	draw_rect(Rect2(216, 0, 380, 54), Color("#1c2f38"))
	_paint_yard()
	draw_line(Vector2(216, 0), Vector2(216, 242), Color("#967851"))
	if _item_name.is_empty():
		draw_string(_heading, Vector2(238, 37), _title, HORIZONTAL_ALIGNMENT_LEFT, 336, 26, PAPER)
	else:
		draw_string(_heading, Vector2(238, 23), _title, HORIZONTAL_ALIGNMENT_LEFT, 336, 22, PAPER)
		_text(238, 46, _item_name, 17, GOLD, HORIZONTAL_ALIGNMENT_LEFT, 336)
	for i in _stats.size():
		var y := 81 + i * 29 if _guarded else 90 + i * 39
		var tint := GOLD if i == 3 else PAPER
		_text(238, y, _stats[i][0], 18, GOLD if i == 3 else SOFT)
		if i == 3:
			_text(526, y, _comparison, 16, SOFT, END, 142)
		_text(572, y, _stats[i][1], 21, tint, END, 132)
	draw_rect(Rect2(0, 242, 596, 56), Color("#21343d"))
	var done := _index == _contacts.size() - 1
	var title := "Удар %d" % (_index + 1)
	if done:
		title += "  ·  Итог"
	_text(24, 278, title, 21, GOLD, HORIZONTAL_ALIGNMENT_LEFT, 165)
	_text(202, 278, "Целей до удара  %d" % int(_hit.alive), 17, PAPER)
	_text(572, 278, "Прогноз  %d" % int(_hit.forecast), 18, PAPER, END, 202)
	_text(24, 329, "Состояние цели", 16)
	_text(466, 329, "До → после", 16, SOFT, END)
	_text(572, 329, "Потеря", 16, SOFT, END)
	_gauge(364, "Щит", "shield", STEEL)
	_gauge(412, "Здоровье", "hp", HEALTH)
	draw_rect(Rect2(0.5, 0.5, 595, 447), RULE, false)
	draw_line(Vector2(0, 0.5), Vector2(216, 0.5), GOLD)


func _gauge(y: int, label: String, field: String, tint: Color) -> void:
	var initial := int(_contacts[0][field])
	var start := int(_hit[field])
	var finish := int(_hit[field + "_left"])
	var loss := int(_hit[field + "_loss"])
	_text(24, y + 7, label, 18, SOFT if initial == 0 else PAPER)
	var track := Rect2(130, y - 6, 204, 12)
	draw_rect(track.grow(2), RULE)
	draw_rect(track.grow(1), Color("#08141b"))
	if initial == 0:
		_text(466, y + 7, "—", 19, SOFT, END)
		_text(572, y + 7, "—", 19, SOFT, END)
		return
	# Начальные значения целей одинаковы в пробе. Длина отражает только
	# переход между двумя значениями одного контакта, включая смену цели.
	var fraction := lerpf(start, finish, ease(_phase, 0.37)) / initial
	track.size.x *= clampf(fraction, 0.0, 1.0)
	if track.size.x > 0.0:
		draw_rect(track, tint)
		draw_line(track.position, track.position + Vector2(track.size.x, 0), tint.lightened(0.4))
	_text(466, y + 7, "%d → %d" % [start, finish], 19, PAPER, END)
	_text(572, y + 7, "%d" % loss, 21, tint if loss > 0 else SOFT, END)


func _paint_yard() -> void:
	if _mirrored:
		draw_set_transform(Vector2(216, 0), 0, Vector2(-1, 1))
	draw_texture_rect(YARD, Rect2(0, 0, 216, 242), false)
	draw_set_transform(Vector2.ZERO)
	var group := int(_contacts[0].alive) > 1
	var first := int(_hit.alive) > 1
	if first:
		_target(Vector2(149, 102), 0.63, false)
		_target(Vector2(73, 123), 0.83, true)
	elif group:
		_target(Vector2(149, 102), 0.63, true)
	else:
		_target(Vector2(108, 108), 1.0, true)
	if int(_hit.shield) > 0 and int(_hit.shield_left) == 0:
		draw_rect(Rect2(0, 207, 216, 35), Color("#0c1a21eb"))
		draw_string(_face, Vector2(0, 230), "Щит пробит", HORIZONTAL_ALIGNMENT_CENTER, 216, 17, GOLD)


func _target(center: Vector2, factor: float, active: bool) -> void:
	var recoil := sin(_phase * PI) if active else 0.0
	var tint := Color.WHITE if active else Color("#abb8c0")
	if active and int(_hit.hp_left) == 0:
		tint = tint.lerp(Color("#808991"), _phase)
	draw_set_transform(center, 0, Vector2.ONE * factor)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-42, 94), Vector2(16, 87), Vector2(68, 96), Vector2(21, 100),
	]), Color("#080e17a1"))
	for sign_x in [-1, 1]:
		var foot := Vector2(sign_x * 32, 94)
		draw_line(Vector2(0, 15), foot, Color("#241d1c"), 13, true)
		draw_line(Vector2(0, 15), foot, Color("#905536"), 8, true)
		draw_line(Vector2(-3, 15), foot - Vector2(3, 0), Color("#deb070"), 1.6, true)
	draw_line(Vector2(-26, 73), Vector2(26, 73), Color("#483021"), 7, true)
	draw_set_transform(center + Vector2(3, -4) * recoil * factor, 0.075 * recoil, Vector2.ONE * factor)
	draw_texture_rect(TARGET, Rect2(-64, -64, 128, 128), false, tint)
	if active and int(_hit.shield) > 0:
		var fall := _phase if int(_hit.shield_left) == 0 else 0.0
		draw_texture_rect(SHIELD, Rect2(-56, -56 + 20 * fall, 112, 124),
			false, Color(1, 1, 1, 1.0 - fall))
	if active and recoil > 0.0:
		var edge := Vector2(40, -44).lerp(Vector2(-44, 43), _phase)
		draw_line(edge, edge + Vector2(28, -29), Color(GOLD, recoil * 0.65), 2.5, true)
		for i in 5:
			var p := Vector2.from_angle(1.76 * i + 0.4) * (8.0 + _phase * 41)
			draw_line(p, p * 1.19, Color(PAPER, recoil), 1.6, true)
	draw_set_transform(Vector2.ZERO)
