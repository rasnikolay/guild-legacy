extends Control

const Company := preload("res://r02/insignia/company.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Income := preload("res://r02/receipt/income.gd")
const GoalStrip := preload("res://r02/insignia/goal_strip.gd")

var _style := -1
var _lines: Array[Label] = []


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	for i in 3:
		var line := Label.new()
		Interface.label(line, "title" if i == 0 else "body")
		line.add_theme_font_size_override("font_size", 21 if i == 0 else 19)
		line.position = Vector2(114, 9 + i * 38)
		line.size = Vector2(616, 36)
		line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.clip_text = true
		line.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(line)
		_lines.append(line)
	hide()


func present(home: Dictionary, goal: Dictionary, focus: Dictionary) -> void:
	hide()
	_style = -1
	accessibility_description = ""
	for line in _lines:
		line.text = ""
	var id: Variant = home.get("id")
	var owner: Variant = goal.get("hero_id")
	var skill: String = Income.GOAL_SKILL.get(goal.get("id"), "")
	if (not id is String or id.is_empty() or not owner is String or owner.is_empty()
			or owner == id or skill not in ["sweep", "cover"]):
		return
	_style = Company.crest(id)
	if home.has("party_ids"):
		var ids: Variant = home.party_ids
		if (not ids is Array or ids.size() != 3 or ids.count(id) != 1 or ids.count(owner) != 1
				or ids.any(func(value): return not value is String or value.is_empty() or ids.count(value) != 1)):
			return
		_style = Company.palette(ids)[id]
	var hero_name: String = home.name.strip_edges() if home.get("name") is String else ""
	_lines[0].text = "Дома без опыта за поход · №%s %s" % [id, hero_name]
	var personal := "В паре · №%s · %s" % [owner, Income.SKILLS[skill]]
	var left := GoalStrip._amount(goal, "missing_uses")
	if left > 0:
		personal += " · не хватает зачётов · %d" % left
	_lines[1].text = personal
	_lines[2].text = _guild(focus)
	accessibility_description = "\n".join([_lines[0].text, personal, _lines[2].text]).strip_edges()
	queue_redraw()
	show()


static func _guild(focus: Dictionary) -> String:
	if (not focus.get("id") is String or focus.id.is_empty() or focus.get("selected") == true
			or not focus.get("title") is String or focus.title.strip_edges().is_empty()):
		return ""
	var title: String = focus.title.strip_edges()
	var gold := GoalStrip._amount(focus.get("missing"), "gold")
	var metal := GoalStrip._amount(focus.get("missing"), "metal")
	if focus.get("funded") == true and gold == 0 and metal == 0:
		return "Гильдия · средств хватает · " + title
	if focus.get("funded") == false and gold >= 0 and metal >= 0 and (gold > 0 or metal > 0):
		var costs := PackedStringArray()
		if gold > 0:
			costs.append("%d золота" % gold)
		if metal > 0:
			costs.append("%d металла" % metal)
		return "Гильдия · не хватает %s · %s" % [" и ".join(costs), title]
	return "Гильдия · " + title


func _draw() -> void:
	if _style < 0:
		return
	draw_rect(Rect2(0, 0, 744, 130), Color("#10242d"))
	Company.portrait(self, Vector2(54, 65), _style, 42)
	draw_line(Vector2(114, 48), Vector2(730, 48), Color("#527077"), 1.0)
