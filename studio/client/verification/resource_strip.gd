extends "res://verification/desktop_click.gd"

const Bar := preload("res://studio/desktop/resources/strip.gd")
const Ledger := preload("res://studio/desktop/ledger.gd")
const SCREENS := [Vector2i(740,720), Vector2i(1280,720), Vector2i(1710,1040)]
var requested := []


func _projection() -> bool:
	var empty := Ledger.new({"metal":"0"})
	if not _check(empty.stocks.gold == "" and empty.stocks.metal == "0" and not empty.stocks.has("alloy"),
			"пропуск поля должен отличаться от нуля"): return false
	if not _check(empty.hint("alloy").contains("Закрыто") and empty.hint("alloy").contains("мастерской"),
			"закрытая мастерская должна объяснять доступность сплава"): return false
	var data := Ledger.new({"lands":{"plots":[{"key":"stone","stock":"0","rate":"10",
		"name":"Каменоломня","index":1,"owned":true}]}})
	return _check(data.hint("stone").contains("Камень  0 · +10/мин") and data.hint("wood").contains("Планируется")
			and not data.hint("wood").contains("/мин"), "доход должен принадлежать только своей земле")


func _bounds(bar: Bar, screen: Vector2i) -> bool:
	var canvas := bar.get_viewport().get_final_transform()
	var count := 0
	var earlier := Rect2()
	for button: Button in bar.buttons():
		if not button.visible: continue
		var rect := button.get_rect()
		if not _check(bar.get_rect().encloses(rect.grow(3)) and not earlier.intersects(rect)
				and (canvas * rect).size.y >= 39.99, "границы кнопки " + button.name + str(rect)): return false
		earlier = rect
		if button in bar.cells.values(): count += 1
		var regions := []
		for child in button.get_children():
			if not child is Control or not child.visible: continue
			var area: Rect2 = child.get_rect()
			if not _check(Rect2(Vector2.ZERO, button.size).grow(1).encloses(area),
					"поле %s %s · %s в %s" % [button.name,child.name,area,button.size]): return false
			if child is Label:
				if not _check(Bar._width(child, child.text) <= area.size.x + 1,
						"подпись %s в %s" % [child.text, area]): return false
			for previous: Rect2 in regions:
				if not _check(not area.grow(-1).intersects(previous), "пересечение %s · %s и %s" % [
					button.name,area,previous]): return false
			regions.append(area)
	print("RESOURCE_STRIP ", screen, " ", bar.get_window().content_scale_factor, " ", count)
	return _check(count >= (10 if screen.x == 1710 else 8 if screen.x == 1280 else 2),
			"должно помещаться достаточно ресурсов")


func _land_links(bar: Bar) -> bool:
	bar.land_requested.connect(func(index): requested.append(index))
	bar.present({})
	_tap(_pixel(bar.lands))
	if not _check(requested == [-1], "без данных кнопка земель должна передавать общий вход"): return false
	bar.present({"lands":{"plots":[{"key":"wood","index":0,"stock":"0","rate":"0"}]}})
	_tap(_pixel(bar.cells.wood))
	return _check(requested == [-1,0], "клик должен передать индекс из снимка")


func _large(bar: Bar, dims: Vector2i) -> bool:
	var value := "18446744073709551615"
	var row := {"id":"1","title":"Источник","per_minute":"-9007199254740993"}
	bar.present({"gold":value, "metal":"1234567", "yard":{"flows":{"gold":[row],"metal":[row]}},
		"lands":{"plots":[{"key":"wood","index":0,"stock":value,"rate":"5"}]}})
	await process_frame
	if not _bounds(bar, dims): return false
	if not _check(bar.amounts.gold.text.begins_with("≈") and bar.cells.gold.tooltip_text.contains(Ledger.exact(value)),
			"для u64 должны остаться признак сокращения и точное число"): return false
	bar.pins.assign(["alloy","herbs","silver_ore","gold_ore","ink"])
	bar.arrange()
	await process_frame
	if not _bounds(bar, dims): return false
	bar.pins.clear()
	return true


func _inputs(home: Control) -> bool:
	var panel = home._ledger
	var bar: Bar = panel.bar
	_tap(_pixel(bar.all))
	if not _check(panel.visible and panel.body.get_parsed_text().contains("Чернила  —")
			and panel.body.get_parsed_text().contains("Планируется"), "должен открыться полный список"): return false
	for key in ["ink","food","herbs","wheat"]:
		panel._choose(Ledger.NAMES.keys().find(key)+1)
		_tap(_pixel(panel._pin))
	_key(KEY_ESCAPE)
	return _check(bar.all.has_focus() and bar.order().slice(0,5) == ["gold","ink","food","herbs","wheat"],
			"четыре закрепления должны менять порядок и возвращать фокус")


func _gallery() -> bool:
	var gallery := preload("res://studio/design/gallery.gd").new()
	root.add_child(gallery)
	var bar := Bar.new()
	gallery.set_resources(bar)
	bar.present({"gold":"0"})
	for i in 4: await process_frame
	var fits := _check(bar.cells.gold.visible and bar.get_rect().encloses(bar.all.get_rect())
			and bar.get_rect().encloses(bar.cells.gold.get_rect()), "в галерее должен помещаться автономный экземпляр")
	gallery.free()
	return fits


func _run() -> void:
	if not _projection() or not await _start(): return
	var home = game.get_node("Home")
	var panel = home._ledger
	var bar: Bar = panel.bar
	for dims: Vector2i in SCREENS:
		root.size = dims
		for factor: float in [1.0,1.25]:
			root.content_scale_factor = factor
			for i in 4: await process_frame
			_tap(_pixel(home._menu))
			if not _check(bar.is_visible_in_tree(), "полоса запасов должна открыться из меню"): return
			if not _bounds(bar, dims): return
			if not _check(bar.guard_count.text == "В карауле 0" and not bar.rates.gold.visible,
					"на новом дворе должны быть видны данные караула без пустого потока"): return
			var sample := Bar.new()
			sample.unit = bar.unit
			sample.size = bar.size
			root.add_child(sample)
			if not await _large(sample, dims): return
			if dims.x == 1710 and factor == 1.0 and not _land_links(sample): return
			sample.free()
			_tap(_pixel(bar.cells.gold))
			if not _check(panel.visible and panel.body.get_parsed_text().begins_with("Золото  " + Ledger.exact(game.snapshot.gold)),
					"нажатие должно открыть точное число"): return
			_key(KEY_ESCAPE)
			if not _check(bar.cells.gold.has_focus(), "фокус должен вернуться к ресурсу"): return
			_key(KEY_ESCAPE)
			if not await _store(home): return
	_tap(_pixel(home._menu))
	if not _inputs(home) or not await _gallery(): return
	print("RESOURCE_STRIP_OK")
	quit(0)
