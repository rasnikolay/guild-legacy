extends ColorRect

signal inspected(index: int)
signal picked(index: int)
signal task_chosen(indices: Array, items: Array, side: int)
signal dismissed()
signal edit_requested(pair: Vector2i, comparing: bool)

const Interface := preload("res://r02/insignia/interface.gd")
const Sources := preload("res://r02/map/loot_sources.gd")
const Navigator := preload("res://r02/map/navigator.gd")
var terrain := preload("res://r02/insignia/terrain.gd").new()
var back := Button.new()
var choose := Button.new()
const TaskCompare := preload("res://r02/map/task_compare.gd")
var tasks := TaskCompare.new()
var compare := Button.new()
var _steps: Array[Button] = []
var _pins: Array[Button] = []
var _routes: Array
var _edges: Array
var _places: Array
var _indices: Array[int]
var _selected := 0
var _heading := Label.new()
const Atlas := preload("res://r02/landscapes/atlas.gd")
var _scene := TextureRect.new()
var _objective := Label.new()
var _facts := RichTextLabel.new()
var _caption := Label.new()
const Ledger := preload("res://r02/insignia/ledger.gd")
var _strip := preload("res://r02/insignia/goal_strip.gd").new()
var _context := {}
var _hint := Label.new()
var _note := preload("res://r02/insignia/task_note.gd").new()
const Briefing := preload("res://studio/briefing.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var edit := Button.new()
var metal := Button.new()
var _portraits: Array[Portrait] = []
var _names: Array[Label] = []
var _history: Array[HBoxContainer] = []
var _empty := Label.new()
var _outcomes: Array[Label] = []
var _participants: Array[Dictionary] = []
var _per_level := 0

const GOLD := Color("ffdb8d")
const GREEN := Color("a8e7cb")
const COPPER := Color("ffc29a")


func _draw() -> void:
	# Общая рама листа и полей, координаты те же, что у кнопок на карте.
	draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(1280,0),Vector2(1280,720),Vector2(0,720)]),
		PackedColorArray([Color("223942"),Color("10222f"),Color("08151f"),Color("122832")]))
	draw_rect(Rect2(28,74,816,424),Color("0a1822"))
	draw_rect(Rect2(28,74,816,424),Color("8b8767"),false,1)
	draw_rect(Rect2(856,195,384,303),Color("07141edc"))
	for x in [28,844]:
		for y in [74,498]:
			var at := Vector2(x,y)
			var dx := 1 if x == 28 else -1
			var dy := 1 if y == 74 else -1
			draw_polyline(PackedVector2Array([at+Vector2(32*dx,0),at,at+Vector2(0,32*dy)]),GOLD,2,true)
			draw_circle(at+Vector2(6*dx,6*dy),2,GOLD)
	var divider := 618 if _outcomes.any(func(line): return line.visible) else 598
	draw_line(Vector2(40,divider),Vector2(1240,divider),Color("657672"))
	draw_line(Vector2(40,divider),Vector2(212,divider),GOLD,2)



func _ready() -> void:
	color = Color("0b1c25")
	size = Vector2(1280,720)
	_put(terrain, Rect2(40,86,792,400))
	_put(back, Rect2(40,24,48,44))
	back.tooltip_text = "К выбору похода · Esc"
	Interface.button(back,"back")
	back.pressed.connect(cancel)
	_put(_heading,Rect2(112,20,772,52))
	Interface.label(_heading,"title")
	_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_heading.clip_text = true
	_heading.mouse_filter = MOUSE_FILTER_PASS
	_scene.mouse_filter = MOUSE_FILTER_IGNORE
	_scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_put(_scene,Rect2(704,20,120,52))
	_scene.hide()
	_put(_caption,Rect2(884,20,356,52))
	Interface.label(_caption,"note")
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_caption.text = "Стрелки · выбор      Tab · разделы"
	for level in [1,2]:
		var button := Button.new()
		_put(button, Rect2(856,86 + 56*(level-1),384,48))
		Interface.button(button,"secondary")
		button.clip_text = true
		button.pressed.connect(_cycle.bind(level))
		_steps.append(button)
	_put(_objective, Rect2(856, 82, 384, 56))
	Interface.label(_objective, "body")
	_objective.add_theme_color_override("font_color", GOLD)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective.clip_text = true
	_objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_objective.mouse_filter = MOUSE_FILTER_PASS
	_objective.hide()
	_put(_facts, Rect2(870,205,356,282))
	_facts.get_v_scroll_bar().focus_mode = FOCUS_NONE
	_facts.tooltip_text = "Page Up / Page Down · прокрутить сведения"
	_facts.add_theme_font_size_override("normal_font_size",18)
	_facts.add_theme_constant_override("line_separation",2)
	for i in 3:
		var picture := Portrait.new(true)
		picture.position = Vector2(40+264*i,508)
		picture.scale = Vector2.ONE * 0.275
		add_child(picture)
		_portraits.append(picture)
		var title := Label.new()
		_put(title, Rect2(144+264*i,508,156,80))
		Interface.label(title,"body")
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.mouse_filter = MOUSE_FILTER_PASS
		_names.append(title)
		var strip := HBoxContainer.new()
		_put(strip, Rect2(title.position.x, 562, 156, 26))
		var caption := Label.new()
		Interface.label(caption, "note")
		caption.text = "Применял"
		caption.mouse_filter = MOUSE_FILTER_IGNORE
		strip.add_child(caption)
		for move in ["sweep", "brace_hit"]:
			var icon := TextureRect.new()
			icon.name = move
			icon.custom_minimum_size = Vector2(26, 26)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = Marks.texture(move)
			icon.mouse_filter = MOUSE_FILTER_IGNORE
			strip.add_child(icon)
		strip.hide()
		_history.append(strip)
		var outcome := Label.new()
		_put(outcome, Rect2(40 + 264*i, 590, 256, 26))
		Interface.label(outcome, "note")
		outcome.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		outcome.clip_text = true
		outcome.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		outcome.mouse_filter = MOUSE_FILTER_PASS
		outcome.hide()
		_outcomes.append(outcome)
	_put(_empty, Rect2(40,508,792,80))
	Interface.label(_empty,"body")
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(edit,Rect2(856,522,384,52))
	Interface.button(edit,"secondary")
	edit.text = "Изменить строй"
	edit.pressed.connect(_edit)
	_put(metal,Rect2(1044,522,196,52))
	Interface.button(metal,"secondary")
	metal.add_theme_font_size_override("font_size",16)
	metal.hide()
	_put(compare,Rect2(856,576,384,40))
	Interface.button(compare,"secondary")
	compare.pressed.connect(toggle_tasks)
	_put(tasks,Rect2(52,96,768,380))
	tasks.changed.connect(_change_task)
	_put(choose,Rect2(856,622,384,58))
	Interface.button(choose,"primary")
	choose.text = "Выбрать путь"
	choose.pressed.connect(_accept)
	_put(_strip,Rect2(40,622,792,58))
	add_child(_note)
	_put(_hint,Rect2(40,622,792,58))
	Interface.label(_hint,"body")
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hide()


func _put(node: Control, area: Rect2) -> void:
	add_child(node)
	node.position = area.position
	node.size = area.size


func open(routes: Array, current: int, edges: Array, members: Array, home: Dictionary = {}, editable := false, context := {}) -> void:
	clear()
	_indices = Navigator.options(routes,current,0)
	if _indices.is_empty():
		return
	_context = context
	_routes = routes
	_edges = edges
	_selected = current if current in _indices or context.has("shift") else _indices[0]
	edit.visible = editable and not context.has("shift")
	_empty.visible = members.is_empty()
	_empty.text = "В строю пока нет героев. Выберите отряд перед отправкой." if editable else "Состав пока неизвестен"
	var story := Briefing.yard_story(home.get("briefing"))
	_per_level = _positive_number(home.get("xp_per_level"))
	for i in _portraits.size():
		var id: String = members[i] if i < members.size() else ""
		_portraits[i].present(home,id)
		var label := _names[i]
		label.visible = not id.is_empty()
		label.position.x = 40 + 264*i + (104 if _portraits[i].visible else 0)
		label.text = "№" + id
		_participants.append({})
		for person in home.get("heroes",[]):
			if person.id == id:
				label.text = Portrait.display_name(person,home.heroes)
				if _portraits[i].visible and members.count(id) == 1:
					_participants[i] = person
				if person.get("role") is Dictionary:
					label.text += "\n" + person.role.title
				break
		var strip := _history[i]
		strip.hide()
		label.size.y = 80
		label.tooltip_text = label.text
		if _portraits[i].visible:
			var moves := Briefing.used_moves(story, id)
			if not moves.is_empty():
				label.size.y = 54
				for move in ["sweep", "brace_hit"]:
					strip.get_node(move).visible = moves.has(move)
				label.tooltip_text += "\nУже применял, включая резерв · " + ", ".join(moves.values())
				strip.tooltip_text = label.tooltip_text
				strip.accessibility_name = label.tooltip_text
				strip.show()
	_hint.text = "Выбор пути сохранит строй. Отправка — отдельным действием."
	if _history.any(func(strip): return strip.visible):
		_hint.text += "\nЗнаки показывают применённые ранее приёмы, включая резерв."
	for i in _indices.size():
		var row: Dictionary = routes[_indices[i]]
		_places.append(row)
		var pin := Button.new()
		terrain.add_child(pin)
		pin.size = Vector2(80,80)
		pin.flat = true
		for style in ["normal","hover","pressed"]:
			pin.add_theme_stylebox_override(style,StyleBoxEmpty.new())
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.border_color = Color("fff3b1")
		ring.set_border_width_all(3)
		ring.set_corner_radius_all(40)
		pin.add_theme_stylebox_override("focus",ring)
		pin.tooltip_text = row.location
		pin.accessibility_name = row.location
		pin.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		pin.pressed.connect(_pick.bind(i))
		_pins.append(pin)
	show()
	_update()
	_current_pin().grab_focus()


func _place() -> int:
	for i in _places.size():
		if _places[i].location_id == _routes[_selected].location_id:
			return i
	return 0


func _current_pin() -> Button:
	return _pins[_place()]


func _line(text: String, tint: Color, kind := "", forecast := false) -> void:
	if text.is_empty():
		return
	if not kind.is_empty():
		var icon := Ledger.icon(kind,forecast)
		if icon != null:
			_facts.add_image(icon,24,24)
			_facts.add_text(" ")
	_facts.push_color(tint)
	_facts.add_text(text + "\n")
	_facts.pop()


# JSON передаёт целые значения также в виде float. Неполные сведения пропускаем.
static func _positive_number(value: Variant) -> int:
	if value is int and value > 0:
		return value
	if value is float and value > 0 and value <= 9007199254740991 and floorf(value) == value:
		return int(value)
	return 0


func _show_outcomes(route: Dictionary) -> void:
	var payout: Variant = route.get("payout")
	var xp := _positive_number(payout.get("xp")) if payout is Dictionary else 0
	for i in _outcomes.size():
		var line := _outcomes[i]
		line.hide()
		line.text = ""
		line.tooltip_text = ""
		line.accessibility_name = ""
		if xp == 0:
			continue
		var hero := _participants[i]
		if hero.has("xp_capacity") and xp > _positive_number(hero.xp_capacity):
			continue
		var needed := _positive_number(hero.get("xp_to_next"))
		if needed == 0 or needed > _per_level:
			continue
		if not hero.get("level") is String or not hero.level.is_valid_int():
			continue
		var level := int(hero.level)
		if level < 1:
			continue
		var detail: String
		var compact: String
		if xp < needed:
			compact = "Победа · до уровня %d опыта" % (needed - xp)
			line.text = "При победе · до ур. %d — %d опыта" % [level + 1, needed - xp]
			line.add_theme_color_override("font_color", Interface.IVORY)
			detail = "До следующего уровня останется %d опыта." % (needed - xp)
		else:
			@warning_ignore("integer_division")
			var reached := level + 1 + (xp - needed) / _per_level
			compact = "При победе · +%d ур." % (reached - level)
			line.text = "При победе · ур. %d → %d" % [level, reached]
			line.add_theme_color_override("font_color", GREEN)
			detail = "Уровень %d → %d." % [level, reached]
		var font := line.get_theme_font("font")
		if font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size("font_size")).x > line.size.x:
			line.text = compact
		line.tooltip_text = "№%s %s · при победе +%d опыта. %s" % [hero.id, hero.name, xp, detail]
		line.accessibility_name = line.tooltip_text
		line.show()
	queue_redraw()


func normal_route(route: Dictionary) -> Dictionary:
	if route.get("unlocked") == true and int(route.difficulty) > 0:
		for row in _routes:
			if row.unlocked and row.id == route.id and row.difficulty == 0:
				return row
	return {}


static func _amount(value: int, base: Variant) -> String:
	return "%d → %d" % [base,value] if base is int or base is float else str(value)


func final_shield(route: Dictionary) -> int:
	if route.is_empty() or _context.get("ordered_pair") == Navigator.pair(route):
		return -1
	var slots: Array = _context.get("slots",[])
	if slots.size() != 5 or slots.count("") == 5:
		return -1
	var risk: Variant = route.get("risk")
	var initial := _positive_number(risk.get("final_shield")) if risk is Dictionary else 0
	if initial == 0:
		return -1
	for entry in route.get("openings",[]):
		if entry.get("route_id",route.id) != route.id or entry.get("difficulty",route.difficulty) != route.difficulty:
			continue
		if entry.get("slots") != slots or entry.get("hero_ids") != _context.members:
			continue
		for room in entry.get("opening",[]):
			if room.get("room") != 3:
				continue
			var shield: Variant = room.get("shield")
			if (shield is int or shield is float) and shield == 0:
				return 0
			var positive := _positive_number(shield)
			return positive if positive > 0 and positive <= initial else -1
	return -1


func _workshop_facts(route: Dictionary) -> bool:
	var trip: Dictionary = _context.get("workshop",{})
	for option in trip.get("routes",[]):
		if not preload("res://r02/map/source_trip.gd").matches(route,option):
			continue
		var mining: bool = option.order == "mining"
		_line("Для вещи №%s · %s" % [trip.item_id,trip.rank],GOLD,"focus")
		_line("Заказ «Забрать сплав» вручную" if mining else "Без заказа · ручной разбор",Interface.IVORY)
		_line("Победа с заказом · +1 сплав" if mining else "Разберите свободную находку",GREEN,"alloy" if mining else "metal",true)
		var chance := ("%.1f" % (float(option.three_tenths) / 10.0)).replace(".",",")
		_line("%s перчатки · %d%%" % ["Синие" if mining else "Серые",option.percent],Interface.IVORY,"choice",true)
		_line("Хотя бы раз за 3 победы · %s%%" % chance,Interface.IVORY)
		_line("Цена · %d зол. / %d мет. / %d спл." % [option.gold_cost,option.metal_cost,option.alloy_cost],GOLD)
		if option.gold_after is String and option.metal_after is String and option.alloy_after is String:
			_line("После оплаты · %s зол. / %s мет. / %s спл." % [option.gold_after,option.metal_after,option.alloy_after],GREEN)
		return true
	return false


# Выплата действующего отряда ещё не входит в казну. Если хотя бы одна
# привязка изменилась, оставляем только расчёт за выбранную дорогу.
static func joint(focus: Dictionary, route: Dictionary, rows: Array) -> Dictionary:
	if rows.size() != 1 or not route.get("unlocked",false) or route.get("key","").is_empty() or route.get("repeat_reason","") != "":
		return {}
	var pay: Variant = route.get("payout")
	if not pay is Dictionary or not pay.get("with_active") is Dictionary or not pay.get("missing_after") is Dictionary:
		return {}
	var other: Dictionary = pay.with_active
	var run: Dictionary = rows[0]
	for key in ["attempt_id","assignment_id"]:
		if not other.get(key) is String or other[key].is_empty() or other[key] != run.get(key):
			return {}
	if other.assignment_id != run.get("id") or run.get("paused") != false or run.get("away") != false or run.get("repeat") != true:
		return {}
	if not other.get("focus_id") is String or other.focus_id.is_empty() or other.focus_id != focus.get("id") or other.focus_id != run.get("until_focus"):
		return {}
	if focus.get("ready") != true or focus.get("selected") != false or focus.get("funded") != false:
		return {}
	for field in ["cost","have","missing"]:
		if not focus.get(field) is Dictionary:
			return {}
		for key in ["gold","metal"]:
			var n: Variant = focus[field].get(key)
			if n != 0 and not _positive_number(n):
				return {}
	var deficit := _positive_number(focus.missing.gold)
	var first := _positive_number(pay.get("gold"))
	var second := _positive_number(other.get("gold"))
	if focus.have.gold + deficit != focus.cost.gold or focus.have.metal < focus.cost.metal or focus.missing.metal != 0:
		return {}
	if not first or not second or maxi(first,second) >= deficit or first + second < deficit or pay.missing_after.get("gold") != deficit - first or pay.missing_after.get("metal") != 0:
		return {}
	return {"attempt":other.attempt_id,"assignment":other.assignment_id,"focus":other.focus_id,
		"cost":focus.cost.duplicate(),"missing":focus.missing.duplicate(),"gold":second}


func _loot_facts(route: Dictionary, base: Dictionary, compared: int) -> void:
	var marked: int = _context.protected_index if _context.get("protected_pair") == Navigator.pair(route) else -1
	var loot: Array = route.get("loot",[])
	for i in loot.size():
		if i == compared:
			continue
		var item: Dictionary = loot[i]
		var chance := _positive_number(item.get("percent"))
		if not item.get("name") is String or item.name.is_empty() or chance == 0 or chance > 100:
			continue
		# Только адаптер сверяет полную спецификацию. Имя и индекс могут совпасть у разных вещей.
		var old := _positive_number(item.get("normal_percent")) if not base.is_empty() else 0
		var changed := old > 0 and old <= 100 and old != chance
		if not changed and i != marked:
			continue
		var label: String = ("Цель · " if i == marked else "") + item.name
		var odds := "%d → %d%%" % [old,chance] if changed else "%d%%" % chance
		_line("%s · %s при победе" % [label,odds],COPPER if changed and chance < old else GREEN,"focus",true)


# Число побед относится к награде именно этого пути, без соседнего отряда.
func price_hint(route: Dictionary) -> String:
	if tasks.visible or _context.get("stale",false) or _context.has("ordered_pair") or not _context.get("workshop",{}).is_empty():
		return ""
	var goal: Dictionary = _context.get("focus",{})
	if not route.unlocked or not route.get("payout") is Dictionary or Sources.balance(goal,route.payout).is_empty():
		return ""
	var pay: Dictionary = route.payout
	var shortfall := _positive_number(pay.missing_after.metal)
	var text := ""
	if goal.missing.gold > 0 and (route.difficulty == 0 or route.difficulty == 1) and _positive_number(pay.get("gold_wins")) > 0:
		for other in _routes:
			if (other.id != route.id or other.difficulty != 1-route.difficulty or not other.unlocked
					or other.get("location_id") != route.location_id or not other.get("payout") is Dictionary
					or _positive_number(other.payout.get("gold_wins")) == 0 or Sources.balance(goal,other.payout).is_empty()):
				continue
			var normal: Dictionary = route if route.difficulty == 0 else other
			var hard: Dictionary = other if route.difficulty == 0 else route
			if normal.payout.gold_wins == 1 and hard.payout.gold_wins == 1:
				text = "По золоту · обе по одной победе"
			else:
				text = "Побед до цены по золоту\n%s · %d   %s · %d" % [Navigator.condition(normal),normal.payout.gold_wins,
					Navigator.condition(hard),hard.payout.gold_wins]
			break
	if shortfall > 0:
		text = (text + "\nНужен ещё металл · %d" % shortfall).strip_edges()
	return text


func _price_line(route: Dictionary) -> void:
	var hint := price_hint(route)
	if not hint.is_empty():
		_facts.push_font_size(17)
		_line(hint,GOLD)
		_facts.pop()


func _show_prices(prices: Array, route: Dictionary) -> void:
	_facts.push_font_size(17)
	_line("При победе этого отряда",GOLD,"focus",true)
	for i in prices.size():
		var row: Dictionary = prices[i]
		if i > 0:
			_line("%s · %d%%" % [row.title,row.chance],GOLD)
		_line(row.reward,Interface.IVORY)
		if row.balance.is_empty():
			_line("Остаток неизвестен",Interface.MUTED)
		else:
			_line(row.balance,COPPER if row.balance.begins_with("Не хватит") else GREEN)
		if i == 0:
			_price_line(route)
	_facts.pop()


func _show_facts(route: Dictionary) -> void:
	_facts.clear()
	var shown := -1
	if route.key.is_empty():
		_line(route.get("locked_reason","") if route.get("locked_reason","") else "Отправка недоступна", COPPER)
	elif not str(route.get("repeat_reason","")).is_empty():
		_line("Повтор · " + route.repeat_reason, COPPER)
	if _context.has("ordered_pair") and _context.ordered_pair != Navigator.pair(route):
		_line("При выборе этого пути заказ будет снят",COPPER)
	if _context.has("protected_pair") and _context.protected_pair != Navigator.pair(route):
		_line("Другой путь или сложность · защита вещи не переносится",COPPER)
	var source := _workshop_facts(route)
	var base := normal_route(route)
	var comparison := {} if tasks.visible else Sources.compare(_routes,route,_context)
	if not comparison.is_empty():
		var item: Dictionary = route.loot[comparison.index]
		var old := _positive_number(item.get("normal_percent")) if not base.is_empty() else 0
		var chance := _amount(item.percent,old if old > 0 and old <= 100 and old != item.percent else null)
		var prefix := "Цель · " if _context.get("protected_pair") == Navigator.pair(route) else ""
		_line("%s%s · %s%% за победу" % [prefix,item.name,chance],GOLD,"focus",true)
		if comparison.has("prices"):
			_show_prices(comparison.prices,route)
	var risk: Variant = route.get("risk")
	if risk is Dictionary and risk.has("final_shield") and risk.has("hp_bonus_percent"):
		_line("Условия пути" if base.is_empty() else "Что изменится · к обычной",GOLD,"danger")
		if risk.hp_bonus_percent > 0:
			_line("Здоровье врагов +%d%%" % risk.hp_bonus_percent,Interface.IVORY)
		else:
			_line(route.get("danger",""),Interface.IVORY)
		var prior: Variant = base.get("risk")
		_line("Щит в финале " + _amount(risk.final_shield,prior.get("final_shield") if prior is Dictionary else null),Interface.IVORY,"shield")
		var left := final_shield(route)
		var previous := final_shield(base)
		if left >= 0 and (base.is_empty() or previous >= 0):
			shown = left
			_line("После вашего залпа " + _amount(left,previous if previous >= 0 else null),GREEN,"shield_open" if left == 0 else "shield",true)
	else:
		_line(route.get("danger",""),Interface.IVORY,"danger")
	terrain.present(_places,_place(),_edges,route,shown)
	terrain.visible = not tasks.visible
	for i in _pins.size():
		_pins[i].position = terrain.point(i) - Vector2(40,40)
	var pay: Variant = route.get("payout")
	if pay is Dictionary:
		var old: Dictionary = base.payout if base.get("payout") is Dictionary else {}
		_line("При победе",GOLD)
		if pay.get("gold") != null:
			_line("В казну %s золота" % _amount(pay.gold,old.get("gold")),GOLD,"gold",true)
		if _positive_number(pay.get("xp")) > 0:
			_line("Каждому герою · %s опыта" % _amount(pay.xp,old.get("xp")),Interface.IVORY,"xp",true)
		if int(pay.get("metal",0)) > 0:
			# В панели шириной 356 оставляем получателя, число и единицу рядом со значком.
			_facts.push_font_size(16)
			_line("Гильдии за первую победу · %d металла" % pay.metal,GOLD,"metal",true)
			_facts.pop()
		if pay.get("missing_after") is Dictionary and not comparison.has("prices") and not _context.get("stale",false):
			var need: Dictionary = pay.missing_after
			var parts := PackedStringArray()
			if need.gold:
				parts.append("%d золота" % need.gold)
			if need.metal and price_hint(route).is_empty():
				parts.append("%d металла" % need.metal)
			if not parts.is_empty() or need.metal == 0:
				_line("Останется добыть " + ", ".join(parts) if not parts.is_empty() else "На цель хватит после победы",GREEN,"focus",true)
			_price_line(route)
		if pay.get("missing_after") is Dictionary and not _context.get("stale",false):
			var together := joint(_context.get("focus",{}),route,_context.get("runs",[])) if _context.get("ordered_pair") != Navigator.pair(route) else {}
			if not together.is_empty():
				_line("Две победы покроют цену · ещё %d золота от отряда в пути" % together.gold,GREEN,"focus",true)
	else:
		_line(route.get("reward",""), GOLD)
	if not source:
		if not comparison.is_empty():
			_line("Та же вещь · другие пути",GOLD,"choice")
			for line in comparison.rows:
				_line(line,Interface.IVORY)
		_loot_facts(route,base,comparison.get("index",-1))
	if not _objective.visible:
		_line(route.get("goal",""), Interface.IVORY)
	if risk is Dictionary and risk.get("hp_bonus_percent",0) > 0 and risk.has("final_shield"):
		_line(route.get("danger",""),Interface.IVORY)
	var record := "Побед · " + str(route.get("wins","0"))
	if not str(route.get("best","")).is_empty():
		record += "     Рекорд · " + route.best
	_line(record, Interface.MUTED)
	_facts.scroll_to_line(0)


func _update() -> void:
	var route: Dictionary = _routes[_selected]
	_heading.text = "Все пути   /   " + route.location
	_heading.tooltip_text = _heading.text
	_scene.texture = null
	if tasks.visible and route.unlocked and not _context.get("stale",false) and route.has("scene_id"):
		var font := _heading.get_theme_font("font")
		var points := _heading.get_theme_font_size("font_size")
		if font.get_string_size(_heading.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x <= 576:
			_scene.texture = Atlas.preview(int(route.scene_id))
	_scene.visible = _scene.texture != null
	for i in 2:
		var button := _steps[i]
		button.disabled = Navigator.options(_routes,_selected,i+1).size() < 2
		var title: String = route.title if i == 0 else "Сложность · " + Navigator.condition(route)
		button.text = title if button.disabled else "‹    %s    ›" % title
		button.tooltip_text = title
		button.add_theme_color_override("font_disabled_color", Interface.IVORY if i == 0 else Interface.MUTED)
	_objective.text = route.get("goal", "")
	_objective.tooltip_text = _objective.text
	_objective.visible = _places.size() == 1 and _steps[0].disabled and not _objective.text.is_empty()
	_steps[0].visible = not _objective.visible
	_steps[1].accessibility_description = price_hint(route)
	if not _steps[1].accessibility_description.is_empty():
		_steps[1].tooltip_text += "\n" + _steps[1].accessibility_description
	compare.visible = _context.has("tasks") and TaskCompare.partner(_routes,_selected) >= 0
	compare.text = "К панораме · Esc" if tasks.visible else "Сравнить задачи"
	choose.text = "Выбрать путь"
	choose.disabled = false
	if tasks.visible:
		for button in _steps:
			button.disabled = true
		tasks.render(_routes,_context.slots)
		for i in 2:
			tasks.picks[i].disabled = _context.has("shift")
			if _context.has("shift"):
				tasks._paging[i].hide()
				tasks.picks[i].text = tasks.picks[i].text.trim_suffix("  ›")
				tasks.picks[i].tooltip_text = tasks.picks[i].text
				tasks.picks[i].accessibility_description = tasks.picks[i].text
				tasks.picks[i].add_theme_color_override("font_disabled_color",Interface.IVORY)
		if _context.has("shift"):
			compare.text = "К итогам · Esc"
		choose.disabled = not _context.tasks or route.get("active",false) or route.key.is_empty() or route.loot[tasks.items[tasks.side]].goal_key.is_empty()
		choose.text = "Только осмотр" if choose.disabled else "Выбрать цель " + ("А" if tasks.side == 0 else "Б")
	var source: Dictionary = _context.get("salvage",{})
	metal.visible = not source.is_empty() and not price_hint(route).is_empty()
	edit.size.x = 180 if metal.visible else 384
	if metal.visible:
		metal.text = "Проверить разбор"
		metal.tooltip_text = "№%s · +%d металла после подтверждения" % [source.item_id,source.metal]
		metal.accessibility_description = metal.tooltip_text
	_show_facts(route)
	_show_outcomes(route)
	_hint.visible = not _strip.present(_context.get("focus",{}),route)
	choose.accessibility_description = _hint.text
	var text := _task_text() if _hint.visible else ""
	if _note.present(text):
		_hint.hide()
		choose.accessibility_description += " " + text
	elif not _hint.visible:
		choose.accessibility_description += " " + _strip.accessibility_description
	inspected.emit(_selected)


func _task_text() -> String:
	var note: Dictionary = _context.get("note",{})
	if not tasks.visible or not note.get("text") is String or _context.get("stale",false):
		return ""
	for side in 2:
		var first: Dictionary = _routes[tasks.indices[side]]
		var second: Dictionary = _routes[tasks.indices[1-side]]
		if (first.id == note.get("route_id") and first.difficulty == note.get("difficulty")
				and second.id == note.get("other_id") and second.difficulty == note.get("other_difficulty")):
			return note.text
	return ""


func toggle_tasks(saved := {}) -> void:
	if not compare.is_visible_in_tree():
		return
	if tasks.visible and _context.has("shift"):
		cancel()
		return
	if tasks.visible:
		_selected = tasks.indices[0]
		tasks.clear()
		terrain.show()
		_update()
		compare.grab_focus()
		return
	var other := TaskCompare.partner(_routes,_selected)
	if other < 0:
		return
	tasks.indices = [_selected,other]
	for i in 2:
		if not saved.is_empty():
			tasks.items[i] = saved.items[i].index
		elif Navigator.pair(_routes[tasks.indices[i]]) == _context.get("protected_pair"):
			tasks.items[i] = _context.protected_index
		elif Navigator.pair(_routes[tasks.indices[i]]) == _context.get("inspect_pair"):
			tasks.items[i] = _context.inspect_index
	terrain.hide()
	tasks.show()
	tasks.select(saved.get("side",0))


func _change_task() -> void:
	_selected = tasks.indices[tasks.side]
	_update()


func _pick(index: int) -> void:
	if index == _place():
		_next(0)
	else:
		_selected = _indices[index]
		_update()
		_current_pin().grab_focus()


func _cycle(level: int, step := 1) -> void:
	var options := Navigator.options(_routes,_selected,level)
	_selected = options[posmod(options.find(_selected) + step,options.size())]
	_update()


func _next(level: int) -> void:
	for i in range(level,2):
		if not _steps[i].disabled:
			_steps[i].grab_focus()
			return
	_accept()


func _edit() -> void:
	if not edit.is_visible_in_tree() or edit.disabled:
		return
	var pair := Navigator.pair(_routes[_selected])
	var comparing := tasks.visible
	edit_requested.emit(pair,comparing)
	clear()


func _accept() -> void:
	if tasks.visible:
		if not choose.disabled:
			task_chosen.emit(tasks.indices,tasks.items,tasks.side)
		return
	var index := _selected
	clear()
	picked.emit(index)


func cancel() -> void:
	if tasks.visible and not _context.has("shift") and not _context.has("inspect_pair") and not _context.get("stale",false):
		toggle_tasks()
		return
	clear()
	dismissed.emit()


func clear() -> void:
	hide()
	_scene.texture = null
	_scene.hide()
	tasks.clear()
	terrain.show()
	_context = {}
	_note.present("")
	metal.hide()
	metal.tooltip_text = ""
	metal.accessibility_description = ""
	_strip.present({})
	_facts.clear()
	choose.accessibility_description = ""
	for button in _steps:
		button.text = ""
		button.tooltip_text = ""
	_participants.clear()
	_per_level = 0
	for line in _outcomes:
		line.hide()
		line.text = ""
		line.tooltip_text = ""
		line.accessibility_name = ""
	_objective.hide()
	terrain.present([],-1,[])
	for pin in _pins:
		terrain.remove_child(pin)
		pin.queue_free()
	_pins.clear()
	_places = []
	_routes = []
	_edges = []


func handle(event: InputEventKey) -> void:
	if not event.pressed:
		return
	var owner := get_viewport().gui_get_focus_owner()
	var step := -1 if event.keycode in [KEY_LEFT,KEY_UP,KEY_PAGEUP] else 1
	if tasks.visible:
		var controls := [tasks.tabs[0],tasks.picks[0],tasks.tabs[1],tasks.picks[1]]
		if _context.has("shift"):
			controls = [tasks.tabs[0],tasks.tabs[1]]
		if edit.visible:
			controls.append(edit)
		controls.append(compare)
		if not choose.disabled:
			controls.append(choose)
		match event.keycode:
			KEY_LEFT, KEY_RIGHT:
				tasks.select(1-tasks.side)
			KEY_UP, KEY_DOWN, KEY_TAB:
				controls[posmod(controls.find(owner) + (-1 if event.shift_pressed else step),controls.size())].grab_focus()
			KEY_ESCAPE:
				if not event.echo:
					cancel()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not event.echo and owner in controls:
					owner.pressed.emit()
			KEY_PAGEUP, KEY_PAGEDOWN:
				_facts.get_v_scroll_bar().value += step * 180
		return
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo:
				cancel()
		KEY_TAB:
			var order := [_current_pin()]
			for button in _steps:
				if not button.disabled:
					order.append(button)
			if edit.visible:
				order.append(edit)
			if metal.visible:
				order.append(metal)
			if compare.visible:
				order.append(compare)
			order.append_array([choose,back])
			order[posmod(order.find(owner) + (-1 if event.shift_pressed else 1),order.size())].grab_focus()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if event.echo:
				return
			if owner == back:
				cancel()
			elif owner == edit:
				_edit()
			elif owner == metal and metal.visible:
				metal.pressed.emit()
			elif owner == compare:
				toggle_tasks()
			elif owner == choose:
				_accept()
			else:
				_next(_steps.find(owner) + 1)
		KEY_PAGEUP, KEY_PAGEDOWN:
			_facts.get_v_scroll_bar().value += step * 180
		KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
			if owner in _steps:
				_cycle(_steps.find(owner)+1,step)
			elif owner in _pins:
				var origin := terrain.point(_place())
				var best := INF
				var next := -1
				for i in _pins.size():
					var delta := terrain.point(i) - origin
					var along := delta.x if event.keycode in [KEY_LEFT,KEY_RIGHT] else delta.y
					if along * step > 0 and delta.length_squared() < best:
						next = i
						best = delta.length_squared()
				if next >= 0:
					_pick(next)
				elif event.keycode == KEY_DOWN:
					(edit if edit.visible else choose).grab_focus()
			elif owner == edit and metal.visible and event.keycode == KEY_RIGHT:
				metal.grab_focus()
			elif owner == metal and event.keycode == KEY_LEFT:
				edit.grab_focus()
			elif owner in [edit,metal] and event.keycode == KEY_DOWN:
				(compare if compare.visible else choose).grab_focus()
			elif owner == compare:
				(edit if step < 0 and edit.visible else choose).grab_focus()
			elif owner == choose and event.keycode == KEY_UP and compare.visible:
				compare.grab_focus()
			elif owner == choose and event.keycode == KEY_UP and edit.visible:
				edit.grab_focus()
			else:
				_current_pin().grab_focus()
