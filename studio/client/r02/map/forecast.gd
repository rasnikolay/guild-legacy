extends ColorRect

const GuildUI := preload("res://r02/insignia/interface.gd")
signal dismissed()

var back := Button.new()
var body := RichTextLabel.new()
var title := Label.new()


func _ready() -> void:
	color = Color("#07121cf8")
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for node: Control in [back, body, title]:
		add_child(node)
	back.position = Vector2(158, 56)
	back.size = Vector2(48, 44)
	back.tooltip_text = "К карте · Esc"
	GuildUI.button(back, "back")
	back.pressed.connect(close)
	title.position = Vector2(230, 56)
	title.size = Vector2(890, 44)
	title.clip_text = true
	title.mouse_filter = MOUSE_FILTER_PASS
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	GuildUI.label(title, "title")
	body.position = Vector2(158, 132)
	body.size = Vector2(964, 524)
	body.focus_mode = FOCUS_ALL
	body.add_theme_constant_override("line_separation", 5)
	body.add_theme_font_size_override("normal_font_size", 19)
	hide()


func open(route: Dictionary, goal: String, reward: String, danger: String) -> void:
	title.text = route.title + " · перед отправкой"
	title.tooltip_text = title.text
	body.clear()
	for pair in [["Цель", goal], ["За победу", reward], ["Оценка риска", danger]]:
		if pair[1].is_empty():
			continue
		body.push_color(Color("#ffda99"))
		body.add_text(pair[0] + "\n")
		body.pop()
		body.add_text(pair[1] + "\n\n")
	body.add_text("Герои действуют сами. Прогноз не гарантирует победу.")
	body.scroll_to_line(0)
	show()
	preload("res://studio/navigation.gd").link([[back], [body]])
	back.grab_focus()


func close() -> void:
	hide()
	dismissed.emit()
