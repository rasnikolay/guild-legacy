extends LineEdit

const UI := preload("ui.gd")
var counter := UI.label("", "note")
var limit: int

func _init(caption: String, initial: String, maximum: int) -> void:
	theme = UI.theme_for()
	context_menu_enabled = false
	accessibility_name = caption
	limit = maximum
	custom_minimum_size.y = UI.INPUT
	var frame := theme.get_stylebox("normal","LineEdit").duplicate() as StyleBoxFlat
	frame.content_margin_left = UI.INSET
	frame.content_margin_right = UI.INSET * 2 + UI.face("text").get_string_size(
		"%d / %d" % [limit,limit], HORIZONTAL_ALIGNMENT_LEFT, -1, UI.TYPE.note.x).x
	add_theme_stylebox_override("normal", frame)
	add_child(counter)
	counter.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	counter.offset_right = -UI.INSET
	counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	counter.mouse_filter = MOUSE_FILTER_IGNORE
	text_changed.connect(_count)
	text = initial
	_count(text)

func normalized() -> String:
	return " ".join(text.split(" ",false))

func _count(_value: String) -> void:
	var count := normalized().length()
	counter.text = "%d / %d" % [count,limit]
	counter.add_theme_color_override("font_color", UI.WARN if count > limit else UI.MUTED)
