extends "res://verification/wardrobe.gd"


func _run() -> void:
	root.size = Vector2i(1710,1040)
	home.heroes.append({"id":"1","level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой"})
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.heroes.present(home)
	gear.forge_requested.connect(func(key): commands.append(gear.item_request(key,"forge")))
	for hand in [12,13]:
		gear.present(_view(12))
		await process_frame
		if not _tap(gear._rings[hand-12]): return
		if not _tap(gear._forge): return
		if not _check(commands == [{"op":"forge","key":"item-"+TARGET,"slot":hand}],"позиция сравнения в кузнице"): return
		commands.clear()
		gear.show_error("Отклонено")
	gear.free()
	print("GL_FORGE_SLOT_OK")
	quit(0)
