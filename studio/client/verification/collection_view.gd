extends "res://verification/wardrobe.gd"

# Условные снимки с нетипичными значениями и двумя одинаковыми видами.
# Результат Stats преднамеренно нельзя восстановить из пары и базы вещи.
const Collection := preload("res://r02/gear/collection.gd")
const Rewards := preload("res://studio/chapters/rewards.gd")

class Preview extends Control:
	var view := {}


func _fixture() -> Dictionary:
	var a := {"code":11,"index":1,"family":1,"name":"Образец","stage":50,"slot":8}
	var b := {"code":12,"index":2,"family":1,"name":"Образец","stage":60,"slot":9}
	var empty := {"single":0,"group":0,"health":0}
	var bonus := {"single":9,"group":0,"health":0}
	var before := {"bonus":empty,"stats":{"single":11,"group":14,"health":33},
		"families":[{"family":1,"name":a.name,"count":1,"worn":[a],"missing":[b],"next_bonus":bonus}]}
	var after := {"bonus":bonus,"stats":{"single":21,"group":15,"health":34},
		"families":[{"family":1,"name":a.name,"count":2,"worn":[a,b],"missing":[]}]}
	var item := _card("53",9)
	item.merge({"part":b,"pair_bonus":bonus,"collection_change":{"before":before,"after":after},
		"score":{"before":"5","after":"55","delta":"+50","tone":"gain","hint":"Проверка"}})
	item.name = "Наручи"
	return JSON.parse_string(JSON.stringify(item))


func _fits(panel: Control) -> bool:
	for label: Label in panel.find_children("*","Label",true,false):
		if not label.is_visible_in_tree() or label.text.is_empty(): continue
		var area := _bounds(label)
		var font := label.get_theme_font("font")
		var points := label.get_theme_font_size("font_size")
		var fits := label.get_line_count() <= label.get_visible_line_count()
		if label.autowrap_mode == TextServer.AUTOWRAP_OFF:
			fits = font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x <= label.size.x
		if not _check(fits and Rect2(Vector2.ZERO,root.size).grow(1).encloses(area),
				"подпись за границей · %s · %s" % [label.name,area]): return false
	return true


func _replacement(item: Dictionary) -> bool:
	var ordinary := _card("55",9,"1")
	ordinary.name = item.name
	var pair = gear._board.pair
	pair.present(9,item.name,ordinary,item,true,gear._board.text_scale,item.collection_change.before)
	if not _check(pair.get_node("BagQuality").text == "Образец · часть 2"
			and pair.get_node("WornQuality").text == "Без комплекта"
			and "+9" in pair.get_node("Collection").text and "2/2" in pair.get_node("Collection").text,
			"имя и бонус только у отмеченной вещи"): return false
	for i in 3:
		if not _check(pair.get_node("BagValue"+str(i)).text == ["21","15","34"][i]
				and pair.get_node("WornValue"+str(i)).text == ["11","14","33"][i],
				"итог должен уже учитывать действующее свойство"): return false
	if not _fits(pair): return false
	var swap: Dictionary = item.collection_change
	var duplicate := item.duplicate(true)
	duplicate.id = "54"
	duplicate.collection_change = {"before":swap.after,"after":swap.after}
	pair.present(9,item.name,item,duplicate,true,gear._board.text_scale,swap.after)
	if not _check(pair.get_node("Collection").text=="Образец 2/2 · эффект сохранится",
			"дубль не должен давать повторную прибавку"): return false
	ordinary.collection_change = {"before":swap.after,"after":swap.before}
	pair.present(9,item.name,item,ordinary,true,gear._board.text_scale,swap.after)
	if not _check("−9" in pair.get_node("Collection").text and "1/2" in pair.get_node("Collection").text,
			"обычная вещь должна снимать бонус"): return false
	ordinary.erase("collection_change")
	pair.present(9,item.name,ordinary,{},false,gear._board.text_scale)
	return _check(not pair.get_node("Collection").visible and pair.get_node("WornQuality").text == ordinary.quality,
			"старый снимок без комплекта не должен оставлять прошлую метку")


func _preview(item: Dictionary) -> bool:
	var previous := root.content_scale_size
	var width := clampi(root.size.x,740,1280)
	var factor := maxf(1.0,maxf(740.0/width,0.8)*root.content_scale_factor)
	root.content_scale_size = Vector2i(width*factor,720*factor)
	var page := Preview.new()
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.view.collection = item.collection_change.before
	var board := Control.new()
	var source := Button.new()
	var modal := preload("res://studio/chapters/dialog.gd").new()
	page.add_child(board)
	board.add_child(source)
	page.add_child(modal)
	var row := {"title":"Наручи · Атака +1","first_pct":0,"repeat_pct":19,
		"item":{"kind":item.name,"slot":item.slot,"part":item.part,"stat":item.stat,
			"power":1,"quality":"Редкая","pair_bonus":item.pair_bonus}}
	var plain := row.duplicate(true)
	plain.item.erase("part")
	Rewards.forecast(modal,[plain,plain,row],source,board,"II–20",true)
	modal.sheet.get_node("Icon2").pressed.emit()
	await process_frame
	if not _check(not modal.sheet.has_node("Part0") and modal.sheet.has_node("Part2")
			and "II–20" in modal.card.get_node("Part").text and "+9" in modal.card.get_node("Condition").text
			and "19 %" in modal.card.get_node("Odds").text,"прогноз из одной строки"): return false
	if not _fits(modal.sheet) or not _fits(modal.card): return false
	modal.card.dismiss()
	page.view.clear()
	row.item.erase("pair_bonus")
	modal.sheet.get_node("Icon2").pressed.emit()
	if not _check(modal.card.get_node("Condition").text=="Наденьте обе части на одного героя",
			"без прогноза эффекта не должно быть выдуманной величины или прогресса"): return false
	page.free()
	root.content_scale_size = previous
	return true


func _run() -> void:
	var item := _fixture()
	if not _check("II–20" in Collection.summary(item.collection_change.before),"доступный источник"): return
	var hidden: Dictionary = item.collection_change.before.duplicate(true)
	hidden.families[0].missing.clear()
	if not _check("II–20" not in Collection.summary(hidden),"без источника не подставлять этап"): return
	for width in [740,1280,1600]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			gear = Gear.instantiate()
			root.add_child(gear)
			gear.present(_view(12))
			await process_frame
			if not _replacement(item): return
			gear.free()
			if not await _preview(item): return
	print("COLLECTION_VIEW_OK")
	quit(0)
