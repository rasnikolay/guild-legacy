extends Button

# Одна цель для всей строки. Текст и знак не перехватывают мышь.
const UI := preload("ui.gd")
var compact := false
var status := UI.label("", "key", UI.GOOD)
var description := UI.paragraph("", "text")
var title := UI.label("", "item")
var stack := UI.column(UI.STEP)

func _init(caption: String, detail: String, icon_texture: Texture2D, small := false) -> void:
	theme = UI.theme_for()
	compact = small
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	accessibility_name = caption
	accessibility_description = detail
	var row := UI.row(UI.GAP)
	var icon := TextureRect.new()
	icon.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.texture = icon_texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2.ONE * UI.HIT
	row.add_child(icon)
	stack.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(stack)
	var first := UI.row()
	stack.add_child(first)
	first.add_child(title)
	title.text = caption
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	first.add_child(status)
	description.text = detail
	if small:
		stack.add_theme_constant_override("separation", 0)
		title.theme = UI.theme_for(true)
		description.custom_minimum_size.y = UI.TYPE.note.y
		description.theme_type_variation = "GuildNote"
		description.add_theme_color_override("font_color", UI.MUTED)
	stack.add_child(description)
	var pad := UI.inset(row, UI.STEP if small else UI.INSET)
	add_child(pad)
	pad.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for child in find_children("*","Control",true,false):
		child.mouse_filter = MOUSE_FILTER_IGNORE
	pad.mouse_filter = MOUSE_FILTER_IGNORE
	pad.minimum_size_changed.connect(_measure)
	_measure()
	choose(false)

func _measure() -> void:
	custom_minimum_size = get_child(0).get_combined_minimum_size()

func choose(active: bool, prompt := "") -> void:
	theme_type_variation = "GuildSelected" if active else "GuildPlain"
	status.text = "Выбран" if active else prompt
	status.visible = not compact and not status.text.is_empty()
	if compact:
		description.text = ("✓  " if active else "") + accessibility_description
	status.add_theme_color_override("font_color", UI.GOOD if active else UI.GOLD)
	accessibility_name = (title.text + " " + status.text).strip_edges()
	if not active and not prompt.is_empty():
		add_theme_stylebox_override("normal", UI.box(UI.FIELD, UI.RULE))
	else:
		remove_theme_stylebox_override("normal")
