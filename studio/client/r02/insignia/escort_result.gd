extends HBoxContainer

const Art := preload("res://r02/gear/art.gd")
const Amount := preload("res://r02/insignia/goal_strip.gd")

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
	if view.get("order") != "escort" or view.get("won") != true or view.get("secured") != true:
		return false
	var home: Variant = view.get("receipt_home")
	if not home is Dictionary:
		return false
	for field in ["campaign_id", "revision"]:
		if not home.get(field) is String or home[field].is_empty():
			return false
	if Amount._amount(view, "route_id") != 7 or Amount._amount(view, "difficulty") != 0 or Amount._amount(view, "grant_version") != 4:
		return false
	# Only the detailed receipt retains the issue number after dismantling.
	if Amount._credited(view, "find_id") in ["", "0"]:
		return false
	if not view.get("escort_failed") is bool or view.get("bonus_pending") != false:
		return false
	var failed: bool = view.escort_failed
	if view.get("alloy") != ("0" if failed else "1"):
		return false
	var run := Amount._credited(view, "run_id")
	var attempt := Amount._credited(view, "attempt_id")
	var hero := Amount._credited(view, "protected_hero_id")
	if run in ["", "0"] or attempt in ["", "0"] or hero in ["", "0"] or view.get("assignment_id") != run:
		return false
	var slots: Variant = view.get("slots")
	var members: Variant = view.get("members")
	if not slots is Array or slots.size() != 5 or not members is Array or slots.count(hero) != 1:
		return false
	var index := 0
	var who := ""
	for id: Variant in slots:
		if id == "":
			continue
		if not id is String or index >= members.size() or slots.count(id) != 1:
			return false
		var member: Variant = members[index]
		if not member is Dictionary or member.get("hero_id") != id:
			return false
		if id == hero and member.get("name") is String:
			who = member.name.strip_edges()
		index += 1
	if index != members.size() or who.is_empty() or "\n" in who or "\r" in who:
		return false
	_icon.texture = Art.material("escort_failed" if failed else "escort")
	_who.text = "Охрана · №%s %s" % [hero, who]
	_outcome.text = "Условие не выполнено" if failed else "Условие выполнено"
	accessibility_description = _who.text + ". " + _outcome.text
	show()
	return true
