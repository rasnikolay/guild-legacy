extends Control

# Узел только показывает снимок. Ключи и подтверждение остаются у экрана.
signal inspected(id: String)
signal requested(id: String)

const Interface := preload("res://r02/insignia/interface.gd")
const Personal := preload("res://r02/progress/personal.gd")
const SEAL := preload("res://r02/insignia/guild_drill.svg")
const MOVE := preload("res://r02/insignia/sweep.svg")
const GOLD := Color("f5c780")
const JADE := Color("8ee2cb")
const INK := Color("0a1922")
var guild := Button.new()
var mastery := Button.new()
var result := Button.new()
var _paid := false
var _ready_move := false
var _open := {}
var _status: Label
var _uses: Label
var _level: Label
var _state: Label
var _context: Label
var _values: Array[Label] = []


func _init() -> void:
	size = Vector2(704,390)
	mouse_filter = MOUSE_FILTER_IGNORE
	_node(guild, Rect2(12,40,284,116), "guild_drill")
	_node(mastery, Rect2(12,222,284,116), "sweep")
	_node(result, Rect2(374,40,318,298), "assault")
	_caption(guild, Rect2(84,19,194,32), "Учения гильдии", 20)
	_status = _caption(guild, Rect2(84,55,194,42), "", 17)
	_uses = _caption(mastery, Rect2(84,19,194,32), "", 20)
	_level = _caption(mastery, Rect2(84,55,194,42), "", 17)
	_caption(result, Rect2(12,10,294,34), "Натиск", 26)
	_state = _caption(result, Rect2(8,44,302,26), "", 17)
	for i in 2:
		_values.append(_caption(result, Rect2(10+150*i,164,148,34), "", 22))
	_context = _caption(result, Rect2(8,198,302,92), "", 16)
	hide()


func _ready() -> void:
	guild.focus_neighbor_bottom = guild.get_path_to(mastery)
	mastery.focus_neighbor_top = mastery.get_path_to(guild)
	for node: Button in [guild,mastery]:
		node.focus_neighbor_right = node.get_path_to(result)
	result.focus_neighbor_left = result.get_path_to(guild)


func _node(node: Button, box: Rect2, id: String) -> void:
	add_child(node)
	node.position = box.position
	node.size = box.size
	Interface.button(node,"secondary")
	node.focus_entered.connect(_inspect.bind(node,id))
	node.mouse_entered.connect(_inspect.bind(node,id))
	node.pressed.connect(_press.bind(id))
	node.draw.connect(_face.bind(node))


func _inspect(node: Button, id: String) -> void:
	if not is_visible_in_tree() or node.disabled:
		return
	if node != result and node.has_focus():
		result.focus_neighbor_left = result.get_path_to(node)
	inspected.emit(id)


func _press(id: String) -> void:
	if is_visible_in_tree() and _open.has(id):
		requested.emit(id)


func _caption(node: Button, box: Rect2, caption: String, px: int) -> Label:
	var label := Label.new()
	Interface.label(label,"title" if px >= 20 else "body")
	label.add_theme_font_size_override("font_size",px)
	label.position = box.position
	label.size = box.size
	label.clip_text = true
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	node.add_child(label)
	return label


func present(view: Dictionary) -> void:
	_open.clear()
	_paid = false
	_ready_move = false
	for label: Label in [_status,_uses,_level,_state,_context,_values[0],_values[1]]:
		label.text = ""
	for node: Button in [guild,mastery,result]:
		node.accessibility_name = ""
		node.tooltip_text = ""
		node.queue_redraw()
	queue_redraw()
	var id: Variant = view.get("hero_id")
	var skills: Variant = view.get("skills")
	visible = id is String and not id.is_empty() and skills is Dictionary and skills.get("actions") is Array
	if not visible:
		return
	var actions := {}
	for row in skills.actions:
		if not row is Dictionary or row.get("id") not in ["guild_drill","assault"]:
			continue
		if actions.has(row.id):
			hide()
			return
		actions[row.id] = row
	_paid = skills.get("guild_drill") == true
	var selected: bool = skills.get("branch") == "assault"
	var sweep: bool = skills.get("secondary") == "sweep"
	var branch: Dictionary = actions.get("assault",{})
	for key: String in actions:
		var action: Dictionary = actions[key]
		if action.get("available") != true or action.get("selected") != false or action.get("reason") != "":
			continue
		if not action.get("key") is String or action.key.is_empty():
			continue
		if (key == "guild_drill" and skills.get("guild_drill") == false) or (key == "assault" and _paid and not selected):
			_open[key] = true
	_status.text = "Открыты" if _paid else ("Для всей гильдии" if skills.get("guild_drill") == false else "—")
	_progress(view.get("path"), id, skills.get("mastery"))
	_state.text = "Выбрано" if selected else ("Бесплатная смена" if _open.has("assault") else "Усиление второго удара")
	_effect(branch.get("sweep_pair") if sweep and not selected and branch.get("selected") == false else null, sweep)
	guild.tooltip_text = actions.get("guild_drill",{}).get("reason","")
	result.tooltip_text = branch.get("reason","")
	guild.accessibility_name = "Учения гильдии · " + _status.text
	mastery.accessibility_name = _uses.text + " · " + _level.text
	result.accessibility_name = "Натиск · " + _state.text + " " + _values[0].text + " " + _values[1].text + " " + _context.text


func _progress(root: Variant, id: String, stats: Variant) -> void:
	var uses: Variant = stats.get("sweep") if stats is Dictionary else null
	_uses.text = "Размах"
	if not uses is String or not uses.is_valid_int() or int(uses) < 0:
		return
	_uses.text += " " + uses
	if not root is Dictionary or root.get("hero_id") != id or not root.has("id"):
		return
	var path := Personal.choose(root,"assault")
	if path.id != "assault" or path.get("uses") != int(uses) or not path.has("level"):
		return
	for mark in path.get("milestones",[]):
		if mark.get("id") != "assault" or not mark.has_all(["uses","level","missing_level","missing_uses"]):
			continue
		_uses.text += "/%d" % mark.uses
		_level.text = "Уровень %d / %d" % [path.level,mark.level]
		_ready_move = mark.missing_level == 0 and mark.missing_uses == 0
		return


func _effect(pair: Variant, sweep: bool) -> void:
	_context.text = "Размах по двум целям\nПротив одной не срабатывает"
	if not sweep:
		_context.text = "Нужен Размах\nПриём выбирается отдельно"
		return
	if not pair is Dictionary:
		return
	for key in ["before","after"]:
		if not pair.get(key) is Array or pair[key].size() != 2:
			return
		for n in pair[key]:
			if not (n is int or n is float) or not is_finite(n) or n < 0 or int(n) != n:
				return
	for i in 2:
		_values[i].text = "%d → %d" % [pair.before[i],pair.after[i]]
		_values[i].add_theme_color_override("font_color", GOLD if pair.before[i] != pair.after[i] else Interface.IVORY)
	_context.text = "Урон без щитов, если хватает\nздоровья у обеих целей.\nПо одной Размах не срабатывает."


func _draw() -> void:
	for i in 2:
		var lit := _paid if i == 0 else _ready_move
		var thread := JADE if lit else GOLD
		var start := Vector2(297,98 + 182*i)
		var elbow := Vector2(336,136 + 106*i)
		var knot := Vector2(336,189)
		var line := PackedVector2Array([start,Vector2(314,start.y),elbow,knot])
		draw_polyline(line,INK,9,true)
		draw_polyline(line,Color(thread,0.44),5,true)
		for j in 3:
			draw_dashed_line(line[j],line[j+1],thread,2.4,5,true)
		draw_circle(elbow,10,INK)
		draw_arc(elbow,9,0,TAU,24,thread,2,true)
		if lit:
			draw_polyline(PackedVector2Array([elbow+Vector2(-5,0),elbow+Vector2(-1,4),
				elbow+Vector2(5,-4)]),thread,2.5,true)
	draw_line(Vector2(336,189),Vector2(373,189),INK,8,true)
	draw_dashed_line(Vector2(336,189),Vector2(373,189),GOLD,3,5,true)
	var gem := PackedVector2Array([Vector2(336,176),Vector2(347,189),Vector2(336,202),
		Vector2(325,189),Vector2(336,176)])
	draw_colored_polygon(gem.slice(0,4),JADE if _ready_move and _paid else INK)
	draw_polyline(gem,GOLD,2,true)


func _face(node: Button) -> void:
	var rim := Interface.FOCUS if node.has_focus() else GOLD
	node.draw_dashed_line(Vector2(12,9),Vector2(node.size.x-12,9),Color(rim,0.56),1.2,5,true)
	if node != result:
		node.draw_texture_rect(SEAL if node == guild else MOVE,Rect2(10,22,72,72),false)
		return
	# Две деревянные мишени с раздельными центрами и закреплёнными ножками.
	for x in [84,234]:
		var hub := Vector2(x,116)
		for side in [-1,1]:
			node.draw_line(hub,hub+Vector2(23*side,46),INK,9,true)
			node.draw_line(hub,hub+Vector2(23*side,46),Color("bf8653"),4,true)
		node.draw_circle(hub,42,INK,true,-1,true)
		node.draw_circle(hub,39,Color("9d593c"),true,-1,true)
		for offset in [-21,-7,7,21]:
			var span := sqrt(38.0*38.0-offset*offset)
			node.draw_line(hub+Vector2(offset,-span),hub+Vector2(offset,span),Color("663c2d"),2,true)
		for radius in [37,24,12]:
			node.draw_arc(hub,radius,0,TAU,48,Color("f7cd8b"),3.0,true)
		node.draw_circle(hub,7,Interface.IVORY,true,-1,true)
		node.draw_arc(hub,40,PI,PI*1.7,24,Color("fff0ba"),2,true)
