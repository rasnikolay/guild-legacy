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
	for count in [1,3,4,80]:
		page.home={"heroes":[]}
		for id in range(1,count+1):
			page.home.heroes.append({"id":str(id),"name":"Участник","level":1})
		var key := "Gear%d"%count
		page._open("Party","",key)
		await process_frame
		await process_frame
		if not _focused(key):
			push_error("Последняя строка %d"%count)
			quit(1)
			return
		page._remember_party()
		page.modal.close()
		page.home.heroes.back().busy_reason="Занят"
		page._open("Party","",key)
		await process_frame
		await process_frame
		if not _focused(key):
			quit(1)
			return
		var event := InputEventKey.new()
		event.pressed=true
		event.keycode=KEY_TAB
		page.modal._input(event)
		if root.gui_get_focus_owner()!=page.modal.x_button:
			quit(1)
			return
		event.keycode=KEY_ESCAPE
		page.modal._input(event)
		if page.modal.visible or not open.has_focus():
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
