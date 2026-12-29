extends "res://studio/design/dialog.gd"

const Content := preload("content.gd")
signal source_requested(stage: int, code: int)
var needs_read := true
var view := {}
var _index := 0
var _source_path: NodePath
var _listening := false
var _summary := UI.paragraph("")
var _title := UI.paragraph("","item")
var _families := UI.row()
var _parts := UI.column(UI.TIGHT)


func inspect(area: Control, source: Button) -> void:
	_source_path = area.get_path_to(source)
	_listening = area.is_processing_input()
	area.set_process_input(false)
	open(area,source,"Журнал комплектов",UI.LIST)
	_summary.text = "Читаем журнал…"
	body.add_child(_summary)
	body.add_child(_families)
	for step in [-1,1]:
		var button := UI.button("‹" if step < 0 else "›")
		button.name = "Previous" if step < 0 else "Next"
		button.tooltip_text = "Предыдущий комплект" if step < 0 else "Следующий комплект"
		button.accessibility_name = button.tooltip_text
		button.custom_minimum_size.x = UI.ACTION
		button.pressed.connect(_turn.bind(step))
		_families.add_child(button)
		if step < 0:
			_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_families.add_child(_title)
	_families.hide()
	body.add_child(_parts)


func close() -> void:
	if not visible: return
	# Карта при смене размера или обновлении состава пересоздаёт кнопки.
	_origin = _under.get_node_or_null(_source_path)
	_under.set_process_input(_listening)
	super.close()


func receive(answer: Dictionary) -> void:
	if not visible: return
	var data: Dictionary = answer.get("view",{}) if answer.get("ok",false) and answer.get("page") == "collection_journal" else {}
	if not data.is_empty() and data == view: return
	var previous := int(view.families[_index].family) if not view.get("families",[]).is_empty() else 0
	view = data
	_index = 0
	_families.hide()
	_clear()
	if view.is_empty():
		_summary.text = answer.get("error","Не удалось прочитать журнал.")
		return
	_summary.text = "%s №%s   ·   Найдено в гильдии %d\nВсего на герое · %s" % [
		view.hero_name,view.hero_id,view.found,Content.active(view.bonus)]
	if view.families.is_empty():
		_parts.add_child(UI.paragraph("В журнале появятся комплекты, когда гильдия найдёт первую часть."))
		return
	for i in view.families.size():
		if view.families[i].family == previous: _index = i
	_families.show()
	_families.get_node("Previous").visible = view.families.size() > 1
	_families.get_node("Next").visible = view.families.size() > 1
	_family()


func _clear() -> void:
	for child in _parts.get_children():
		_parts.remove_child(child)
		child.queue_free()


func _turn(step: int) -> void:
	_index = posmod(_index + step,view.families.size())
	_clear()
	_family()
	scroll.scroll_vertical = 0


func _family() -> void:
	var family: Dictionary = view.families[_index]
	_title.text = "%s   ·   %d/%d" % [family.name,_index+1,view.families.size()]
	Content.effects(_parts,family)
	for part: Dictionary in family.parts:
		_parts.add_child(UI.rule())
		_parts.add_child(Content.row(part,view.hero_id,_visit))
	_parts.add_child(UI.rule())
	_parts.add_child(UI.paragraph("Засчитываются разные части на одном герое. Повторный экземпляр не даёт ещё одной прибавки.","text",UI.MUTED))
	if family.thresholds.any(func(level): return level.bonus.single or level.bonus.group):
		_parts.add_child(UI.paragraph(Content.Collection.ACTION,"text",UI.MUTED))


func _visit(stage: int, code: int) -> void:
	if visible and not needs_read:
		source_requested.emit(stage,code)


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_HOME: scroll.scroll_vertical = 0
			KEY_END: scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
			KEY_PAGEUP, KEY_PAGEDOWN:
				scroll.scroll_vertical += roundi(scroll.size.y * (0.85 if event.keycode == KEY_PAGEDOWN else -0.85))
			KEY_LEFT, KEY_RIGHT:
				if view.get("families",[]).size() > 1:
					_families.get_node("Next" if event.keycode == KEY_RIGHT else "Previous").grab_focus()
					_turn(1 if event.keycode == KEY_RIGHT else -1)
			_:
				super._input(event)
				return
		get_viewport().set_input_as_handled()
	else:
		super._input(event)
