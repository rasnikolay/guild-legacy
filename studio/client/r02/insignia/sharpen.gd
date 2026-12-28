extends Panel

const Opening := preload("res://r02/insignia/opening.gd")
var button := Button.new()
var item_id := ""
var _price := Label.new()
var _single := Opening.new()
var _group := Label.new()
var _strike := Label.new()
var _choices: Array[Button] = []
var _offers := {}
var _leader := ""
var _enabled := false


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#18303a")
	add_theme_stylebox_override("panel", style)
	_place(_price, Rect2(16, 6, 350, 104))
	_place(_single, Rect2(380, 6, 560, 66))
	_place(_group, Rect2(380, 2, 560, 74))
	_place(_strike, Rect2(380, 76, 560, 32))
	_place(button, Rect2(956, 32, 228, 52))
	for i in 2:
		var choice := Button.new()
		_place(choice, Rect2(956 + 116 * i, 8, 112, 42))
		choice.toggle_mode = true
		choice.add_theme_font_size_override("font_size", 16)
		choice.pressed.connect(_select.bind(i))
		_choices.append(choice)
	button.text = "Открыть кузницу"
	button.add_theme_font_size_override("font_size", 17)
	_price.add_theme_color_override("font_color", Color("#ffda99"))
	_price.mouse_filter = MOUSE_FILTER_PASS
	_strike.add_theme_color_override("font_color", Color("#bdcfd2"))
	reset()


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	if node is Label:
		node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		node.add_theme_font_size_override("font_size", 16)


func reset() -> void:
	hide()
	item_id = ""
	_offers.clear()
	_leader = ""
	_enabled = false
	for choice in _choices:
		choice.hide()
		choice.tooltip_text = ""
		choice.set_pressed_no_signal(false)
	button.hide()
	_single.present({})
	_group.text = ""
	_price.text = ""
	_price.tooltip_text = ""
	_strike.text = ""


func present(view: Dictionary, room: int, enabled: bool, leader: String, preferred: String) -> void:
	reset()
	var options: Variant = view.get("sharpen_options", [view.get("sharpen")])
	if not options is Array or options.size() > 2:
		return
	var slots := []
	for offer in options:
		if not _available(offer, room):
			continue
		var slot: String = offer.get("slot", "blade" if not view.has("sharpen_options") else "")
		if slot not in ["blade", "gloves"] or slot in slots or _offers.has(offer.item_id):
			reset()
			return
		var choice := _choices[slots.size()]
		choice.text = "Клинок" if slot == "blade" else "Перчатки"
		choice.tooltip_text = "%s · №%s" % [offer.get("title", choice.text), offer.item_id]
		_offers[offer.item_id] = offer
		slots.append(slot)
	if _offers.is_empty():
		return
	_enabled = enabled
	_leader = leader
	for choice in _choices:
		choice.visible = _offers.size() == 2
	button.position.y = 56 if _offers.size() == 2 else 32
	select_item(preferred)
	show()


func select_item(id: String) -> void:
	if not _offers.is_empty():
		_select(maxi(0, _offers.keys().find(id)))


static func _available(offer: Variant, room: int) -> bool:
	if not offer is Dictionary or not offer.get("item_id") is String or offer.item_id.is_empty():
		return false
	if not offer.get("before") is Dictionary or not offer.get("after") is Dictionary:
		return false
	if not offer.has_all(["level", "next_level", "gold", "metal", "affordable", "missing_gold", "missing_metal"]):
		return false
	if not offer.before.has_all(["opening", "shielded"]) or not offer.after.has_all(["opening", "shielded"]):
		return false
	if not _valid(offer.before.opening, room) or not _valid(offer.after.opening, room):
		return false
	var a: Dictionary = offer.before.opening
	var b: Dictionary = offer.after.opening
	if a.remaining.size() != b.remaining.size():
		return false
	for i in a.remaining.size():
		if a.remaining[i].id != b.remaining[i].id:
			return false
	return true


func _select(index: int) -> void:
	if index >= _offers.size():
		return
	_single.present({})
	_group.text = ""
	item_id = ""
	button.hide()
	for i in _choices.size():
		_choices[i].set_pressed_no_signal(i == index)
	var offer: Dictionary = _offers.values()[index]
	var a: Dictionary = offer.before.opening
	var b: Dictionary = offer.after.opening
	var values := PackedStringArray()
	for i in a.remaining.size():
		var old: Dictionary = a.remaining[i]
		var new_row: Dictionary = b.remaining[i]
		values.append("№%d  %d→%d" % [old.id, old.hp, new_row.hp])
	_group.visible = values.size() > 1
	if _group.visible:
		_group.text = "Прогноз после залпа · зал %d · щит %d → %d\nЗдоровье  %s" % [
			a.room, a.shield, b.shield, "   ".join(values)]
		var first := Opening.first(a, _leader)
		var next := Opening.first(b, _leader)
		if not first.is_empty() and not next.is_empty():
			var changes := PackedStringArray()
			for i in 2:
				var target: Dictionary = first.remaining[i]
				changes.append("№%d  %d→%d" % [target.id, target.hp, next.remaining[i].hp])
			var heading := "Прогноз · здоровье до и после заточки"
			if first.remaining == next.remaining and a.remaining == b.remaining:
				heading = "Здоровье целей не изменится от заточки"
				changes = PackedStringArray([Opening.pair_hp(first.remaining)])
				values = PackedStringArray([Opening.pair_hp(a.remaining)])
			_group.text = "%s\nШаг %d    %s\nВесь залп    %s" % [
					heading, first.tick, "   ".join(changes), "   ".join(values)]
	elif not _single.present(a, b):
		return
	_strike.text = "Обычный удар по цели со щитом · %d → %d" % [offer.before.shielded, offer.after.shielded]
	item_id = offer.item_id
	_price.text = "%s №%s · +%d → +%d\nЦена · %d золота, %d металла" % [
		_choices[index].text, item_id, offer.level, offer.next_level, offer.gold, offer.metal]
	if not offer.affordable:
		_price.text += "\nНе хватает · %d золота, %d металла" % [offer.missing_gold, offer.missing_metal]
	elif offer.get("balance_after") is Dictionary and offer.balance_after.has_all(["gold", "metal"]):
		_price.text += "\nОстанется · %s золота, %s металла" % [offer.balance_after.gold, offer.balance_after.metal]
	_price.tooltip_text = _choices[index].tooltip_text + "\n" + _price.text
	button.visible = _enabled


static func _valid(opening: Variant, room: int) -> bool:
	if not opening is Dictionary or opening.get("room") != room or not opening.get("remaining") is Array:
		return false
	var seen := []
	var shield := 0
	for row in opening.remaining:
		if not row is Dictionary or not row.has_all(["id", "hp", "shield"]) or row.id in seen:
			return false
		if row.hp < 0 or row.shield < 0:
			return false
		seen.append(row.id)
		shield += int(row.shield)
	return not seen.is_empty() and seen.size() <= 5 and opening.get("shield") == shield
