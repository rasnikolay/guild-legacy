extends "res://verification/wardrobe.gd"

const NAMES := [
	"Искусственный пример длинного имени героя для проверки доступности надписей",
	"Длинное имя первого кольца из набора для проверки переноса строки",
	"Длинное имя второго кольца из набора для проверки полного сравнения"
]


func _hover_label(label: Label) -> bool:
	var start := _bounds(label).get_center()
	var focus := root.gui_get_focus_owner()
	var motion := InputEventMouseMotion.new()
	motion.position = start
	motion.global_position = start
	root.push_input(motion,false)
	if not _check(root.gui_get_hovered_control() == label and label.mouse_filter == Control.MOUSE_FILTER_PASS,
			"длинная подпись должна получать наведение"): return false
	await create_timer(0.65).timeout
	var tooltip: Label
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for node in window.find_children("*","Label",true,false):
			if node.text == label.text:
				tooltip = node
				if label.text == NAMES[0]:
					print("HINT ",root.get_visible_rect().size," ",window.position," ",window.size," ",tooltip.get_line_count())
				if not _check(Rect2i(root.get_visible_rect()).encloses(Rect2i(window.position,window.size)),
						"подсказка должна помещаться в окно"): return false
	if not _check(tooltip != null and tooltip.get_line_count() > 1
			and tooltip.get_visible_line_count() == tooltip.get_line_count() and tooltip.size.x <= 360,
			"подсказка должна показывать полный текст с переносом"): return false
	_mouse(start)
	return _check(gear._review.visible and commands.is_empty() and focus.has_focus(),
			"подсказка не должна перехватывать действия или фокус")


func _run() -> void:
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.loadout_requested.connect(commands.append)
	gear.equip_requested.connect(func(key): commands.append(gear.item_request(key,"equip")))
	gear.close_requested.connect(func(): commands.append("close"))
	var origin := {"stage":10,"hero_id":"1","item_id":TARGET,"win":1}
	var view := _view(12)
	view.hero_name = NAMES[0]
	view.slots[12].worn.name = NAMES[1]
	view.rows.back().name = NAMES[2]
	for hand in [12,13]:
		for item in view.slots[hand].items:
			if item.id == TARGET: item.name = NAMES[2]
	for width in [740,1280]:
		for zoom in [1.25,1.0]:
			await _resize(width,zoom)
			gear.present(view,origin)
			await process_frame
			var count := 0
			for label: Label in gear._review._labels.get_children():
				if label.text.split("  ")[0] not in NAMES: continue
				if not await _hover_label(label): return
				count += 1
			if not _check(count == 3,"нужны имя героя и обе вещи"): return
			if not _tap(gear._review._rings[0]) or not _check(gear._equip.has_focus() and commands.is_empty(),
					"действие после подсказки"): return
	gear.free()
	print("GEAR_TOOLTIP_OK")
	quit(0)
