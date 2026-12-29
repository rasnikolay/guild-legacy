extends RefCounted

const SLOTS := ["Оружие", "Нагрудник", "Перчатки", "Сапоги", "Шлем", "Пояс", "Плащ",
	"Амулет", "Вторая рука", "Наручи", "Наплечники", "Брошь", "Кольцо I", "Кольцо II", "Печать", "Реликвия"]
const Design := preload("res://studio/design/ui.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")


static func back(node: Button, caption: String) -> void:
	node.tooltip_text = caption
	node.accessibility_name = caption
	if node.get_meta("guild_role", "") != "back":
		GuildUI.button(node, "back")


static func number(item: Dictionary) -> String:
	var id: String = item.get("id", "")
	return "" if id.is_empty() else "№" + id


static func title(item: Dictionary) -> String:
	return (number(item) + "  " + item.get("name", "") + "  " + item.get("rank", "")).strip_edges()


# В актуальной подписи номер уже есть перед свойствами. В короткой его может не быть.
static func numbered_title(item: Dictionary) -> String:
	var marker := number(item)
	var caption: String = item.title
	if marker.is_empty() or marker in caption.split(" "):
		return caption
	return marker + " · " + caption


class Action extends Button:
	func _make_custom_tooltip(for_text: String) -> Object:
		if for_text.length() < 45: return null
		return hint(for_text,get_viewport_rect().size.x)


	static func hint(for_text: String, viewport_width: float) -> Label:
		var hint := Label.new()
		hint.mouse_filter = MOUSE_FILTER_IGNORE
		hint.add_theme_font_size_override("font_size",17)
		var font := hint.get_theme_font("font")
		var wide := font.get_string_size(for_text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x > 4 * 340
		hint.custom_minimum_size.x = minf(520.0 if wide else 340.0,viewport_width - 48.0)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Встроенное окно подсказки может оказаться ниже края Viewport.
		# Для чтения целиком сохраняем полное имя в доступном описании.
		hint.max_lines_visible = 6
		hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hint.text = for_text
		# Внешние поля и скругления задаёт общий TooltipPanel.
		hint.add_theme_constant_override("line_spacing",3)
		return hint


static func style(button: Button, kind: String) -> void:
	if button.get_meta("gear_style","") == kind: return
	button.set_meta("gear_style",kind)
	Design.apply_button(button,kind)
	for state in Design.STATES + ["focus"]:
		var original := button.get_theme_stylebox(state)
		if not original is StyleBoxFlat: continue
		var frame := original.duplicate() as StyleBoxFlat
		frame.corner_radius_top_left = 14
		frame.corner_radius_bottom_right = 14
		if button.expand_icon and state != "focus":
			frame.content_margin_left = 9
			frame.content_margin_right = 9
		button.add_theme_stylebox_override(state,frame)
