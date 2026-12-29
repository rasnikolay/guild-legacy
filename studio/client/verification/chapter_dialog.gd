extends "res://verification/loot_route.gd"

const WINDOWS := [Vector2i(740,720),Vector2i(1280,720),Vector2i(1440,900),Vector2i(1920,1080)]
var sample := preload("res://studio/chapters/page.gd").new()


func _button_edge(at: Vector2, down: bool, cancel := false) -> void:
	var e := InputEventMouseButton.new()
	e.position=at
	e.global_position=at
	e.button_index=MOUSE_BUTTON_LEFT
	e.pressed=down
	e.canceled=cancel
	root.push_input(e,false)


func _touch(at: Vector2, down: bool, index: int) -> void:
	var e := InputEventScreenTouch.new()
	e.position=at
	e.index=index
	e.pressed=down
	root.push_input(e,false)


func _mixed(dialog: Control) -> bool:
	var edge := _bounds(dialog.sheet).position+Vector2(0,100)
	var outside := edge-Vector2(2,0)
	var inside := edge+Vector2(2,0)
	for points in [[outside,inside],[inside,outside]]:
		_button_edge(points[0],true)
		_button_edge(points[1],false)
		if not _check(dialog.visible,"пересечение края панели"): return false
	_button_edge(outside,true)
	_button_edge(outside,false,true)
	if not _check(dialog.visible,"отмена на подложке"): return false
	_button_edge(outside,true)
	var drag := InputEventMouseMotion.new()
	drag.button_mask=MOUSE_BUTTON_MASK_LEFT
	drag.position=inside+Vector2(26,0)
	root.push_input(drag,false)
	_button_edge(outside,false)
	if not _check(dialog.visible,"перетаскивание и возврат"): return false
	_touch(outside,true,1)
	_touch(outside,false,2)
	_touch(outside,false,1)
	if not _check(dialog.visible,"разные касания"): return false
	_button_edge(outside,true)
	_touch(outside,false,3)
	_button_edge(outside,false)
	return _check(dialog.visible,"мышь и касание")


func _window() -> bool:
	var opener: Button=sample.labels.get_node("Loot")
	var dialog := sample.modal
	if not _check(_visible(opener),"кнопка находок"): return false
	# При 125 % на высоком окне центр кнопки может попасть под край панели.
	var button := _bounds(opener)
	var point := button.get_center()+Vector2(0,button.size.y/4)
	_mouse(point)
	await process_frame
	if not _check(dialog.visible and not _bounds(dialog.sheet).has_point(point),"кнопка под подложкой"): return false
	var first: Button=dialog.sheet.get_node("Item0")
	if not _check(first.has_focus(),"фокус первой находки"): return false
	_mouse(point,true)
	if not _check(dialog.visible and first.has_focus(),"двойной щелчок скрыл находки · %s × %s"%[root.size,root.content_scale_factor]): return false
	if not _mixed(dialog): return false
	_mouse(point)
	if not _check(not dialog.visible and opener.has_focus(),"новый одиночный щелчок снаружи"): return false
	_key(KEY_ENTER)
	if not _check(dialog.visible and dialog.sheet.get_node("Item0").has_focus(),"повторное открытие клавиатурой"): return false
	_key(KEY_TAB)
	if not _check(dialog.sheet.get_node("Item1").has_focus(),"фокус в списке"): return false
	_key(KEY_ESCAPE)
	return _check(not dialog.visible and opener.has_focus(),"Esc вернул фокус к находкам")


func _run() -> void:
	if not await _start() or not await _prepare(): return
	# Отдельная страница без отправки команд. Одинаковый итог при любом профиле.
	var source = game.get_node("Chapters")
	var result: Dictionary=source.view.duplicate(true)
	source.hide()
	result.cleared=10
	result.goal=11
	result.receipt.first=false
	result.receipt.last.stage=10
	result.receipt.wins=5
	result.receipt.loot=[]
	for i in 3:
		result.receipt.loot.append({"item_id":str(i+1),"title":"Образец","stage":10,"win":i+2})
	root.add_child(sample)
	sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sample.present(result,source.home)
	for dims in WINDOWS:
		for zoom in [1.0,1.1,1.25]:
			root.size=dims
			root.content_scale_factor=zoom
			for i in 5: await process_frame
			if not _check(root.size==dims,"физическое окно") or not await _window(): return
	sample.free()
	print("CHAPTER_DIALOG_OK")
	quit(0)
