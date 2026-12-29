extends HBoxContainer

const Art := preload("res://r02/gear/art.gd")
const Escort := preload("res://r02/receipt/escort.gd")

var _icon := TextureRect.new()
var _who := Label.new()
var _outcome := Label.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	add_theme_constant_override("separation", 12)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(26, 26)
	_who.size_flags_horizontal = SIZE_EXPAND_FILL
	_who.clip_text = true
	_who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for node: Control in [_icon, _who, _outcome]:
		node.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(node)
	hide()


# In the archived receipt won comes from end.reward. The item need not
# still be in the bag. No current roster or next order is consulted.
func present(view: Dictionary) -> bool:
	hide()
	_icon.texture = null
	_who.text = ""
	_outcome.text = ""
	accessibility_description = ""
	var who := Escort.protected_name(view)
	if who.is_empty():
		return false
	var failed: bool = view.escort_failed
	_icon.texture = Art.material("escort_failed" if failed else "escort")
	_who.text = "Охрана · №%s %s" % [view.protected_hero_id, who]
	_outcome.text = "Условие не выполнено" if failed else "Условие выполнено"
	accessibility_description = _who.text + ". " + _outcome.text
	show()
	return true
