extends "res://verification/wardrobe.gd"

const Cards := preload("res://r02/gear/card_data.gd")


func _run() -> void:
	for id in ["1","2","3"]:
		home.heroes.append({"id":id,"level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой "+id})
	await _resize(1280,1.25)
	bag = Bag.new()
	root.add_child(bag)
	bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bag.requested.connect(commands.append)
	for hand in [12,13]:
		if not _check(_bag_ring(hand),"склад · "+str(hand)): return
	for number in ["12",12.5,null,false,16]:
		if not _check(not Cards.valid_slot(number), "Недопустимый номер"): return
		bag._rows[TARGET].slot = number
		bag._open_gear()
		if not _check(commands.is_empty(), "Недопустимая команда"): return
	for number in [1,12]:
		bag._rows[TARGET].slot = number
		bag._rows[TARGET].owner_id = "1" if number == 12 else ""
		bag._pending = false
		bag._open_gear()
		if not _check(commands.pop_back() == {"op":"bag_gear","key":"item-"+TARGET}, "Место не выбирается"): return
	var row := {"color":"#96caff"}
	if not _check(Cards.tier(row) == 3, "Прежняя палитра"): return
	row.quality_key = "green"
	if not _check(Cards.tier(row) == 2, "Ключ важнее цвета"): return
	row.quality_key = "unknown"
	if not _check(Cards.tier(row) == 0, "Неподдерживаемое качество"): return
	bag.free()
	print("GL_BAG_JSON_OK")
	quit(0)
