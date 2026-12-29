extends "res://verification/loot_route.gd"

# Фиктивные снимки со строковыми ID по обе стороны границы точности JSON.
const TARGET := "9007199254740993"
const TWIN := "9007199254740992"
const Gear := preload("res://r02/gear/gear.tscn")
const Bag := preload("res://r02/bag/bag.gd")
var gear
var commands := []
var bag
var home := {"hero_id":"1","revision":"7","heroes":[]}


func _card(id: String, slot: int, owner := "") -> Dictionary:
	return {"id":id,"key":"item-"+id,"slot":slot,"name":"Вещь","rank":"+1","owner_id":owner,
		"quality":"Серый","color":"#c6cfd3","stat":"Атака +1","effect":"","note":"","comparison":[],
		"new":false,"metal":0,"owner":owner,"can_gear":true,"can_salvage":false,"pinned":false,"reason":"",
		"can_trial":true,"can_equip":owner=="","can_unequip":owner!="","can_pin":true,"can_forge":true}


func _stats(id: String, owner: String, basic: int) -> Dictionary:
	return {"id":id,"owner_id":owner,"owner_name":"Герой","title":"Вещь","basic":basic,
		"hp":40,"sharpen":{"allowed":true},"sets":[]}


func _view(hand: int) -> Dictionary:
	var slots: Array = []
	var rows: Array = []
	for i in 16:
		slots.append({"worn":_card(str(i+1),i,"1"),"items":[],"total":0,"start":0})
	for i in 40: rows.append(_card(str(i+100),i%12))
	var comparisons := []
	var hands := []
	for i in [12,13]:
		var old := str(i+1)
		var values := [{"label":"Удар","before":str(i),"after":"19","delta":str(19-i),"tone":"gain"}]
		comparisons.append({"slot":i,"comparison":values,"worn_id":old,"note":"Сравнение"})
		hands.append({"hero_id":"1","focus_id":TARGET,"worn_id":old,"items":[_stats(old,"1",i),_stats(TARGET,"",19)]})
		for id in [TWIN,TARGET]:
			var item := _card(id,i)
			item.comparison = values
			slots[i].items.append(item)
		slots[i].total = 2
	for id in [TWIN,TARGET]:
		var ring := _card(id,12)
		ring.ring_comparisons = comparisons
		rows.append(ring)
	return {"hero_id":"1","hero_name":"Герой","slots":slots,"rows":rows,"fit_key":"fit",
		"focus_id":TARGET,"focus_slot":hand,"find_compare":hands[hand-12],"ring_find_compare":hands,"reduced_motion":true}


func _select_ring(hand: int, action: String) -> bool:
	gear.present(_view(hand))
	if not _check(gear._slot == hand and gear._selected_id == TARGET and gear._equip.disabled
			and gear._trial.disabled,"до явного выбора руки команда должна быть недоступна"): return false
	if not _tap(gear._rings[hand-12]): return false
	var id := str(hand+1)
	if not _check(gear._board._worn.id == id and gear._board._lines[0].before == str(hand)
			and gear._options.has(id),"карточки и численное сравнение должны относиться к одной руке"): return false
	if not _tap(gear._trial if action == "trial" else gear._equip): return false
	if not _check(commands == [{"op":action,"key":"item-"+TARGET,"slot":hand}],"один ключ и точное место"): return false
	commands.clear()
	gear.show_error("Отклонено")
	gear._close()
	return commands.pop_back() == "close"


func _chapter_ring(hand: int) -> bool:
	var origin := {"stage":10,"hero_id":"1","item_id":TARGET,"win":1}
	var view := _view(12)
	gear.present(view,origin)
	if not _check(gear._review._rings[0].has_focus() and gear._equip.disabled,"вход к выбору руки"): return false
	if hand == 13: _key(KEY_RIGHT)
	_key(KEY_ENTER)
	if not _check(gear._review._left.id == str(hand+1) and gear._review._right.id == TARGET
			and gear._equip.has_focus(),"одноимённая находка и нужное кольцо"): return false
	_key(KEY_ENTER)
	if not _check(commands == [{"op":"equip","key":"item-"+TARGET,"slot":hand}],"подтверждение из главы"): return false
	commands.clear()
	view.slots[hand].worn = _card(TARGET,hand,"1")
	view.rows.pop_back()
	view.erase("ring_find_compare")
	view.find_compare = {"hero_id":"1","focus_id":TARGET,"worn_id":TARGET,"items":[_stats(TARGET,"1",19)]}
	gear.present(view,origin)
	if not _check(gear._retry.has_focus() and gear._slot == hand and gear._review._right.id == TARGET,
			"надетое кольцо должно оставить фокус на возврате"): return false
	_key(KEY_ENTER)
	return _check(commands.pop_back() == "retry","возврат к этапу без боя")


func _stock_route() -> bool:
	var origin := {"run_id":"3","attempt_id":"4","hero_id":"1","item_id":TARGET,
		"difficulty":0,"route_id":0,"slots":["1","","","",""]}
	var view := _view(12)
	view.find_retry = origin.duplicate(true)
	gear.present(view,origin)
	if not _check(gear._retry.visible and not gear._hold.visible,"сравнение показывает только возврат"): return false
	if not _tap(gear._review._full): return false
	if gear._board.narrow and not _check(gear._board.inventory_tab and gear._active_row().has_focus()
			and gear._active_row()._item.id == TARGET, "Все вещи должны открыть сумку с фокусом на находке"): return false
	for width in [740,1280,740]:
		await _resize(width,1.25)
		if not _check(_visible(gear._retry) and gear._hold.visible == (width == 1280),
				"на общей позиции должно остаться только действие возврата"): return false
		if not _check(not gear._hold.visible or not _bounds(gear._hold).intersects(_bounds(gear._retry)),
				"управление удержанием не должно перекрывать возврат"): return false
	gear.present(_view(12))
	return _check(gear._hold.visible and not gear._retry.visible,"при обычном входе доступно удержание")


func _bag_ring(hand: int) -> bool:
	var view: Dictionary = JSON.parse_string(JSON.stringify(_view(hand)))
	view.merge({"metal":"0","message":"","code":"ready","pin_enabled":true})
	view.erase("focus_id")
	bag.begin(false,false)
	bag.heroes.present(home)
	bag._slot.select(hand+1)
	bag.present(view,home)
	bag._inspect(TARGET)
	if not _check(bag._filtered.size() == 2 and "Кольцо II" in bag._details.get_parsed_text(),
			"оба кольца должны быть доступны в каждом фильтре без дубликатов"): return false
	if not _tap(bag._gear): return false
	var saved: Dictionary = bag.forge_context()
	if not _check(commands.pop_back() == {"op":"bag_gear","key":"item-"+TARGET,"slot":hand},"вход из сумки"): return false
	bag.restore_context(saved)
	bag.present(view,home)
	var focused := root.gui_get_focus_owner()
	return _check(bag._slot.selected == hand+1 and focused.get_meta("item","") == TARGET,"возврат к той же вещи")


func _edge(point: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = down
	root.push_input(event,false)


func _backdrop() -> bool:
	if not _tap(gear._goal): return false
	var outside := _bounds(gear._slots[4]).get_center()
	if not _check(not _bounds(gear._choice.sheet).has_point(outside),"Нужна точка снаружи списка целей"): return false
	var inside := _bounds(gear._choice.heading).get_center()
	_edge(inside,true)
	_edge(outside,false)
	if not _check(gear._choice.visible,"внутри → снаружи не закрывает список"): return false
	_edge(outside,true)
	_edge(inside,false)
	if not _check(gear._choice.visible,"снаружи → внутри не закрывает список"): return false
	_mouse(outside)
	return _check(not gear._choice.visible and gear._goal.has_focus() and gear._catalog.filter == 0
		and gear._selected_id == TARGET and commands.is_empty(),"закрытие по фону без нажатия на вещь")


func _inventory() -> bool:
	if not gear._board.narrow: return true
	if not gear._board.inventory_tab and not _tap(gear._inventory_tab): return false
	return _check(gear._filter.is_visible_in_tree() and gear._sort.is_visible_in_tree() and not gear._equip.visible
			and not gear._board.pair.visible,"Сумка должна занять место сравнения")


func _menus() -> bool:
	var view := _view(12)
	gear.present(view)
	if not _tap(gear._fit_menu) or not _backdrop(): return false
	if not _tap(gear._goal): return false
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _check(gear._catalog.goal == 1 and gear._goal.has_focus() and gear.selected_item_id() == TARGET,
			"смена цели сохраняет номер и фокус"): return false
	_key(KEY_ESCAPE)
	if not _check(gear._fit_menu.has_focus() and not gear._fitting.visible,"закрытие панели подбора"): return false
	if not _inventory() or not _tap(gear._filter): return false
	await process_frame
	_key(KEY_END)
	await process_frame
	var bottom: Button = gear._choice.buttons.back()
	if not _check(bottom.has_focus() and _bounds(gear._choice.scroll).grow(2).encloses(_bounds(bottom)),
			"длинный список должен показывать выбранную строку"): return false
	_key(KEY_ESCAPE)
	if not _check(gear._filter.has_focus() and gear._catalog.filter == 0,"отмена фильтра"): return false
	if not _tap(gear._sort): return false
	_key(KEY_END)
	if not _check(gear._choice.buttons.back().text.strip_edges() == "По редкости","Последний порядок должен быть по редкости"): return false
	_key(KEY_UP)
	_key(KEY_ENTER)
	if not _check(gear._catalog.held == TARGET and gear._catalog.sort == 3,"удержание при сортировке"): return false
	if not _tap(gear._filter): return false
	_key(KEY_HOME)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _check(gear._catalog.held == "" and gear._catalog.rows.is_empty() and gear._equip.disabled,
			"отфильтрованную вещь нельзя надеть"): return false
	gear._choose(0,"filter")
	_key(KEY_END)
	return _check(gear._catalog.start > 0 and gear._active_row().has_focus(),"фокус на последней странице склада")


func _switch_hero() -> bool:
	var view := _view(12)
	gear.present(view)
	if not _tap(gear.heroes): return false
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _check(commands == [{"op":"select_hero","id":"2","page":"gear"}] and not gear._choice.visible,
			"выбор спутника отправляет только его номер"): return false
	commands.clear()
	gear.present(view)
	if not _tap(gear._party[1]): return false
	if not _check(commands.pop_back() == {"op":"select_hero","id":"2","page":"gear"},"быстрый выбор спутника"): return false
	var next := home.duplicate(true)
	next.hero_id = "2"
	gear.heroes.present(next)
	view.hero_id = "2"
	view.hero_name = "Герой 2"
	view.erase("focus_id")
	view.erase("find_compare")
	view.erase("ring_find_compare")
	view.fit_key = "companion"
	gear.present(view)
	if not _check(gear._board.member == 1 and gear._catalog.held == "" and gear._board.hero_name == "Герой 2",
			"после смены нельзя удерживать старый прогноз"): return false
	if not _tap(gear._fit_menu) or not _tap(gear._fit): return false
	gear.heroes.present(home)
	return _check(commands.pop_back() == {"op":"fit_preview","key":"companion","goal":"single","others":false},
			"прогноз по ключу выбранного спутника")


func _fit() -> bool:
	var view := _view(12)
	gear.present(view)
	if not _tap(gear._fit_menu) or not _tap(gear._others): return false
	if not _check(commands.pop_back() == {"op":"fit_preview","key":"fit","goal":"single","others":true},
			"для остальных запрошен только прогноз"): return false
	view.fit_offer = {"rows":[{"hero_name":"Спутник","slot":15,"before":"А","after":"Б"}],"reason":"","key":"offer"}
	gear.present(view)
	if not _check("Спутник" in gear._choice.list.get_child(0).text,"виден получатель подбора"): return false
	_key(KEY_ESCAPE)
	if not _check(commands.pop_back() == {"op":"gear"},"отмена без подтверждения"): return false
	view.erase("fit_offer")
	gear.present(view)
	if not _tap(gear._fit_menu) or not _tap(gear._fit): return false
	if not _check(not commands.pop_back().others,"подбор только для выбранного"): return false
	view.fit_offer = {"rows":[{"hero_name":"Герой","slot":2,"before":"А","after":"Б"}],"reason":"","key":"fresh"}
	gear.present(view)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	if not _check(commands.pop_back() == {"op":"confirm","key":"fresh"},"подтверждение по новому ключу"): return false
	view.erase("fit_offer")
	view.undo_fit_key = "undo"
	gear.present(view)
	gear._hover(1)
	if not _check(gear._undo.has_focus() and not gear._board.result.is_empty(),"прогноз не должен перекрыть итог"): return false
	_key(KEY_ENTER)
	return _check(commands.pop_back() == {"op":"undo_fit","key":"undo"},"отмена применённой замены")


func _run() -> void:
	for id in ["1","2","3"]:
		home.heroes.append({"id":id,"level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой "+id})
	for width in [740,1280]:
		await _resize(width,1.25)
		bag = Bag.new()
		root.add_child(bag)
		bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bag.requested.connect(commands.append)
		for hand in [12,13]:
			if not _check(_bag_ring(hand),"склад · "+str(hand)): return
		bag.free()
		gear = Gear.instantiate()
		root.add_child(gear)
		gear.heroes.present(home)
		gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
		gear.trial_requested.connect(func(key): commands.append(gear.item_request(key,"trial")))
		gear.loadout_requested.connect(commands.append)
		gear.close_requested.connect(func(): commands.append("close"))
		gear.retry_requested.connect(func(): commands.append("retry"))
		for hand in [12,13]:
			for action in ["equip","trial"]:
				if not _check(_select_ring(hand,action),"выбор руки"): return
			if not _chapter_ring(hand): return
		if not await _menus() or not _switch_hero() or not _fit(): return
		if not await _stock_route(): return
		gear.free()
		await process_frame
	print("WARDROBE_OK")
	quit(0)
