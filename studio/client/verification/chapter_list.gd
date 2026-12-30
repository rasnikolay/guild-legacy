extends SceneTree

const Page := preload("res://studio/chapters/page.gd")
const Land := preload("res://studio/chapters/land.gd")
var page := Page.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size=Vector2i(1710,1040)
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	for i in 20:
		if not Land.complete_area(i):
			push_error("Описание участка %d"%i)
			quit(1)
			return
	if Land.complete_area(20,{20:{}}) or Land.complete_area(0,{0:{}}):
		quit(1)
		return
	page.board.show()
	var open := Button.new()
	open.name="Party"
	page.labels.add_child(open)
	page.view={"chapter":1,"capacity":3,"line":[1],"recruits":[],"heroes":[]}
	var commands := []
	page.requested.connect(func(data): commands.append(data))
	var event := InputEventKey.new()
	event.pressed=true
	event.keycode=KEY_TAB
	for count in [1,3,4,80]:
		page.home={"heroes":[]}
		for id in range(1,count+1):
			page.home.heroes.append({"id":str(id),"name":"Участник","level":1})
		var key := "Gear%d"%count
		page._open("Party")
		await process_frame
		await process_frame
		event.keycode=KEY_TAB
		for id in range(1,count+1):
			if id>1: page.modal._input(event)
			var gear := root.gui_get_focus_owner()
			if not gear or str(gear.name)!="Gear%d"%id or not gear.accessibility_name.ends_with("№%d"%id) \
					or (count>1 and not gear.text.ends_with("№%d"%id)):
				quit(1)
				return
			if id>1 and id<count: page.modal._input(event)
		await process_frame
		await process_frame
		if not _focused(key):
			push_error("Последняя строка %d"%count)
			quit(1)
			return
		root.gui_get_focus_owner().pressed.emit()
		if commands.pop_front()!={"op":"select_hero","id":str(count),"page":"gear"}:
			quit(1)
			return
		page._pending=false
		page.modal.close()
		var target := "Pick%d"%count if count>1 else key
		page._open("Party","",target)
		await process_frame
		await process_frame
		if not _focused(target):
			quit(1)
			return
		page._remember_party()
		page.modal.close()
		page.home.heroes.back().busy_reason="Занят"
		page._open("Party","",target)
		await process_frame
		await process_frame
		if not _focused(key):
			quit(1)
			return
		page.modal._input(event)
		if root.gui_get_focus_owner()!=page.modal.x_button:
			quit(1)
			return
		event.keycode=KEY_ESCAPE
		page.modal._input(event)
		if page.modal.visible or not open.has_focus():
			quit(1)
			return
	# При изменении соседних строк старый индекс уже указывает на другого человека.
	page._open("Party","","Pick40")
	await process_frame
	await process_frame
	page._remember_party()
	page.modal.close()
	for i in [3,20,39]:
		page.home.heroes[i].busy_reason="Занят"
	page._open("Party","","Pick40")
	await process_frame
	await process_frame
	if not _focused("Gear40"):
		push_error("Фокус после изменения доступности")
		quit(1)
		return
	page.modal.close()
	if not _validated():
		push_error("Неполное описание")
		quit(1)
		return
	print("GL_CHAPTER_LIST_OK")
	quit(0)


func _focused(key: String) -> bool:
	var b := root.gui_get_focus_owner()
	if not b or str(b.name)!=key: return false
	var panel := page.modal.sheet
	var area := panel.get_node_or_null("Members") as Control
	return (area if area else panel).get_global_rect().encloses(b.get_global_rect())


func _validated() -> bool:
	for bad in [{"edges":[[[0,10]],[]]},{"edges":[[],[[0]]]},{"edges":[null,[]]}, {"edges":[[],[[0,"bad"]]]},
			{"pixels":Vector2(NAN,1)},{"stops":null},{"knots":"bad"}]:
		var data: Dictionary=Land.Panorama.Maps.MAPS[0].duplicate(true)
		data.merge(bad,true)
		if Land.complete_area(0,{0:data}): return false
	var broken: Dictionary=Land.Panorama.Maps.MAPS[0].duplicate(true)
	broken.knots[1]=Vector2(1,INF)
	return not Land.complete_area(0,{0:broken}) and not Land.complete_area(0,{0:null})
