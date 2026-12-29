extends "res://verification/loot_route.gd"

const Book := preload("res://studio/collections/journal.gd")
const Place := Book.Content


func _layout(book: Book) -> bool:
	var canvas := Rect2(Vector2.ZERO,root.size).grow(1)
	if not _check(canvas.encloses(_bounds(book.sheet)) and book.scroll.get_h_scroll_bar().max_value <= book.scroll.size.x+1,
			"горизонтальная граница журнала"): return false
	for node: Control in book.content.find_children("*","Control",true,false):
		if not node.is_visible_in_tree() or not (node is Label or node is Button): continue
		var points := node.get_theme_font_size("font_size")
		if not _check(root.get_final_transform().get_scale().y * points >= 15.99,"мелкий текст " + node.name): return false
		if node is Button:
			var width := node.get_theme_font("font").get_string_size(node.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
			if not _check(_bounds(node).size.y >= 39.99 and width <= node.size.x+1,"кнопка " + node.name): return false
		elif not _check(node.get_line_count() <= node.get_visible_line_count(),"не все строки видны " + node.name): return false
	return true


func _history(family: Dictionary) -> bool:
	var part: Dictionary = family.parts[0]
	part.stored = 0
	part.owners = []
	part.worn = false
	part.found = true
	if not _check(Place.locations(part,"1").contains("раньше"),"след после разбора"): return false
	part.found = false
	if not _check(Place.locations(part,"1").contains("не найдено"),"неизвестная часть"): return false
	part.can_repeat = false
	part.first_pct = 0
	if not _check(Place.source(part).contains("после победы"),"первое прохождение"): return false
	var hidden := part.duplicate()
	hidden.erase("stage")
	return _check(Place.source(hidden).is_empty(),"нет источника без данных")


func _names(family: Dictionary) -> bool:
	var part: Dictionary = family.parts[1]
	var hero := "Герой с очень длинным именем без сокращений"
	part.owners = [{"name":hero,"hero_id":"9007199254740993","count":1},{"name":hero,"hero_id":"1","count":2}]
	part.worn = true
	part.stored = 3
	var text := Place.locations(part,"1")
	return _check(text.contains("№9007199254740993") and text.contains("№1 ×2") and text.contains("складе ×3"),"тёзки и запас")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name()=="headless" and AudioServer.get_driver_name()=="Dummy"
			and home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME")==home
			and OS.get_user_data_dir().begins_with(home+"/"),"нужна изоляция"): return
	var area := Control.new()
	root.add_child(area)
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var entry := Button.new()
	area.add_child(entry)
	var book := Book.new()
	book.inspect(area,entry)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(home.path_join("journal.json")))
	var family: Dictionary = data.view.families[0]
	if not _history(family) or not _names(family): return
	data.view.hero_name = "ОченьДлинноеИмяВыбранногоГерояБезПробелов".repeat(2)
	family.name = "Учебный комплект с длинным названием".repeat(2)
	family.count = 5
	family.thresholds = [{"count":2,"bonus":{"single":2}},{"count":4,"bonus":{"health":4}},
		{"count":6,"bonus":{"group":7}},{"count":8,"bonus":{"health":11}}]
	book.receive(data)
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			root.content_scale_size = Vector2i(width,720)
			await _resize(width,scale)
			if not _layout(book): return
			_key(KEY_END)
			await process_frame
			if not _check(book.scroll.scroll_vertical>0,"прокрутка с клавиатуры"): return
			_key(KEY_HOME)
			_key(KEY_RIGHT)
			if not _check(book._index==1,"следующий комплект"): return
			_key(KEY_LEFT)
			if not _check(book._index==0,"предыдущий комплект"): return
	if not _check(book._parts.get_child(2).text.contains("за 6") and book._parts.get_child(3).text.contains("за 8"),"ближайший порог и следующий"): return
	var empty := data.duplicate(true)
	empty.view.families = []
	empty.view.found = 0
	book.receive(empty)
	if not _check(not book._families.visible and book._parts.get_child_count()==1,"пустой журнал"): return
	_key(KEY_ESCAPE)
	if not _check(entry.has_focus(),"возврат фокуса"): return
	print("Журнал · данные и геометрия проверены")
	quit(0)
