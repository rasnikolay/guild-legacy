extends Control

# Те же виджеты, что в Home. Ответы принадлежат только этому примеру.
const UI := preload("ui.gd")
const LedgerPanel := preload("res://studio/desktop/ledger_panel.gd")
const Lands := preload("res://studio/lands/lands.gd")
const FRAME := Vector2(1280,720)
const NAMES := ["Лес","Каменоломня","Поля","Мраморный карьер","Серебряный рудник","Золотой рудник"]
const CASES := ["С караулом","Без караула","Без данных"]
signal exited
var ledger := LedgerPanel.new()
var bar := ledger.bar
var lands := Lands.new()
var canvas := Control.new()
var back := UI.button("В галерею")
var options := UI.row()
var summary := UI.paragraph("")
var note := UI.paragraph("", "note")
var _controls := CenterContainer.new()
var _home := {}
var _window: Window
var _original_size := Vector2i.ZERO

func _ready() -> void:
	if get_viewport() == get_window() and get_tree().current_scene == get_parent():
		_window = get_window()
		_original_size = _window.content_scale_size
		_window.size_changed.connect(_resize_preview)
		_resize_preview()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme_for()
	add_child(_controls)
	_controls.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",UI.box(UI.PANEL,UI.BRONZE))
	_controls.add_child(frame)
	var stack := UI.column()
	stack.custom_minimum_size.x = UI.FORM
	frame.add_child(UI.inset(stack,UI.BLOCK))
	var title := UI.row()
	stack.add_child(title)
	var heading := UI.label("Запасы и люди","title")
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_child(heading)
	back.custom_minimum_size.x = 124
	back.pressed.connect(func(): exited.emit())
	title.add_child(back)
	stack.add_child(UI.rule())
	stack.add_child(options)
	for i in CASES.size():
		var tab := UI.button(CASES[i])
		tab.pressed.connect(present.bind(i))
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		options.add_child(tab)
	stack.add_child(summary)
	stack.add_child(note)
	canvas.mouse_filter = MOUSE_FILTER_IGNORE
	canvas.size = FRAME
	add_child(canvas)
	ledger.mount(canvas)
	ledger.land_requested.connect(_open_lands)
	ledger.visibility_changed.connect(_toggle_controls)
	add_child(lands)
	lands.requested.connect(_answer)
	lands.closed.connect(_return_to_strip)
	resized.connect(_fit)
	_fit()
	present(0)
	bar.lands.grab_focus()

func _toggle_controls() -> void:
	# В узком окне часть карточки лежит за пределами холста двора.
	_controls.focus_behavior_recursive = FOCUS_BEHAVIOR_DISABLED if ledger.visible else FOCUS_BEHAVIOR_INHERITED
	_controls.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if ledger.visible else MOUSE_BEHAVIOR_INHERITED

func _resize_preview() -> void:
	var target := _window.size.max(Vector2i(740,720))
	if _window.content_scale_size != target:
		_window.content_scale_size = target

func _exit_tree() -> void:
	if is_instance_valid(_window):
		_window.size_changed.disconnect(_resize_preview)
		_window.content_scale_size = _original_size

func _fit() -> void:
	# Двор использует keep на 1280×720. Галерея уже получает логический
	# размер после деления на масштаб. Применяем компенсацию ровно один раз.
	var pixel := minf(size.x / FRAME.x, size.y / FRAME.y)
	if pixel <= 0: return
	canvas.scale = Vector2.ONE * pixel
	canvas.position = ((size - FRAME * pixel)/2).round()
	var unit := 1.0 / pixel
	ledger.layout(clampf(unit,1.0,1.75))
	bar.unit = minf(unit,1.75)
	bar.arrange()
	_controls.offset_top = canvas.position.y + bar.size.y * pixel + UI.TIGHT

func present(index: int) -> void:
	_home = _snapshot(index)
	ledger.present(_home)
	for i in options.get_child_count():
		var button := options.get_child(i) as Button
		button.theme_type_variation = UI.button_variant("selected" if i == index else "normal")
		button.text = ("✓  " if i == index else "") + CASES[i]
	summary.text = [
		"Лев охраняет лес. Нажмите «Брёвна» на полосе или выберите участок через «Земли».",
		"Добыча остановлена. Сплав закрыт, запасы земель сохранены.",
		"Сведений о землях пока нет. Кнопка «Земли» остаётся доступной."
	][index]
	note.text = "«Все ресурсы» покажет запасы и занятость спутников. В этом примере изменения не сохраняются."

func _snapshot(index: int) -> Dictionary:
	if index == 2: return {}
	var active := index == 0
	var plots := []
	for i in NAMES.size():
		var guarded := active and i == 0
		plots.append({
			"index":i, "name":NAMES[i], "key":Lands.Stock.KEYS[i],
			"resource_name":LedgerPanel.Ledger.NAMES[Lands.Stock.KEYS[i]],
			"stock":str([47,16,9,0,0,0][i]), "owned":i < 2,
			"guard":"3" if guarded else "", "guard_name":"Лев" if guarded else "",
			"rate":"12" if guarded else "0", "base_rate":"12", "upgraded_rate":"18",
			"level":0, "remaining_secs":0, "duration_secs":20, "can_upgrade":false,
			"cost":["20","10","0","0","0","0"], "deficit":["0","0","0","0","0","0"],
			"reason":"Изменения недоступны в галерее."
		})
	return {
		"campaign_id":"gallery","revision":"1","gold":"229","metal":"35","alloy":"4","founder_id":"1",
		"heroes":[{"id":"1","name":"Рен"},{"id":"2","name":"Арина"},{"id":"3","name":"Лев"}],
		"yard":{"workshop":active, "line":["1","2"], "flows":{"gold":[],"metal":[],"alloy":[]},
			"heroes":[{"hero_id":"1","free":true},{"hero_id":"2","free":true},
				{"hero_id":"3","free":not active,"on_guard":active}]},
		"lands":{"key":"gallery","revision":"1","now":"100","plots":plots,"recruits":[],
			"candidates":[{"name":"Арина","id":"2","free":true,"in_line":true,"on_guard":false,"reason":""},
				{"name":"Лев","id":"3","free":not active,"in_line":false,"on_guard":active,
					"reason":"В карауле" if active else ""}]}
	}

func _open_lands(index: int) -> void:
	canvas.hide()
	_controls.hide()
	lands.open(index)

func _answer(request: Dictionary) -> void:
	# Имитация чтения и расчёта при входе/выходе. Нет подключения к адаптеру.
	var read_only: bool = request.op == "lands" or request.get("order",{}).get("action") == "settle"
	lands.receive({"ok":read_only, "home":_home, "error":
		"Нет данных о землях." if _home.is_empty() else "Изменения недоступны в галерее."})

func _return_to_strip() -> void:
	canvas.show()
	_controls.show()
	bar.lands.grab_focus()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or lands.visible: return
	if ledger.visible:
		ledger.handle(event)
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		exited.emit()
