extends ColorRect

signal requested(command: Dictionary)
signal travel(source: Dictionary, item_id: String)
signal closed()

const GoalStrip := preload("res://r02/insignia/goal_strip.gd")
const GuildUI := preload("res://r02/insignia/interface.gd")
const ItemUI := preload("res://r02/gear/item_ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Navigator := preload("res://r02/map/navigator.gd")
const Art := preload("res://r02/gear/art.gd")
const Details := preload("res://r02/forge/details.gd")
const MODES := ["alloy_sharpen", "reforge"]
const TITLES := ["Заточка со сплавом", "Смена свойства"]
var _view := {}
var _offer := {}
var _expected := {}
var _mode := 0
var _pending := false
var _refresh_error := ""
var _stale := false
var _tabs: Array[Button] = []
var _routes: Array[Button] = []
var _plans: Array[TextureRect] = []
var _title := Label.new()
var _body := RichTextLabel.new()
var _pair := preload("res://r02/insignia/workshop_pair.gd").new()
var _stock := preload("res://r02/insignia/workshop_stock.gd").new()
var _back: Button
var _apply: Button
var _compare: Button


func _ready() -> void:
	GuildUI.apply(self)
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	add_child(_title)
	_title.position = Vector2(108, 22)
	_title.size = Vector2(1020, 48)
	_title.clip_text = true
	GuildUI.label(_title, "title")
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for i in 2:
		var plan := TextureRect.new()
		add_child(plan)
		plan.position = Vector2(1152 + 48 * i, 28)
		plan.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plan.size = Vector2(32, 32)
		plan.texture = Art.material(["plan_escort", "plan_mining"][i])
		_plans.append(plan)
		_tabs.append(_button(Rect2(40, 104 + 72 * i, 358, 56), _choose.bind(i)))
		_tabs[i].text = TITLES[i]
		_tabs[i].icon = Art.material(["alloy", "reforge"][i])
		_routes.append(_button(Rect2(40, 320 + 80 * i, 358, 62), _source.bind(i)))
	_compare = _button(Rect2(40, 248, 358, 56), _compare_routes, true)
	add_child(_pair)
	_pair.position = Vector2(40,624)
	add_child(_stock)
	_stock.position = Vector2(40,480)
	_stock.size = Vector2(358,132)
	_stock.mouse_filter = MOUSE_FILTER_IGNORE
	_stock.focus_mode = FOCUS_NONE
	add_child(_body)
	_body.position = Vector2(434, 104)
	_body.size = Vector2(798, 484)
	_body.add_theme_font_size_override("normal_font_size", 19)
	_body.focus_mode = FOCUS_ALL
	_back = _button(Rect2(40, 24, 48, 44), leave)
	_apply = _button(Rect2(698, 624, 534, 56), _submit, true)


func _button(box: Rect2, callback: Callable, primary := false) -> Button:
	var button := Button.new()
	add_child(button)
	button.position = box.position
	button.size = box.size
	button.clip_text = true
	GuildUI.button(button, "primary" if primary else "secondary")
	button.add_theme_constant_override("icon_max_width", 28)
	button.pressed.connect(callback)
	return button


# Ключ просмотра и ключ оплаты различаются. Сравниваем сам расход и его адрес.
static func _quote(view: Dictionary, row: Dictionary) -> Dictionary:
	var terms := row.duplicate(true)
	terms.erase("key")
	for field in ["workshop_context","item_id","owner_id","rank","plan_escort","plan_mining",
			"alloy","workshop_stock","protected_by","current_sets"]:
		terms[field] = view.get(field)
	return terms.duplicate(true)


func present(view: Dictionary, mode: int) -> void:
	var returning: bool = not _offer.is_empty() and _view.get("item_id") == view.get("item_id")
	_view = view
	_mode = mode
	_pending = false
	_offer = view.reforge_offer if view.get("reforge_offer") is Dictionary else {}
	show()
	_stale = false
	if not _offer.is_empty():
		var current: Dictionary = view[MODES[mode]]
		_stale = (_expected.is_empty() or _offer.get("id") != MODES[mode]
			or _offer.get("allowed") != true or _offer.get("key", "").is_empty()
			or _quote(view,current) != _expected or _quote(view,_offer) != _expected)
		if _stale:
			_refresh_error = "Условия изменились. Отмените просмотр и проверьте цену заново."
	_expected = {}
	_render(_refresh_error if not _refresh_error.is_empty() else view.get("message", ""))
	_refresh_error = ""
	if returning and _offer.is_empty():
		_tabs[_mode].grab_focus()
	elif _compare.visible and not _compare.disabled:
		_compare.grab_focus()
	else:
		_back.grab_focus()


func _choose(index: int) -> void:
	if _pending or not _offer.is_empty() or index < 0 or index >= MODES.size():
		return
	_mode = index
	_render()


func _strike(data: Dictionary) -> String:
	var trait_name: String = {"group":"по группе", "shield":"против щита"}.get(data.effective_trait, "без свойства")
	return "%s · группа %s · цель со щитом %s · здоровье %s · +%s" % [trait_name, data.group, data.shielded, data.health, data.level]


func _comparison() -> Dictionary:
	if _mode != 0 or _stale or not _offer.is_empty() or not _view.get("workshop_trip") is Dictionary:
		return {}
	var trip: Dictionary = _view.workshop_trip
	if trip.get("item_id") != _view.item_id or trip.get("owner_id") != _view.get("owner_id") or trip.get("rank") != _view.get("rank"):
		return {}
	if not trip.get("routes") is Array or trip.routes.size() != 2:
		return {}
	return trip


func _search() -> Dictionary:
	if _mode != 1 or _stale or not _offer.is_empty() or not _view.get("reforge_search") is Dictionary:
		return {}
	var search: Dictionary = _view.reforge_search
	var row: Dictionary = _view.reforge
	if (not search.has_all(["campaign_id", "revision", "item_id", "hero_id", "owner_id", "rank",
			"route_id", "difficulty", "grant_version", "index", "title", "condition", "base",
			"percent", "issued_trait", "effective_trait", "wanted_trait"])
			or search.item_id != _view.item_id or search.owner_id != _view.get("owner_id")
			or search.rank != _view.get("rank") or not row.get("allowed", false)
			or row.get("key", "").is_empty() or search.issued_trait not in ["group", "shield"]
			or search.effective_trait != row.before.effective_trait
			or search.wanted_trait != row.after.effective_trait):
		return {}
	return search


func _preparation() -> Dictionary:
	if (_mode != 1 or _pending or _stale or not _offer.is_empty() or not _search().is_empty()
			or not _view.plan_escort or not _view.plan_mining or _view.reforge.get("missing_alloy") != 1):
		return {}
	return preload("res://r02/map/source_trip.gd").pair_offer(_view)


func _compare_routes() -> void:
	if _pending or not _compare.is_visible_in_tree():
		return
	var search := _search()
	if not search.is_empty():
		_pending = true
		_render()
		travel.emit({"route_id":search.route_id, "difficulty":search.difficulty, "reforge_search":search}, _view.item_id)
		return
	var plan := _preparation()
	if not plan.is_empty():
		var road: Dictionary = plan.routes[0].duplicate()
		road.pair_plan = plan
		_pending = true
		_render()
		travel.emit(road,_view.item_id)
		return
	var trip := _comparison()
	if trip.is_empty():
		return
	var source: Dictionary = trip.routes[0].duplicate()
	source.workshop = trip
	_pending = true
	_render()
	travel.emit(source, _view.item_id)


static func remainder(row: Dictionary) -> String:
	if row.get("allowed") != true or not row.get("remaining") is Dictionary:
		return ""
	var funds: Dictionary = row.remaining
	for field in ["gold", "metal", "alloy"]:
		if not funds.get(field) is String or funds[field].is_empty():
			return ""
	return "Останется · золото %s, металл %s, сплав %s" % [funds.gold, funds.metal, funds.alloy]


static func _cost_line(row: Dictionary, missing := false) -> String:
	var keys := ["missing_gold", "missing_metal", "missing_alloy"] if missing else ["gold", "metal", "alloy_cost"]
	var values: Array[String] = []
	for key in keys:
		var amount: int = GoalStrip._amount(row, key)
		values.append(str(amount) if amount >= 0 else "—")
	return ("Не хватает" if missing else "Цена") + " · золото %s, металл %s, сплав %s" % values


static func alternative(view: Dictionary) -> String:
	if not view.get("workshop_enabled", false) or not view.has_all(["id", "item_id", "sources", "reforge", "alloy_sharpen", "alloy"]):
		return ""
	if view.id != view.item_id or not view.alloy_sharpen is Dictionary:
		return ""
	var row: Dictionary = view.alloy_sharpen
	if (row.get("id") != "alloy_sharpen" or row.get("key", "").is_empty()
			or not row.get("before") is Dictionary or not row.has_all(["hero_id", "gold", "metal", "alloy_cost"])
			or row.alloy_cost != 1 or not row.before.has("level")
			or view.get("rank") != ("+%d" % int(row.before.level))
			or view.get("owner_id") not in ["", row.hero_id]):
		return ""
	var left := remainder(row)
	if left.is_empty():
		return ""
	return "Мастерская · 1 сплав вместо 1 металла · есть %s\n%s\n%s" % [
		view.alloy, _cost_line(row), left]


func _render(message := "") -> void:
	var review := not _offer.is_empty()
	var locked := review or _pending
	var lines := PackedStringArray()
	_title.text = "Мастерская · %s · сплав %s · чертежи %d/2" % [ItemUI.title(_view), _view.alloy, int(_view.plan_escort) + int(_view.plan_mining)]
	_title.tooltip_text = _title.text
	_plans[0].visible = _view.plan_escort
	_plans[1].visible = _view.plan_mining
	for i in 2:
		_tabs[i].disabled = locked
		_tabs[i].modulate = Color("#ffda99") if i == _mode else Color.WHITE
	if not message.is_empty():
		lines.append(message)
	var row: Dictionary = _offer if review and not _stale else _view[MODES[_mode]]
	if _pending or _stale:
		_stock.present({}, {})
	else:
		_stock.present(_view, row)
		if not _stock.visible:
			var amounts := PackedStringArray()
			for field in ["gold","metal","alloy"]:
				var raw := GoalStrip._credited(_view if field == "alloy" else _view.get("workshop_stock"), field)
				if not raw.is_empty():
					amounts.append(raw)
			if amounts.size() == 3:
				lines.append("Сейчас · золото %s, металл %s, сплав %s" % Array(amounts))
	lines.append(TITLES[_mode] + (" · проверьте расход" if review else ""))
	if _mode == 0:
		lines.append("Один сплав заменит один металл только в этой заточке.")
	else:
		lines.append("Два разных чертежа открывают смену свойства свободного синего клинка. Заточка и закрепление сохранятся.")
	if row.has("before"):
		var context: String = "Если надеть" if _view.get("owner_id") == "" else "На герое"
		lines.append("%s · №%s %s\nДо изменения   %s\nПосле изменения   %s" % [
			context, row.hero_id, row.hero, _strike(row.before), _strike(row.after)])
		lines.append(_cost_line(row))
		var left := remainder(row)
		if not left.is_empty():
			lines.append(left)
		elif not row.allowed:
			lines.append(_cost_line(row, true))
		var impact := Details.set_impact(_view, row.allowed)
		if not impact.is_empty():
			if review:
				impact += "\nОтмена оставит вещь и снаряжение без изменений."
			lines.append(impact)
	if not str(row.get("reason", "")).is_empty():
		lines.append(row.reason)
	var trip := _comparison()
	var search := _search()
	var plan := _preparation()
	_pair.present(plan)
	_compare.visible = not trip.is_empty() or not search.is_empty() or not plan.is_empty()
	_compare.disabled = locked or not _compare.visible
	if not search.is_empty():
		var traits := {"group":"по группе", "shield":"против щита"}
		var route: String = search.title
		var action := "Искать другой клинок"
		if search.get("condition") is String and not search.condition.strip_edges().is_empty():
			var condition := Navigator.condition(search)
			action = "Искать · " + condition
			if condition != route:
				route = Navigator.titled(search)
		_compare.text = "%s · %s%%" % [action, search.percent]
		_compare.tooltip_text = "Осмотреть путь без оплаты. Цель и отправка выбираются отдельно."
		lines.append("При выдаче №%s · %s. Можно оставить его и все наборы как есть.\n%s · при победе %s%% на другой клинок %s, база %s, заточка +0." % [
			search.item_id, traits[search.issued_trait], route, search.percent, traits[search.wanted_trait], search.base])
	elif not plan.is_empty():
		_compare.text = "Подготовить связку"
		_compare.tooltip_text = "Сравнить две работы. Выбор пути, учёба и заточки отдельно."
		lines.append("Набор №%d «%s» · защита. При победе +%d золота. Затем можно проверить учёбу за %d золота и %d металла." % [
			int(plan.preset)+1,plan.name,plan.routes[0].gold,plan.study.gold,plan.study.metal])
		for part in plan.parts:
			lines.append("Заточка №%s · %d золота, %d металла, %d сплава." % [part.item_id,part.gold,part.metal,part.alloy])
		lines.append("После всех трат · золото %s, металл %s, сплав %s. Выбор связки и применение набора отдельно." % [
			plan.remaining.gold,plan.remaining.metal,plan.remaining.alloy])
		if plan.focus is Dictionary:
			lines.append("До закреплённой цели после трат останется добыть %d золота и %d металла." % [
				plan.focus.missing_gold,plan.focus.missing_metal])
	elif not trip.is_empty():
		_compare.text = "Сравнить пути для №" + _view.item_id
		_compare.tooltip_text = "Открыть карту без отправки. Разбор, заказ и оплата требуют отдельного выбора."
		var manual: Dictionary = trip.routes[0]
		var ordered: Dictionary = trip.routes[1]
		lines.append("Для №%s при полной победе и отдельной заточке" % _view.item_id)
		lines.append("Серые перчатки · %s%%. Если они свободны, можно разобрать их вручную. После заточки останется %s золота." % [manual.percent, manual.gold_after])
		lines.append("С заказом · +%s сплав. Вещь останется, после заточки — %s золота." % [ordered.alloy_cost, ordered.gold_after])
	for i in 2:
		var button := _routes[i]
		button.visible = not review and i < _view.sources.size()
		if not button.visible:
			continue
		var source: Dictionary = _view.sources[i]
		var mining: bool = (_mode == 1 and not _stale and source.get("can_order") == true
			and source.order == "mining" and source.locked_reason.is_empty()
			and _view.plan_escort and _view.plan_mining and row.get("missing_alloy") == 1
			and row.get("missing_gold") == 0 and row.get("missing_metal") == 0)
		button.text = "К заказу за сплавом" if mining else "Карта · " + source.title
		button.icon = Art.material(source.order)
		button.disabled = _pending or _stale or not source.locked_reason.is_empty()
		button.tooltip_text = source.locked_reason if button.disabled else source.risk
		if mining:
			button.tooltip_text = source.title + " · выберите заказ на карте. Отправка отдельно."
			lines.append("Для смены свойства нужен ещё один сплав. На карте выберите заказ на добычу. При полной победе хватит сплава. Расход подтвердите отдельно.")
		lines.append("%s · %s\n%s" % [source.title, source.risk, source.danger])
		if not source.locked_reason.is_empty():
			lines.append(source.locked_reason)
			continue
		var pool := PackedStringArray()
		for item in source.loot:
			pool.append("%s · %s%%" % [item.name, item.percent])
		lines.append("Победа · %s золота, %s опыта на героя\n%s" % [source.gold, source.xp, ", ".join(pool)])
		if source.get("blue_three_tenths") != null:
			lines.append("Хотя бы одна синяя вещь за три независимые победы · %s%%" % ("%.1f" % (float(source.blue_three_tenths) / 10.0)).replace(".", ","))
		if not source.repeat_reason.is_empty():
			lines.append("Повтор · " + source.repeat_reason)
	_body.text = "\n\n".join(lines)
	_body.scroll_to_line(0)
	ItemUI.back(_back, "Отмена · Esc" if review else "К кузнице · Esc")
	_apply.position.x = 40 if review else 698
	_back.disabled = _pending
	_apply.text = "Подтвердить расход" if review else "Проверить изменение"
	_apply.disabled = (_pending or _stale or not row.allowed or row.key.is_empty()
		or (_mode == 1 and not (_view.plan_escort and _view.plan_mining)))
	Nav.link([[_back], [_tabs[0], _body], [_tabs[1]], [_compare], [_routes[0]], [_routes[1]], [_apply]])


func _source(index: int) -> void:
	if not _pending and _offer.is_empty() and _routes[index].is_visible_in_tree() and not _routes[index].disabled:
		_pending = true
		_render()
		travel.emit(_view.sources[index], _view.item_id)


func _submit() -> void:
	if _pending or _apply.disabled:
		return
	if _offer.is_empty():
		_expected = _quote(_view, _view[MODES[_mode]])
		_send({"op":"reforge_preview", "key":_view[MODES[_mode]].key})
	else:
		_send({"op":"confirm", "key":_offer.key})


func _send(command: Dictionary) -> void:
	_pending = true
	_render()
	requested.emit(command)


func leave() -> void:
	if _pending:
		return
	if not _offer.is_empty():
		_send({"op":"cancel_reforge"})
	else:
		hide()
		closed.emit()


func show_error(message: String) -> void:
	_expected = {}
	_offer = {}
	_view.erase("reforge_offer")
	for mode in MODES:
		_view[mode].key = ""
	if not _stale:
		_stale = true
		_refresh_error = message
		_send({"op":"cancel_reforge"})
		return
	_refresh_error = ""
	_pending = false
	_render(message)
	_back.grab_focus()
