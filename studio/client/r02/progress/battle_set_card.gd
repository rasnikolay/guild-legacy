extends Button

const UI := preload("res://studio/design/ui.gd")
const Mastery := preload("res://studio/design/mastery.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Motion := preload("res://r02/progress/battle_set_motion.gd")

var skill_id := ""
var reduced_motion := false
var _motion := Motion.new()
var _mark := TextureRect.new()
var _title := UI.label("", "item")
var _kind := UI.label("", "note")
var _number := UI.label("", "number", UI.MUTED)
var _passive := false


func _init(place := 0) -> void:
	theme = UI.theme_for()
	toggle_mode = true
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_number.visible = place > 0
	_number.text = str(place)
	add_child(_mark)
	for label in [_number, _title, _kind]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(label)
	# Все состояния рисуем в одном месте, без второго перехода HoverLight.
	for state: String in UI.STATES:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	add_theme_stylebox_override("focus", UI.ring())
	mouse_entered.connect(_aim)
	mouse_exited.connect(_aim)
	focus_entered.connect(_aim)
	focus_exited.connect(_aim)
	visibility_changed.connect(_aim.bind(true))


func _ready() -> void:
	_aim(true)


func _aim(reset := false) -> void:
	var active := is_visible_in_tree() and not disabled
	var hot := active and (is_hovered() or (has_focus() and not button_pressed))
	_motion.aim(button_pressed, hot, reset or reduced_motion or not active)
	set_process(_motion.moving())
	queue_redraw()


func changed_place() -> void:
	if reduced_motion or disabled or not is_visible_in_tree(): return
	_motion.changed_place(skill_id.is_empty())
	set_process(true)


func _process(delta: float) -> void:
	_motion.advance(delta)
	if not _motion.moving():
		set_process(false)
	queue_redraw()


func present(skill: Dictionary, selected: bool, reset := false) -> void:
	skill_id = skill.get("id", "")
	Marks.show_in(_mark, skill_id)
	_title.text = skill.get("title", "Свободно")
	_passive = skill.get("passive", false)
	_kind.visible = not skill.is_empty()
	_kind.text = "Пассивный" if _passive else "Активный"
	_kind.add_theme_color_override("font_color", UI.GOOD if _passive else UI.GOLD)
	accessibility_name = ("Место %s. " % _number.text if _number.visible else "") + _title.text
	accessibility_description = ""
	if not skill.is_empty():
		accessibility_name += ". " + _kind.text
		accessibility_description = skill.get("school", "") + "\n" + skill.condition + "\n" + skill.effect
	select(selected, reset)


func select(selected: bool, reset := false) -> void:
	set_pressed_no_signal(selected)
	_title.add_theme_color_override("font_color", UI.FOCUS if selected else UI.TITLE)
	_aim(reset)


func arrange(rect: Rect2, zoom: float) -> void:
	position = rect.position
	size = rect.size
	var w := size.x
	var h := size.y
	var px := roundi(19 * zoom)
	Mastery.fit(_number, Rect2(6, 4, 26, 26), roundi(15 * zoom))
	if h < 100:
		# В двух рядах название занимает всю ширину, в том числе у длинных слов.
		_mark.position = Vector2(w / 2 - 69, 4)
		_mark.size = Vector2(40, 40)
		Mastery.fit(_kind, Rect2(w / 2 - 28, 8, 102, 30), roundi(14 * zoom))
		Mastery.fit(_title, Rect2(4, 44, w - 8, h - 48), px)
	else:
		var side := h - 66
		_mark.position = Vector2((w - side) / 2, 5)
		_mark.size = Vector2.ONE * side
		var top := h - 60 if _kind.visible else h - 49
		Mastery.fit(_title, Rect2(5, top, w - 10, 30), px)
		Mastery.fit(_kind, Rect2(5, h - 29, w - 10, 24), roundi(15 * zoom))
	var width := _title.get_theme_font("font").get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT,
			-1, _title.get_theme_font_size("font_size")).x
	tooltip_text = _title.text if width > _title.size.x else ""
	queue_redraw()


func _draw() -> void:
	_motion.paint(self, _number.visible)
	var chosen := _motion.weight()
	if skill_id.is_empty():
		var center := Vector2(size.x / 2, 38)
		var ink := UI.MUTED.lerp(UI.GOLD, chosen)
		draw_arc(center, 20, 0, TAU, 48, Color(ink, 0.48), 1.0, true)
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			draw_line(center - axis * 10, center + axis * 10, ink, 2, true)
	elif _mark.texture == null:
		var center := _mark.get_rect().get_center()
		var r := _mark.size.x * 0.4
		var ink := UI.GOOD if _passive else UI.GOLD
		draw_arc(center, r, 0, TAU, 48, ink, 1.5, true)
		draw_colored_polygon(PackedVector2Array([center + Vector2.UP * r * 0.8, center + Vector2.RIGHT * r * 0.48,
				center + Vector2.DOWN * r * 0.8, center + Vector2.LEFT * r * 0.48]), ink)
	if chosen > 0.0 and size.y >= 100:
		var at := Vector2(size.x - 15, 15)
		draw_colored_polygon(PackedVector2Array([at + Vector2.UP * 5, at + Vector2.RIGHT * 4,
				at + Vector2.DOWN * 5, at + Vector2.LEFT * 4]), Color(UI.GOLD, chosen))
