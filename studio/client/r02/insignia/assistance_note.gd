extends Control

const Assistance := preload("res://r02/receipt/assistance.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Paper := preload("res://r02/insignia/task_note.gd")

var _author := Label.new()
var _recipient := Label.new()
var _caption := Label.new()
var _mutual := false


func _init() -> void:
	custom_minimum_size = Vector2(768, 58)
	size_flags_horizontal = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	_line(_author, Rect2(8, 1, 340, 26), HORIZONTAL_ALIGNMENT_RIGHT)
	_line(_recipient, Rect2(420, 1, 340, 26), HORIZONTAL_ALIGNMENT_LEFT)
	_line(_caption, Rect2(8, 28, 752, 28), HORIZONTAL_ALIGNMENT_CENTER)
	_caption.add_theme_color_override("font_color", Paper.CHALK)
	hide()


func _line(label: Label, box: Rect2, alignment: HorizontalAlignment) -> void:
	Interface.label(label, "body")
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = alignment
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = box.position
	label.size = box.size
	add_child(label)


# Only Assistance.note can establish a link in the archived room.
# Keep both labels and the caption together even when reusing the receipt.
func present(note: Dictionary) -> bool:
	hide()
	_mutual = false
	accessibility_description = ""
	for label: Label in [_author, _recipient, _caption]:
		label.text = ""
	var kind: Variant = note.get("kind")
	if not kind is String or not Assistance.CAPTIONS.has(kind) or note.get("text") != Assistance.CAPTIONS[kind]:
		return false
	var author := Amount._credited(note, "from_id")
	var target := Amount._credited(note, "to_id")
	if author in ["", "0"] or target in ["", "0"] or author == target:
		return false
	for key in ["from_name", "to_name"]:
		var value: Variant = note.get(key)
		if not value is String or value.strip_edges().is_empty() or "\n" in value or "\r" in value:
			return false
	var left := "№%s %s" % [author, note.from_name]
	var right := "№%s %s" % [target, note.to_name]
	var font := _author.get_theme_font("font")
	var px := _author.get_theme_font_size("font_size")
	if font.get_height(px) > 26:
		return false
	for label: Label in [_author, _recipient, _caption]:
		var line: String = note.text if label == _caption else (left if label == _author else right)
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > label.size.x - 4:
			return false
	_author.text = left
	_recipient.text = right
	_caption.text = note.text
	_mutual = kind == "mutual"
	var relation := " и " if _mutual else ". Помощь для героя "
	accessibility_description = left + relation + right + ". " + note.text
	show()
	queue_redraw()
	return true


func _draw() -> void:
	draw_line(Vector2(358, 14), Vector2(410, 14), Paper.CHALK, 2.0, true)
	_tip(410, -1)
	if _mutual:
		_tip(358, 1)


func _tip(x: float, direction: float) -> void:
	var back := x + direction * 10
	draw_polyline(PackedVector2Array([Vector2(back, 8), Vector2(x, 14),
			Vector2(back, 20)]), Paper.CHALK, 2.4, true)
