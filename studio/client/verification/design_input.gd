extends SceneTree

const Gallery := preload("res://studio/design/gallery.gd")
var view := SubViewport.new()
var gallery: Gallery
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	create_timer(15).timeout.connect(func(): quit(1))
	view.size = Vector2i(740,720)
	view.size_2d_override_stretch = true
	view.handle_input_locally = true
	root.add_child(view)
	view.notify_mouse_entered()
	for zoom in [1.0,1.25]:
		view.size_2d_override = Vector2i(Vector2(view.size)/zoom)
		gallery = Gallery.new()
		view.add_child(gallery)
		await _settle()
		await _rename()
		await _catalog()
		await _comparison()
		await _background()
		await _payment()
		var control := Gallery.UI.label("1 234 567 890", "number")
		gallery.set_resources(control)
		await _settle()
		_expect(control.is_visible_in_tree() and gallery.resources.get_child_count() == 1,
			"Панель ресурсов должна заменять образец без дубликата")
		gallery.free()
	if not failed: print("DESIGN_INPUT_OK")
	quit(1 if failed else 0)

func _settle() -> void:
	for i in 4: await process_frame

func _expect(condition: bool, clue: String) -> void:
	if not condition:
		failed = true
		push_error(clue)

func _key(code: Key, shift := false) -> void:
	for down in [true,false]:
		var e := InputEventKey.new()
		e.pressed = down
		e.keycode = code
		e.shift_pressed = shift
		view.push_input(e,true)

func _edge(at: Vector2, down: bool, id: int, cancel := false) -> void:
	var e = InputEventScreenTouch.new() if id >= 0 else InputEventMouseButton.new()
	e.position = at
	e.pressed = down
	e.canceled = cancel
	if id >= 0:
		e.index = id
	else:
		e.button_index = MOUSE_BUTTON_LEFT
		e.global_position = at
	view.push_input(e,true)

func _rename() -> void:
	var form := gallery.show_case(0)
	await _settle()
	var field := view.gui_get_focus_owner() as LineEdit
	_expect(field != null and form.action.disabled, "Имя · прежнее значение не должно отправляться")
	for value in ["   ","?","Я".repeat(25)]:
		field.text = value
		field.text_changed.emit(value)
		_expect(form.action.disabled, "Имя · недопустимое значение должно блокировать сохранение")
	field.text = "Я".repeat(24)
	field.text_changed.emit(field.text)
	_expect(not form.action.disabled and field.counter.text == "24 / 24", "Имя · 24 знака должны быть допустимы")
	field.text = "  Арина   Север "
	field.text_changed.emit(field.text)
	_key(KEY_ENTER)
	_expect(gallery.hero == "Арина Север" and not form.visible, "Имя · Enter должен сохранить нормализованное значение")
	await _settle()

func _catalog() -> void:
	var catalog = gallery.show_case(2)
	await _settle()
	_expect(catalog.selected == -1 and catalog.learn.disabled, "Каталог · открытие не должно делать выбор")
	_key(KEY_DOWN)
	_expect(catalog.selected == 1 and gallery.learned.is_empty(), "Каталог · стрелка должна менять только просмотр")
	_key(KEY_TAB)
	_expect(catalog.learn.has_focus(), "Каталог · один Tab должен вести к обучению")
	_key(KEY_TAB,true)
	_expect(catalog.options[1].has_focus(), "Каталог · Shift+Tab должен вернуть фокус к выбору")
	_key(KEY_ESCAPE)
	_expect(gallery.learned.is_empty() and gallery.entries[2].has_focus(), "Каталог · Esc должен отменить выбор")
	await _settle()
	catalog = Gallery.Catalog.new()
	catalog.open(gallery.page,gallery.entries[2],"Освоить класс",Gallery.UI.LIST)
	catalog.build(gallery.learned,4)
	await _settle()
	_expect(catalog.options.size() == 4, "Короткий каталог · должны быть доступны четыре варианта")
	_key(KEY_ESCAPE)
	await _settle()
	catalog = gallery.show_case(2)
	_key(KEY_DOWN)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	_expect(gallery.learned == ["Копейщица"], "Каталог · Enter должен подтвердить просмотренный класс")
	await _settle()

func _comparison() -> void:
	var dialog := gallery.show_case(1)
	await _settle()
	var item := dialog.body.get_child(1).get_child(1) as Button
	var point := item.get_global_rect().get_center()
	_edge(point,true,-1)
	_edge(point,false,-1)
	_expect(gallery.skill == 1 and gallery.gold == 200 and gallery.eggs == 1,
		"Сравнение · смена должна быть бесплатной")
	_key(KEY_ESCAPE)
	await _settle()

func _background() -> void:
	for id in [-1,1]:
		var dialog := gallery.show_case(4)
		await _settle()
		var edge := dialog.sheet.get_global_rect().position + Vector2(0,100)
		var outside := edge - Vector2(2,0)
		var inside := edge + Vector2(2,0)
		for pair in [[inside,inside],[inside,outside],[outside,inside]]:
			_edge(pair[0],true,id)
			_edge(pair[1],false,id)
			_expect(dialog.visible, "Подложка · контакт с окном не должен закрыть его")
		_edge(outside,true,id)
		_edge(outside,false,id,true)
		_expect(dialog.visible, "Подложка · отменённый жест не должен закрыть окно")
		_edge(outside,true,id)
		_edge(outside,false,2)
		_edge(outside,false,id)
		_expect(dialog.visible, "Подложка · другой указатель не должен закрыть окно")
		_edge(outside,true,id)
		var motion = InputEventScreenDrag.new() if id >= 0 else InputEventMouseMotion.new()
		if id >= 0: motion.index = id
		motion.position = inside + Vector2(30,0)
		view.push_input(motion,true)
		_edge(outside,false,id)
		_expect(dialog.visible, "Подложка · перетаскивание с возвратом не должно закрыть окно")
		_edge(outside,true,id)
		_edge(outside,false,id)
		_expect(not dialog.visible and gallery.gold == 200, "Подложка · внешний клик должен отменить действие")
		await _settle()

func _payment() -> void:
	var cost := gallery.show_case(3)
	await _settle()
	_key(KEY_ENTER)
	_expect(not cost.visible and gallery.eggs == 1, "Стоимость · первый Enter должен отменить расход")
	await _settle()
	cost = gallery.show_case(3)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	await _settle()
	var top = gallery.get_child(-1)
	_expect(top != cost and top.cancel.has_focus(), "Подтверждение · нужен отдельный слой с безопасным фокусом")
	_key(KEY_TAB,true)
	_expect(top.close_button.has_focus(), "Подтверждение · Shift+Tab должен оставаться в окне")
	_key(KEY_TAB,true)
	_expect(top.action.has_focus(), "Подтверждение · обход должен замыкаться")
	_key(KEY_ESCAPE)
	_expect(cost.visible and cost.action.has_focus() and gallery.gold == 200,
		"Подтверждение · Esc должен вернуть управление без оплаты")
	await _settle()
	_key(KEY_ENTER)
	await _settle()
	top = gallery.get_child(-1)
	_key(KEY_ENTER)
	_expect(not top.visible and cost.visible and gallery.eggs == 1, "Подтверждение · первый Enter должен отменить расход")
	await _settle()
	_key(KEY_ENTER)
	await _settle()
	top = gallery.get_child(-1)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	top.action.pressed.emit()
	_expect(gallery.gold == 0 and gallery.eggs == 0 and not cost.visible, "Подтверждение · повтор не должен списать дважды")
	await _settle()
	cost = gallery.show_case(3)
	_expect(cost.action.disabled, "Стоимость · нехватка должна блокировать переход к оплате")
	_key(KEY_ESCAPE)
	await _settle()
