extends HBoxContainer

const Company := preload("res://r02/insignia/company.gd")

var button := Button.new()
var hero_id: String
var _source: int
var _target: int
var _guard: bool


func _init(link: Dictionary, author: String, members: Array) -> void:
	hero_id = link.hero_id
	_guard = link.kind == "best_guard"
	var ids: Array[String] = []
	for member in members:
		ids.append(member.hero_id)
	var palette := Company.palette(ids)
	_source = palette[author]
	_target = palette[hero_id]
	add_theme_constant_override("separation", 10)
	var sign := Control.new()
	sign.custom_minimum_size = Vector2(64, 44)
	sign.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(sign)
	var line := Label.new()
	line.text = link.text
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_theme_font_size_override("font_size", 17)
	add_child(line)
	button.text = "Итог · %s №%s" % [link.name, hero_id]
	button.tooltip_text = "Личный итог · %s №%s" % [link.name, hero_id]
	button.clip_text = true
	button.custom_minimum_size = Vector2(188, 44)
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	add_child(button)


func _draw() -> void:
	var at := Vector2(32, size.y * 0.5)
	if _guard:
		Company.transfer(self, at, _source, _target)
		return
	# The split ring stands for a cancelled attack, never a paid block.
	Company.stamp(self, at - Vector2(21, 0), _source, 9)
	Company.stamp(self, at + Vector2(21, 0), _target, 9)
	for turn in [0.0, PI]:
		draw_arc(at, 8, turn - 1.02, turn + 1.02, 12, Color("#ffe3a3"), 2, true)
	draw_line(at + Vector2(-5, 6), at + Vector2(5, -6), Color.WHITE, 2, true)
