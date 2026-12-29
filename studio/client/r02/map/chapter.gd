extends Control

const GuildUI := preload("res://r02/insignia/interface.gd")
const Party := preload("res://r02/map/party.gd")
const Navigator := preload("res://r02/map/navigator.gd")

var gates := preload("res://r02/insignia/gates.gd").new()
var seats: Array[Label] = []
var guide := Label.new()
var _portrait := preload("res://r02/field/knight/actor.gd").new()
var _badge := preload("res://r02/insignia/role.gd").new()
var _identity := Label.new()
var state := Label.new()
var indices: Array[int] = []
var data := {}
var _home := {}
var _shown_id := ""


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(gates)
	gates.position = Vector2(448, 86)
	add_child(_portrait)
	_portrait.tailored = true
	_portrait.scale = Vector2.ONE * 1.77
	add_child(_badge)
	_badge.size = Vector2(36, 36)
	_label(_identity, Rect2(924, 287, 294, 52))
	_identity.add_theme_color_override("font_color", Color("#ffda99"))
	_label(guide, Rect2(876, 343, 344, 86))
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(state, Rect2(577, 530, 658, 62))
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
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


func configure(briefing: Dictionary, routes: Array, home: Dictionary = {}) -> void:
	clear()
	indices = paths(briefing, routes)
	if indices.is_empty() or indices.size() > 2:
		clear()
		return
	data = briefing
	gates.present(data)
	guide.visible = indices.size() == 1
	guide.position.x = 60 if data.get("left_done", false) else 876
	if guide.visible:
		_home = home
		guide.text = data.get("summary", "Проверьте цель и выберите места в отряде.")
		guide.tooltip_text = guide.text
	show()


func clear() -> void:
	_home = {}
	_shown_id = ""
	data = {}
	indices.clear()
	gates.present({})
	_portrait.hide()
	_identity.hide()
	_badge.present(null)
	hide()


func x_for(index: int) -> int:
	return 856 if data.get("left_done", false) or indices.find(index) == 1 else 40


func _show_hero(id: String) -> void:
	if _shown_id == id:
		return
	_shown_id = id
	_portrait.hide()
	_identity.hide()
	_badge.present(null)
	if id.is_empty():
		return
	var x := guide.position.x
	var home := _home
	if not home.get("yard") is Dictionary:
		return
	var ids := []
	var figure := {}
	for row in home.yard.get("heroes", []):
		if row.hero_id in ids:
			return
		ids.append(row.hero_id)
		if row.hero_id == id:
			figure = row
	if figure.is_empty():
		return
	for hero in home.get("heroes", []):
		if hero.id != id:
			continue
		var role: Dictionary = hero.role if hero.get("role") is Dictionary else {}
		_badge.present(role.get("id"))
		_badge.position = Vector2(x, 294)
		_identity.position.x = x + (48 if _badge.visible else 0)
		_identity.text = "№%s %s · ур. %s" % [id, hero.name, hero.level]
		if not role.is_empty():
			_identity.text += "\n" + role.title
		_identity.tooltip_text = _identity.text + "\n" + str(hero.get("busy_reason", ""))
		_identity.show()
		if figure.get("free") == true:
			var palette := preload("res://r02/insignia/company.gd").palette(ids)
			_portrait.identify(palette[id], palette[id] == 1)
			_portrait.wear_snapshot(figure.get("equipment", {}))
			_portrait.position = Vector2(x + 170, 279)
			_portrait.pose("idle", 0.0, Vector2(-2, 1) if x > 448 else Vector2(2, 1))
			_portrait.show()
		return


func describe(company: Dictionary, slots: Array, stale: bool, occupied: Array) -> void:
	var names := {}
	var reasons := PackedStringArray()
	for hero in company.get("heroes", []):
		var label := "№%s %s" % [hero.id, hero.name]
		names[hero.id] = label
		if not str(hero.get("reason", "")).is_empty():
			reasons.append(label + " · " + hero.reason)
		elif hero.id in occupied:
			reasons.append(label + " · в походе")
	var lead := ""
	for i in 5:
		var id: String = slots[i] if slots.size() == 5 else ""
		var who: String = names.get(id, "№" + id) if not id.is_empty() else "—"
		if not id.is_empty() and (lead.is_empty() or id == _home.get("hero_id")):
			lead = id
		seats[i].text = Party.PLACES[i] + "\n" + who
		seats[i].tooltip_text = seats[i].text
	state.text = "Выберите героя и место" if lead.is_empty() else "Герои сражаются сами"
	if not reasons.is_empty():
		state.text = "  ·  ".join(reasons)
	if stale:
		state.text = "Походы изменились. Откройте отряд для проверки состава."
	state.tooltip_text = state.text
	if guide.visible:
		_show_hero("" if stale else lead)
