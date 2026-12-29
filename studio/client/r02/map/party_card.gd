extends Control

const Interface := preload("res://r02/insignia/interface.gd")
const Badge := preload("res://r02/insignia/role.gd")
var _picture := preload("res://r02/progress/portrait.gd").new(true)
var _crest := preload("res://r02/insignia/company.gd").new()
var _badge := Badge.new()
var _name := Label.new()
var _role := Label.new()
var _place := Label.new()
var _level := Label.new()
var benefit := ""


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_picture)
	_picture.position = Vector2(8, 10)
	_picture.scale = Vector2.ONE * minf(160.0 / 340.0, 140.0 / 292.0)
	add_child(_crest)
	_crest.position = Vector2(40, 32)
	_crest.scale = Vector2.ONE * 3
	add_child(_badge)
	_badge.position = Vector2(174, 66)
	_badge.size = Vector2(38, 38)
	_line(_name, 174, 13, "title")
	_name.add_theme_font_size_override("font_size", 21)
	_line(_level, 174, 39, "note")
	_line(_role, 218, 68, "body")
	_line(_place, 174, 110, "body")
	_place.add_theme_color_override("font_color", Color("ffda95"))


func _line(label: Label, x: int, y: int, style: String) -> void:
	add_child(label)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.position = Vector2(x, y)
	label.size = Vector2(380 - x, 34)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Interface.label(label, style)


func present(person: Dictionary, place: String, ids: Array, home: Dictionary) -> String:
	benefit = ""
	_picture.present({}, "")
	_badge.present(null)
	_role.text = ""
	_level.text = ""
	_name.text = "№%s  %s" % [person.id, person.name]
	_place.text = place
	if person.has("items"):
		_level.text = "Уровень %s" % person.level
		_picture.present(home, person.id)
		for hero in home.get("heroes", []):
			if hero.get("id") != person.id or not hero.get("role") is Dictionary:
				continue
			var role: Dictionary = hero.role
			if Badge.ROLES.has(role.get("id")) and role.get("title") == Badge.ROLES[role.id]:
				_badge.present(role.id)
				_role.text = role.title
				benefit = role.get("effect", "")
			break
	_crest.visible = not _picture.visible
	if _crest.visible:
		_crest.present_portrait(person.id, ids)
	var lines := PackedStringArray([_name.text, place])
	for line in [_level.text, _role.text, benefit, person.get("active_set_name", "")]:
		if not line.is_empty():
			lines.append(line)
	return " · ".join(lines)
