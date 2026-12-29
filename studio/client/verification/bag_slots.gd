extends "res://verification/wardrobe.gd"

const Collection := preload("res://r02/gear/collection.gd")


func _side(count: int, hit: int) -> Dictionary:
	var bonus := {"single":2 if count == 2 else 0,"group":0,"health":0}
	return {"bonus":bonus,"stats":{"single":hit,"group":hit,"health":30},
		"families":[{"family":1,"name":"Пример","count":count,"bonus":bonus,"max_threshold":2}]}


func _cases() -> Array:
	var base: Dictionary = _view(12).rows.back()
	var gain := base.duplicate(true)
	gain.part = {"family":1,"name":"Пример","index":2}
	for i in 2:
		gain.ring_comparisons[i].collection_change = {"before":_side(1,10),"after":_side(2,13 if i == 0 else 10)}
	gain.collection_change = gain.ring_comparisons[0].collection_change
	var loss := base.duplicate(true)
	loss.ring_comparisons[1].collection_change = {"before":_side(2,10),"after":_side(1,7)}
	return [gain,loss,base]


func _run() -> void:
	root.size = Vector2i(1710,1040)
	home.heroes.append({"id":"1","level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой"})
	bag = Bag.new()
	root.add_child(bag)
	bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bag.requested.connect(commands.append)
	for item: Dictionary in _cases():
		for filter_index in [14,13,0]:
			var view := {"rows":[item],"metal":"0","message":"","code":"ready","pin_enabled":true}
			bag.begin(false,false)
			bag.heroes.present(home)
			bag._slot.select(filter_index)
			bag.present(view,home)
			bag._inspect(item.id)
			await process_frame
			var text: String = bag._details.get_parsed_text()
			for hand: Dictionary in item.ring_comparisons:
				var label: String = Collection.SLOTS[int(hand.slot)] + " · "
				if not _check(text.contains(label + "№"+hand.worn_id),"номер для каждой позиции"): return
				var section := text.get_slice(label,1).get_slice(Collection.SLOTS[13] + " · ",0)
				if hand.has("collection_change"):
					var details := Collection.describe_change(hand,true)
					if not _check(not details.is_empty() and section.contains(details) and section.contains(Collection.totals(hand)),"порог и значения позиции"): return
				elif not _check(section.contains(str(hand.comparison[0].after)),"прямое сравнение"): return
			var expected := {"op":"forge","key":item.key}
			if filter_index != 0: expected.slot = filter_index-1
			if not _tap(bag._forge): return
			if not _check(commands.pop_back() == expected,"позиция при прямом входе"): return
			var saved: Dictionary = bag.forge_context()
			bag.restore_context(saved)
			bag.present(view,home)
			if not _check(bag._selected == item.id and bag._slot.selected == filter_index,"возврат к фильтру"): return
			bag.pick_for_forge()
			bag._slot.select(0)
			bag._cancel_picker()
			if not _check(commands.pop_back() == expected,"отмена выбора и возврат в кузницу"): return
	bag.free()
	print("GL_BAG_SLOTS_OK")
	quit(0)
