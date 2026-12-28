extends Control

const GuildUI := preload("res://r02/insignia/interface.gd")
const Party := preload("res://r02/map/party.gd")
const Navigator := preload("res://r02/map/navigator.gd")

var gates := preload("res://r02/insignia/gates.gd").new()
var seats: Array[Label] = []
var guide := Label.new()
var state := Label.new()
var indices: Array[int] = []
var data := {}


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(gates)
	gates.position = Vector2(448, 86)
	_label(guide, Rect2(876, 122, 344, 268))
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(state, Rect2(577, 530, 658, 62))
	state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color("#132932")
	state.add_theme_stylebox_override("normal", backing)
	for i in 5:
		var seat := Label.new()
		_label(seat, Rect2(40 + i * 242, 447, 232, 70))
		seat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color("#132932")
		plate.border_color = Color("#67878b")
		plate.set_border_width_all(1)
		plate.set_corner_radius_all(4)
		seat.add_theme_stylebox_override("normal", plate)
		seats.append(seat)
	clear()


func _label(node: Label, area: Rect2) -> void:
	add_child(node)
	node.position = area.position
	node.size = area.size
	node.clip_text = true
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter = MOUSE_FILTER_PASS
	GuildUI.label(node, "body")


static func paths(briefing: Dictionary, routes: Array) -> Array[int]:
	var result: Array[int] = []
	if briefing.get("stage") not in ["vaults", "pass", "promises", "eyes"]:
		return result
	for path in briefing.get("routes", []):
		var pair := Vector2i(int(path.route_id), int(path.difficulty))
		for i in routes.size():
			if routes[i].get("unlocked") == true and Navigator.pair(routes[i]) == pair and i not in result:
				result.append(i)
				break
	return result


func configure(briefing: Dictionary, routes: Array) -> void:
	clear()
	indices = paths(briefing, routes)
	if indices.is_empty() or indices.size() > 2:
		clear()
		return
	data = briefing
	gates.present(data)
	guide.visible = indices.size() == 1
	guide.position.x = 60 if data.get("left_done", false) else 876
	show()


func clear() -> void:
	data = {}
	indices.clear()
	gates.present({})
	hide()


func x_for(index: int) -> int:
	return 856 if data.get("left_done", false) or indices.find(index) == 1 else 40


func describe(company: Dictionary, slots: Array, stale: bool) -> void:
	var names := {}
	var reasons := PackedStringArray()
	for hero in company.get("heroes", []):
		names[hero.id] = hero.name
		if not str(hero.get("reason", "")).is_empty():
			reasons.append(hero.name + " · " + hero.reason)
	var empty := true
	for i in 5:
		var id: String = slots[i] if slots.size() == 5 else ""
		var who: String = names.get(id, "№" + id) if not id.is_empty() else "—"
		if not id.is_empty():
			empty = false
		seats[i].text = Party.PLACES[i] + "\n" + who
		seats[i].tooltip_text = seats[i].text
	guide.text = ("Путь пройден" if data.stage == "eyes" else "Перед походом") + "\n\nПроверьте угрозы и награду. В отряде можно выбрать места, сменить наборы и принять спутников."
	state.text = "Выберите героя и место" if empty else "Герои сражаются сами"
	if not reasons.is_empty():
		state.text = "  ·  ".join(reasons) + "\n" + state.text
	if stale:
		state.text = "Походы изменились. Откройте отряд для проверки состава."
	state.tooltip_text = state.text
	guide.tooltip_text = guide.text
