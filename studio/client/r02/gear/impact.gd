extends ColorRect

const ItemUI := preload("res://r02/gear/item_ui.gd")

signal cancelled()
signal accepted()

var _cancel := Button.new()
var _confirm := Button.new()
var _details := RichTextLabel.new()


static func side(impact: Dictionary, after: bool) -> String:
	var lines := PackedStringArray()
	for item in impact.get("items", []):
		var owner: String = item.owner_after if after else item.owner_before
		var sets: Array = item.sets_after if after else item.sets_before
		lines.append("%s · %s" % [ItemUI.numbered_title(item), owner])
		lines.append("В наборах · " + ("нет" if sets.is_empty() else ", ".join(sets)))
	return "\n".join(lines)


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	add_child(_details)
	_details.position = Vector2(70, 38)
	_details.size = Vector2(1140, 536)
	_details.focus_mode = FOCUS_ALL
	_details.add_theme_font_size_override("normal_font_size", 20)
	for button in [_cancel, _confirm]:
		add_child(button)
		button.size = Vector2(540, 56)
	_cancel.text = "Отмена    Esc"
	_cancel.position = Vector2(70, 608)
	_cancel.pressed.connect(cancelled.emit)
	_confirm.text = "Подтвердить замену в наборе"
	_confirm.position = Vector2(670, 608)
	_confirm.pressed.connect(accepted.emit)
	hide()


func open(target: Dictionary) -> void:
	var change: Dictionary = target.impact
	_details.text = "%s · набор %d «%s» · новая вещь №%s\n%s → %s\n\nСейчас\n%s\n\nПосле замены\n%s\n\nЧтобы надеть вещи, примените набор отдельно." % [
		target.hero, int(target.preset) + 1, target.set_name, target.id, target.before, target.after,
		side(change, false), side(change, true)]
	show()
	_details.scroll_to_line(0)
	_cancel.grab_focus()
