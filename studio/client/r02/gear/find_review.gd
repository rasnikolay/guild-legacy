extends Control

# Здесь нет копии инвентаря и команд выдачи. Кнопки принадлежат обычному
# экрану снаряжения, который проверяет ответ, ключ и состояние запроса.
const Collection := preload("collection.gd")
const Layout := preload("res://r02/gear/layout.gd")
const Art := preload("res://r02/gear/art.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const SEA := Color("102b33")
const LIT := Color("94e6cb")
const DIM := Color("b0c9cd")
# Подсказка живёт в собственном окне Godot. Ограничиваем ширину
# в его координатах, даже когда поле имени шире узкого окна при 125 %.
class Caption:
	extends Label

	func _make_custom_tooltip(for_text: String) -> Object:
		var hint := Label.new()
		hint.mouse_filter = MOUSE_FILTER_IGNORE
		hint.add_theme_font_size_override("font_size",17)
		var font := hint.get_theme_font("font")
		var wide := font.get_string_size(for_text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x > 4 * 340
		hint.custom_minimum_size.x = minf(520.0 if wide else 340.0,get_viewport_rect().size.x - 48.0)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Встроенное окно подсказки может оказаться ниже края Viewport.
		# Полная строка остаётся доступна в прокручиваемом окне имён.
		hint.max_lines_visible = 6
		hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hint.text = for_text
		return hint


var _art: Art
var _face := Portrait.new(true)
var _full := Button.new()
var _names := Button.new()
var _long_names := PackedStringArray()
var _reader := preload("res://r02/gear/choice.gd").new()
var _labels := Control.new()
var _buttons := {}
var _order: Array[Button] = []
var _slot := 0
var _narrow := false
var _zoom := 1.0
var _rings: Array[Button] = []
var _left := {}
var _right := {}
var _note: Label
var _blocked := false
var _input_guard := preload("res://studio/loot.gd").new()


func _ready() -> void:
	hide()
	set_anchors_preset(PRESET_CENTER)
	set_offsets_preset(PRESET_CENTER, PRESET_MODE_KEEP_SIZE)
	size = Vector2(1280,720)
	position = (get_parent().size - size) / 2

	_art = Art.new(self)
	add_child(_face)
	_face.position = Vector2(470,155)
	add_child(_labels)
	_labels.mouse_filter = MOUSE_FILTER_IGNORE
	_labels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_full)
	_full.text = "Все вещи"
	_full.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_full.position = Vector2(48,606)
	_full.size = Vector2(235,76)
	UI.button(_full, "secondary")
	_full.add_theme_font_size_override("font_size", 25)
	_full.pressed.connect(_open_stock)
	add_child(_names)
	_names.text = "Имена"
	_names.clip_text = true
	_names.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_names.tooltip_text = "Показать имена целиком · F1"
	_names.accessibility_name = _names.tooltip_text
	UI.button(_names,"secondary")
	_names.pressed.connect(_read_names.bind(_names))
	add_child(_reader)
	for i in 2:
		var b := Button.new()
		b.text = preload("board.gd").SLOTS[12+i]
		add_child(b)
		UI.button(b,"secondary")
		b.pressed.connect(get_parent()._choose_ring.bind(12+i))
		_rings.append(b)


func layout(narrow: bool, zoom: float) -> void:
	var gear = get_parent()
	var refresh := visible and (_narrow != narrow or _zoom != zoom)
	_zoom = zoom
	var focus := get_viewport().gui_get_focus_owner()
	_narrow = narrow
	Layout.center(gear.size,self,Vector2(800,760) if narrow else Vector2(1280,720))
	if refresh:
		var reading := _reader.visible
		var offset := _reader.scroll.scroll_vertical
		if reading: focus = _reader.source
		release()
		present(gear._problem)
		if is_instance_valid(focus) and focus.is_visible_in_tree(): focus.grab_focus()
		if reading and _names.visible:
			_read_names(focus)
			_reader.scroll.set_deferred("scroll_vertical",offset)
	if _reader.visible: _reader.reposition()


func _text(value: String, x: int, y: int, w: int, px: int, color: Color, h := 42) -> Label:
	if _narrow:
		if x in [43,51,827,835,37,839]:
			x = 21 if x < 640 else 410
			w = 368
			px = mini(px,23)
			y += 6
		elif y == 450:
			x = 103
			y = 87
			h = 36
			w = 590
			px = 22
		elif y == 502:
			x = 21
			y = 558
			w = 758
			h = 105
			px = 21
		else:
			x = 90
			w = 620
			if y == 88:
				y = 52
				h = 35
			else:
				y = 4
				h = 48
			px = mini(px,30)
	elif y == 28:
		y = 25
		h = 61
	var label := Caption.new()
	_labels.add_child(label)
	label.position = Vector2(x,y)
	label.size = Vector2(w,h)
	label.text = value
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color",color)
	if color == Art.GOLD: label.add_theme_font_override("font", get_theme_font("font","Button"))
	var font := label.get_theme_font("font")
	var points := roundi(px*_zoom)
	if h >= 80:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_constant_override("line_spacing",1)
		while points > 17 and font.get_multiline_string_size(value,HORIZONTAL_ALIGNMENT_CENTER,w-4,points).y > h-3:
			points -= 1
	else:
		while points > 16 and (font.get_height(points) > h or
				font.get_string_size(value,HORIZONTAL_ALIGNMENT_CENTER,-1,points).x > w-4):
			points -= 1
	label.add_theme_font_size_override("font_size",points)
	if h < 80 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_CENTER,-1,points).x > w-4:
		label.mouse_filter = MOUSE_FILTER_PASS
		label.tooltip_text = value
	return label


func _name(role: String, label: Label) -> void:
	if not label.tooltip_text.is_empty():
		_long_names.append(role + "\n" + label.text)


func _read_names(source: Button) -> void:
	if not _names.visible or _reader.visible or get_parent()._pending != null: return
	# При F1 без движения мыши Godot оставляет окно подсказки поверх текста.
	# Сбрасываем наведение и возвращаем подписи в том же кадре уже под окном.
	_labels.hide()
	_reader.explain(source,"Имена целиком","\n\n".join(_long_names))
	_labels.show()


func _plate(x: int, heading: String, item: Dictionary, stats: Dictionary, color: Color, before := false) -> void:
	if _slot in [12,13]:
		heading += "  ·  " + _rings[_slot-12].text
	var swap: Dictionary = _right.get("collection_change",{})
	if not swap.is_empty():
		var final: Dictionary = swap.before.stats if before else swap.after.stats
		var values := "1 враг  %d   ·   2+ врага  %d   ·   ОЗ  %d" % [final.single,final.group,final.health]
		_text(values,x,435,410,21,DIM).name = "Before" if before else "After"
		if before and not item.is_empty(): heading += "  →  на склад"
	_text(heading, x,131,410,26,color)
	if item.is_empty():
		_text("Свободное место" if not _blocked else "Нет данных", x,354,410,26,DIM)
		return
	var line := "№" + str(item.id)
	var tag := Collection.tag(item)
	if tag.is_empty() and (_left.has("part") or _right.has("part")): tag = "Без комплекта"
	if not tag.is_empty(): line += "  ·  " + tag
	_name(heading,_text(line, x,271,410,22,Art.GOLD if item.has("part") else DIM,34))
	_name(heading,_text(item.name + "  " + item.rank, x+8,305,394,28,Art.PAPER))
	_text(item.stat, x+8,347,394,24,color)
	var extra: String = item.get("effect","")
	if not extra.is_empty() and not item.get("condition","").is_empty():
		extra += " · " + item.condition
	if extra.is_empty(): extra = item.get("quality","")
	_text(extra, x+8,389,394,21,_art.tint(item),38)
	if swap.is_empty():
		_text("Удар  %d     ·     Здоровье  %d" % [stats.basic,stats.hp], x,435,410,24,DIM)


func _take(button: Button, area: Rect2, title: String, primary := false) -> void:
	_buttons[button] = [button.get_rect(),button.text,button.visible,button.get_theme_font_size("font_size"),button.get_meta("guild_role")]
	button.reparent(self,false)
	button.position = area.position
	button.size = area.size
	button.text = title
	if button.get_meta("guild_role") != "back":
		UI.button(button,"primary" if primary else "secondary")
		button.add_theme_font_size_override("font_size",26)


func present(problem: String) -> void:
	var gear = get_parent()
	var id: String = gear._origin.item_id
	var equipped: bool = gear._worn_id == id
	var options: Dictionary = gear._options
	_slot = gear._slot
	_blocked = not problem.is_empty()
	_left = {}
	_right = {}
	for label in _labels.get_children():
		_labels.remove_child(label)
		label.queue_free()
	_face.present(gear.heroes.portrait_data,gear._origin.hero_id)
	var title := "Находка надета" if equipped else "Сравнить находку"
	_text("Находка недоступна" if _blocked else title, 130,28,1020,38,Art.GOLD,54)
	var chapter: bool = gear._origin.has("stage")
	var subtitle: String
	if chapter:
		var stage := int(gear._origin.stage)-1
		subtitle = "Глава %d  ·  Этап %d  ·  Победа №%d" % [stage/40+1,stage%40+1,gear._origin.win]
	else:
		subtitle = "Попытка №%s" % gear._origin.attempt_id
	_text(subtitle,330,88,620,23,DIM)
	_long_names.clear()
	_name("Герой",_text(gear._sets.hero_name,462,450,356,28,Art.PAPER))
	_face.visible = not _narrow
	var ring := not equipped and not _blocked and _slot in [12,13]
	for i in 2:
		var b := _rings[i]
		b.visible = ring
		b.position = Vector2(147+260*i,507) if _narrow else Vector2(469+175*i,402)
		b.size = Vector2(246 if _narrow else 166,45)
		gear._surface(b,gear._catalog.explicit_ring and _slot == 12+i)
	var note := problem
	if _blocked:
		_text("№"+id,37,266,404,28,Art.GOLD)
		_text("Проверьте итог",839,266,404,26,DIM)
	elif equipped:
		_right = gear._chosen()
		_plate(827,"На герое",_right,options[id],LIT)
		if gear._receipt.get("item_id") == id:
			_text("Атака героя",43,204,410,28,Art.GOLD)
			_text("%s   →   %s" % [gear._receipt.attack_before,gear._receipt.attack_after],43,266,410,32,Art.PAPER)
			if not gear._replaced.is_empty():
				_text("№%s теперь на складе" % gear._replaced,43,330,410,24,DIM)
		else:
			_text("Уже надето",43,234,410,32,Art.GOLD)
			_text("Можно вернуться к итогу",43,294,410,24,DIM)
		note = "Вернитесь к этапу. Бой начнётся только по вашей команде." if chapter else "К маршруту — тот же строй. Отправка отдельно."
		if _right.has("part"):
			var family := Collection.family(gear._board.collection,int(_right.part.family))
			if not family.is_empty():
				note = Collection.progress(family)
				var effect := Collection.bonus(family.get("next_bonus",_right.get("pair_bonus",{})))
				if not effect.is_empty(): note += "\n" + ("Действует · " if family.count==2 else "За обе части · ") + effect
	else:
		_left = gear._worn()
		_right = gear._chosen()
		var old: Dictionary = options.get(gear._worn_id,{})
		_plate(43,"Сейчас",_left,old,Art.GOLD,true)
		_plate(827,"Если надеть",_right,options[id],LIT)
		note = "Место свободно. Надевание не меняет наборы."
		if not old.is_empty():
			note = "Изменение  ·  удар %+d     здоровье %+d     ·     прежняя вещь останется на складе" % [
				int(options[id].basic)-int(old.basic),int(options[id].hp)-int(old.hp)]
		var change := Collection.describe_change(_right)
		if not change.is_empty(): note = change
	if ring and not gear._catalog.explicit_ring:
		note = "Выберите место. " + note
	_note = _text(note,45,502,1190,25,Color("ffb29c") if _blocked else DIM,84)
	gear._hold.hide()
	gear._board.hide()
	_take(gear._back,Rect2(38,23,80,74),"")
	_take(gear._forge,Rect2(305,606,234,76),"В кузницу")
	_take(gear._retry,Rect2(411 if chapter else 561,606,458 if chapter else 308,76),"К этапу" if chapter else "К маршруту",equipped)
	if chapter:
		gear._retry.tooltip_text = "К тому же этапу без отправки"
		gear._back.tooltip_text = "К находкам · Esc"
	var action := "Надеть"
	if ring and gear._catalog.explicit_ring: action += " · " + _rings[_slot-12].text
	_take(gear._equip,Rect2(891,606,341,76),action,true)
	gear._equip.visible = not equipped and not _blocked
	gear._forge.visible = not _blocked and not chapter
	gear._retry.visible = not _blocked
	_full.visible = not _blocked and not chapter
	if _narrow:
		gear._back.position = Vector2(20,18)
		gear._back.size = Vector2(66,56)
		for i in 4:
			var button: Button = [_full,gear._forge,gear._retry,gear._equip][i]
			button.position = Vector2(16+193*i,669)
			button.size = Vector2(186,65)
			button.add_theme_font_size_override("font_size",21)
		if chapter:
			gear._retry.position = Vector2(85,669)
			gear._retry.size = Vector2(295,65)
			gear._equip.position = Vector2(420,669)
			gear._equip.size = Vector2(295,65)
	else:
		_full.position = Vector2(48,606)
		_full.size = Vector2(235,76)
		_full.add_theme_font_size_override("font_size",25)
	_names.visible = not _long_names.is_empty()
	Layout.place(_names,Rect2(710,18,72,56) if _narrow else Rect2(1154,23,88,60))
	_order = [gear._back,_full,gear._forge,gear._retry,_rings[0],_rings[1],gear._equip,_names]
	for button: Button in _order:
		if button == gear._back or not button.visible: continue
		var base := 21 if _narrow else (25 if button == _full else 26)
		Layout.button_size(button,17 if button in _rings or button == _names else base,_zoom)
	show()
	queue_redraw()


func release() -> void:
	if not visible: return
	if _reader.visible: _reader.finish()
	var gear = get_parent()
	for button: Button in _buttons:
		var old: Array = _buttons[button]
		button.reparent(gear._board,false)
		button.position = old[0].position
		button.size = old[0].size
		button.text = old[1]
		button.visible = old[2]
		button.add_theme_font_size_override("font_size",old[3])
		UI.button(button,old[4])
	_buttons.clear()
	_order.clear()
	hide()
	gear._board.show()
	gear._layout.arrange()


func _open_stock() -> void:
	var gear = get_parent()
	if not is_visible_in_tree() or gear._pending != null or _blocked: return
	release()
	gear._display()
	gear._restore()


func handle(event: InputEvent) -> void:
	if _input_guard.second_click(event):
		get_viewport().set_input_as_handled()
		return
	if _reader.visible:
		if event is InputEventKey and event.pressed and event.keycode in [KEY_HOME,KEY_END]:
			get_viewport().set_input_as_handled()
			_reader.scroll.scroll_vertical = 0 if event.keycode == KEY_HOME else int(_reader.scroll.get_v_scroll_bar().max_value)
		else:
			_reader.handle(event)
		return
	if not event is InputEventKey or not event.pressed: return
	var gear = get_parent()
	if event.keycode == KEY_F1 and _names.visible:
		get_viewport().set_input_as_handled()
		var owner := get_viewport().gui_get_focus_owner()
		if not event.echo: _read_names(owner if owner is Button and owner in _order else _names)
		return
	var key: Key = event.keycode
	if key not in [KEY_ESCAPE,KEY_TAB,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: return
	get_viewport().set_input_as_handled()
	if event.echo or gear._pending != null: return
	if key == KEY_ESCAPE:
		gear._close()
		return
	var actions := _order.filter(func(b): return b.visible and not b.disabled)
	var focus := get_viewport().gui_get_focus_owner()
	if key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		if focus in actions: focus.pressed.emit()
	elif not actions.is_empty():
		var step := -1 if key in [KEY_LEFT,KEY_UP] or (key == KEY_TAB and event.shift_pressed) else 1
		actions[posmod(actions.find(focus)+step,actions.size())].grab_focus()


func frame() -> Rect2:
	return Rect2(10,4,780,747) if _narrow else Rect2(18,10,1244,700)


func _draw() -> void:
	var area := frame()
	draw_rect(area,Color("0a1a22"))
	draw_rect(area,Art.BRASS,false,2)
	for x in [43,827]:
		var color := Art.GOLD if x==43 else LIT
		var card := Rect2(21 if x==43 else 410,125,368,370) if _narrow else Rect2(x,119,410,370)
		draw_rect(card,SEA)
		draw_rect(card,Color(color,0.5),false,1.5)
		for corner in [card.position,card.end,Vector2(card.end.x,card.position.y),Vector2(card.position.x,card.end.y)]:
			draw_colored_polygon(PackedVector2Array([corner+Vector2.UP*6,corner+Vector2.RIGHT*6,corner+Vector2.DOWN*6,corner+Vector2.LEFT*6]),color)
		if _blocked: continue
		var item := _left if x==43 else _right
		if not item.is_empty(): _art.icon(Vector2(card.get_center().x,222),_slot,item,48)
	if not _narrow: draw_line(Vector2(51,592),Vector2(1229,592),Art.BRASS,1.5)
