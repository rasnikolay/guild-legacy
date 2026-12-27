extends VBoxContainer

const WASH := preload("res://journal/wash.svg")
const INK := Color("292721")
const RUST := Color("783721")


func populate(entry: Dictionary, serif: Font, caps: Font) -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 20)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	add_child(top)
	var intro := VBoxContainer.new()
	intro.size_flags_horizontal = SIZE_EXPAND_FILL
	intro.add_theme_constant_override("separation", 14)
	top.add_child(intro)
	intro.add_child(_text(entry.title, 36, INK, serif))
	intro.add_child(_rule())
	if not entry.body.is_empty():
		intro.add_child(_text(entry.body, 19, INK))
	if entry.portrait != null:
		top.add_child(_illustration(entry.portrait))
	_section("НАБЛЮДЕНИЯ", entry.observations, caps)
	_section("ИСТОЧНИКИ", entry.sources, caps)


func _illustration(texture: Texture2D) -> TextureRect:
	var wash := TextureRect.new()
	wash.texture = WASH
	wash.custom_minimum_size = Vector2(248, 238)
	wash.size_flags_vertical = SIZE_SHRINK_BEGIN
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.mouse_filter = MOUSE_FILTER_IGNORE
	var portrait := TextureRect.new()
	portrait.texture = texture
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = MOUSE_FILTER_IGNORE
	wash.add_child(portrait)
	portrait.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 15)
	return wash


func _section(caption: String, lines: Array[String], caps: Font) -> void:
	if lines.is_empty():
		return
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 9)
	add_child(section)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 15)
	section.add_child(heading)
	var label := _text(caption, 17, RUST, caps)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.size_flags_horizontal = SIZE_SHRINK_BEGIN
	heading.add_child(label)
	heading.add_child(_rule())
	for line in lines:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		section.add_child(row)
		var inset := Control.new()
		inset.custom_minimum_size.x = 13
		row.add_child(inset)
		var mark := ColorRect.new()
		mark.color = RUST
		mark.position = Vector2(7, 9)
		mark.size = Vector2(6, 6)
		mark.rotation = PI * 0.25
		inset.add_child(mark)
		row.add_child(_text(line, 18, INK))


func _text(value: String, points: int, tint: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_constant_override("line_spacing", 4)
	if font != null:
		label.add_theme_font_override("font", font)
	return label


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.size_flags_horizontal = SIZE_EXPAND_FILL
	rule.size_flags_vertical = SIZE_SHRINK_CENTER
	rule.custom_minimum_size.y = 1
	rule.color = Color("80533886")
	rule.mouse_filter = MOUSE_FILTER_IGNORE
	return rule
