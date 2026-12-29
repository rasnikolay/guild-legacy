extends Control

# Панель целиком занимает рабочую область. Оба края жеста должны
# попасть на фон одного окна, а не на кнопку под ним.
const ItemUI := preload("item_ui.gd")
const UI := preload("res://r02/insignia/interface.gd")
const Art := preload("res://r02/gear/art.gd")
const GearMenu := preload("gear_menu.gd")
const OPEN_TIME := 0.14
var _elapsed := OPEN_TIME
var reduced_motion := false:
	set(value):
		reduced_motion = value
		if value and _elapsed < OPEN_TIME:
			_opening(OPEN_TIME)
var _dialog := StyleBoxFlat.new()
var sheet := Panel.new()
var heading := Label.new()
var scroll := ScrollContainer.new()
var list := VBoxContainer.new()
var buttons: Array[Button] = []
var source: Button
var callback: Callable
var cancel: Callable
var _press: InputEventMouseButton
var _button_down: Button
var _window_size: Vector2i
var _zoom: float
var _invalid := false
var _moving := false
var _resizing := false
var _prefix := ""
var _typed_at := 0


func _ready() -> void:
	set_process(false)
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	add_child(sheet)
	_dialog.bg_color = Color("0d222e")
	_dialog.border_color = Art.GOLD
	_dialog.set_border_width_all(1)
	_dialog.set_corner_radius_all(8)
	_dialog.corner_radius_top_left = 36
	_dialog.corner_radius_bottom_right = 36
	sheet.add_theme_stylebox_override("panel",_dialog)
	visibility_changed.connect(_mark_source)
	sheet.add_child(heading)
	heading.position = Vector2(26,18)
	UI.label(heading,"title")
	heading.add_theme_font_override("font",ItemUI.Design.face("title"))
	sheet.add_child(scroll)
	scroll.position = Vector2(24,70)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = false
	scroll.get_v_scroll_bar().focus_mode = FOCUS_NONE
	scroll.get_v_scroll_bar().value_changed.connect(_scrolled)
	scroll.add_child(list)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.sort_children.connect(_reveal,CONNECT_DEFERRED)
	list.add_theme_constant_override("separation",7)


func _draw() -> void:
	if not source is GearMenu.Field:
		draw_rect(Rect2(Vector2.ZERO,size),Color("01070ce0"))


func _mark_source() -> void:
	if not source is GearMenu.Opener: return
	source.expanded = is_visible_in_tree()
	_opening(0.0 if source.expanded and not reduced_motion else OPEN_TIME)


# Фокус и ввод доступны сразу. Двигается только рисунок шеврона.
# Скрытие панели синхронно возвращает кнопку и останавливает кадры.
func _opening(elapsed: float) -> void:
	_elapsed = minf(elapsed, OPEN_TIME)
	set_process(_elapsed < OPEN_TIME)
	var progress := sin(PI * 0.5 * _elapsed / OPEN_TIME)
	# Подложка с первого кадра заслоняет сетку, строки проявляются мягче.
	modulate.a = lerpf(0.82,1.0,progress)
	scroll.modulate.a = lerpf(0.72,1.0,progress)
	source.arrow_angle = PI * progress if source.expanded else 0.0


func _process(delta: float) -> void:
	_opening(_elapsed + delta)


func _open(anchor: Button, title: String, extent: Vector2, accept: Callable, reject: Callable) -> void:
	if visible: hide()
	for button in buttons:
		button.get_parent().remove_child(button)
		button.queue_free()
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	buttons.clear()
	move_to_front()
	source = anchor
	callback = accept
	cancel = reject
	_reset_press()
	_prefix = ""
	heading.text = title
	var dropdown := source is GearMenu.Field
	heading.visible = not dropdown
	sheet.accessibility_name = title if dropdown else ""
	list.add_theme_constant_override("separation",0 if dropdown else 7)
	if dropdown:
		ItemUI.Design.frame_panel(sheet,14)
		scroll.theme = ItemUI.Design.theme_for()
		# При смене списка минимум прошлого содержимого может ещё
		# учитывать полосу прокрутки. Размер задаёт текущее меню.
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	else:
		sheet.material = null
		sheet.add_theme_stylebox_override("panel",_dialog)
		sheet.size = extent
		sheet.position = (size - extent) / 2
		scroll.theme = null
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.position = Vector2(24,70)
		scroll.size = extent - Vector2(48,94)
	scroll.scroll_vertical = 0
	show()
	queue_redraw()


func _button(parent: Control, title: String, index: int, primary := false) -> Button:
	var button := ItemUI.Action.new()
	parent.add_child(button)
	button.text = title
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	UI.button(button,"primary" if primary else "secondary")
	button.custom_minimum_size = Vector2(0,49)
	button.pressed.connect(finish.bind(index))
	buttons.append(button)
	return button


# Отдельный экземпляр окна для постоянных кнопок подбора. Вложенный
# список целей открывается поверх него и возвращает фокус к выбору цели.
func mount_fit(anchor: Button, goal: Button, fit: Button, others: Button) -> void:
	source = anchor
	heading.text = "Подбор снаряжения"
	sheet.size = Vector2(510,328)
	scroll.hide()
	var title := ItemUI.Design.label("Цель подбора")
	sheet.add_child(title)
	title.position = Vector2(28,92)
	var note := ItemUI.Design.label("Подбор использует свободные вещи.\nПеред заменой вы увидите список изменений.", "text", Art.SOFT)
	note.name = "PreviewNote"
	sheet.add_child(note)
	note.position = Vector2(28,138)
	note.size = Vector2(454,64)
	for button in [goal,fit,others]:
		button.reparent(sheet,false)
	goal.position = Vector2(218,76)
	goal.size = Vector2(264,52)
	fit.position = Vector2(28,212)
	fit.size = Vector2(222,52)
	others.position = Vector2(260,212)
	others.size = Vector2(222,52)
	var close := ItemUI.Action.new()
	sheet.add_child(close)
	close.text = "Назад"
	close.position = Vector2(153,272)
	close.size = Vector2(204,44)
	close.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	ItemUI.style(close,"plain")
	close.pressed.connect(finish)
	buttons.assign([goal,fit,others,close])
	reposition()


func show_fit() -> void:
	_reset_press()
	move_to_front()
	reposition()
	show()
	buttons[0].grab_focus()


func choose(anchor: Button, title: String, values: Array, current: int, action: Callable) -> void:
	_open(anchor,title,Vector2(402,mini(610,94+56*values.size())),action,Callable())
	for i in values.size():
		if anchor is GearMenu.Field:
			var option := GearMenu.Option.new(anchor.kind,i,values[i],i == current)
			list.add_child(option)
			option.pressed.connect(finish.bind(i))
			buttons.append(option)
			if i == 0: list.add_child(GearMenu.separator())
			continue
		var button := _button(list,("  ✓   " if i == current else "       ")+values[i],i)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.tooltip_text = values[i]
		button.set_meta("name",values[i])
		button.accessibility_name = values[i] + (" · выбрано" if i == current else "")
		if i == current:
			button.add_theme_color_override("font_color",Art.GOLD)
	if anchor is GearMenu.Field:
		reposition()
	buttons[current].grab_focus()
	_reveal.call_deferred()


func _reveal() -> void:
	if not is_visible_in_tree(): return
	var target := get_viewport().gui_get_focus_owner()
	if not target is Button or target not in buttons or target.get_parent() != list: return
	var rect := target.get_rect()
	_moving = true
	if rect.position.y < scroll.scroll_vertical:
		scroll.scroll_vertical = floori(rect.position.y)
	elif rect.end.y > scroll.scroll_vertical + scroll.size.y:
		scroll.scroll_vertical = ceili(rect.end.y - scroll.size.y)
	_moving = false


func _scrolled(top: float) -> void:
	if _press != null: _invalid = true
	if _moving or _resizing or not is_visible_in_tree() or buttons.is_empty() or buttons[0].get_parent() != list: return
	var owner := get_viewport().gui_get_focus_owner()
	if not owner is Button or owner not in buttons: return
	# Колесо и полоса прокрутки могут убрать текущий пункт за край.
	# Фокус следует за ближайшей целиком видимой строкой без применения.
	var closest: Button
	for button in buttons:
		var rect := button.get_rect()
		if rect.position.y < top or rect.end.y > top+scroll.size.y: continue
		if button == owner: return
		if closest == null or absf(button.position.y-owner.position.y) < absf(closest.position.y-owner.position.y):
			closest = button
	if closest != null: closest.grab_focus()


func explain(anchor: Button, title: String, body: String, accept := Callable(), reject := Callable()) -> void:
	_open(anchor,title,Vector2(696,596),accept,reject)
	scroll.size.y -= 72
	var label := Label.new()
	list.add_child(label)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size",20)
	label.add_theme_constant_override("line_spacing",5)
	label.text = body
	var back := _button(sheet,"Назад" if accept.is_valid() else "Закрыть",-1)
	back.position = Vector2(24,519)
	back.size = Vector2(310 if accept.is_valid() else 648,53)
	if accept.is_valid():
		var apply := _button(sheet,"Применить",0,true)
		apply.position = Vector2(360,519)
		apply.size = Vector2(312,53)
	back.grab_focus()


func finish(index := -1) -> void:
	if not visible: return
	_reset_press()
	hide()
	var selection := callback
	var close := cancel
	callback = Callable()
	cancel = Callable()
	if is_instance_valid(source) and not source.disabled and source.is_visible_in_tree():
		source.grab_focus()
	if index >= 0 and selection.is_valid(): selection.call(index)
	elif close.is_valid(): close.call()


func _reset_press() -> void:
	_press = null
	_button_down = null
	_invalid = false


func reposition() -> void:
	# Пока мышь нажата, уехавшая строка не становится новым выбором.
	if _press != null: _invalid = true
	if source is GearMenu.Field:
		# При уменьшении высоты строк полоса меняет предел раньше,
		# чем VBox разложит новые строки. Сохраняем фокус до раскладки.
		_resizing = true
		GearMenu.arrange(source,sheet,scroll,buttons)
		_positioned.call_deferred()
		return
	sheet.position = (size - sheet.size) / 2


func _positioned() -> void:
	_resizing = false
	_reveal()


func _at(point: Vector2) -> Button:
	for button in buttons:
		if button.disabled or not button.is_visible_in_tree() or not button.get_global_rect().has_point(point):
			continue
		if button.get_parent() == list and not scroll.get_global_rect().has_point(point): continue
		return button
	return null


func _pointer(event: InputEventMouseButton) -> void:
	var outside := not sheet.get_global_rect().has_point(event.position)
	if event.pressed:
		_reset_press()
		_button_down = null if outside else _at(event.position)
		# Остальная поверхность панели принадлежит ScrollContainer.
		if not outside and _button_down == null: return
		_press = event
		_window_size = get_window().size
		_zoom = get_window().content_scale_factor
		get_viewport().set_input_as_handled()
		return
	if _press == null: return
	get_viewport().set_input_as_handled()
	var valid := not _invalid and not _press.canceled and not event.canceled and _press.device == event.device \
			and _window_size == get_window().size and _zoom == get_window().content_scale_factor
	var button := _button_down
	_reset_press()
	if not valid: return
	# Button обычно сверяет последнюю MouseMotion. Отпускание могло
	# произойти уже над другой строкой без единого события движения.
	if outside and button == null:
		finish()
	elif not outside and button != null and button == _at(event.position):
		button.pressed.emit()


func handle(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pointer(event)
		return
	if not event is InputEventKey or not event.pressed: return
	if _press != null: _invalid = true
	get_viewport().set_input_as_handled()
	var index := buttons.find(get_viewport().gui_get_focus_owner())
	match event.keycode:
		KEY_ESCAPE:
			if not event.echo: finish()
			return
		KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:
			if not event.echo and index >= 0: buttons[index].pressed.emit()
			return
		KEY_PAGEUP, KEY_PAGEDOWN:
			var direction := 1 if event.keycode == KEY_PAGEDOWN else -1
			if buttons[0].get_parent() == sheet:
				scroll.scroll_vertical += direction*350
				return
			var pitch := buttons[0].size.y + list.get_theme_constant("separation")
			var page := maxi(1,floori(scroll.size.y / pitch))
			index = clampi(index + direction*page,0,buttons.size()-1)
			_moving = true
			scroll.scroll_vertical += roundi(direction * pitch * page)
			_moving = false
		KEY_HOME: index = 0
		KEY_END: index = buttons.size()-1
		KEY_TAB,KEY_UP,KEY_LEFT,KEY_DOWN,KEY_RIGHT:
			var step := -1 if event.keycode in [KEY_LEFT,KEY_UP] or event.shift_pressed else 1
			if scroll.visible and buttons[0].get_parent() == sheet and event.keycode in [KEY_UP,KEY_DOWN]:
				scroll.scroll_vertical += 48*step
				return
			index = posmod(index+step,buttons.size())
		_:
			if event.unicode < 32 or event.ctrl_pressed or event.meta_pressed: return
			var now := Time.get_ticks_msec()
			if now-_typed_at > 800: _prefix = ""
			_prefix += String.chr(event.unicode).to_lower()
			_typed_at = now
			for i in buttons.size():
				if buttons[i].get_meta("name","").to_lower().begins_with(_prefix):
					index = i
					break
	if index >= 0:
		if not scroll.visible:
			var step := -1 if event.keycode in [KEY_LEFT,KEY_UP,KEY_END] or event.shift_pressed else 1
			for i in buttons.size():
				if not buttons[index].disabled: break
				index = posmod(index+step,buttons.size())
		buttons[index].grab_focus()
		if buttons[index].get_parent() == list:
			_reveal()
			_reveal.call_deferred()
