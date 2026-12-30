extends Control

# Подложка не полагается на получателя отпускания. С обеих сторон
# проверяем реальное положение указателя относительно панели.
const UI := preload("skin.gd")
const Nav := preload("res://studio/navigation.gd")
signal closed
var sheet := Panel.new()
var card := preload("drop_card.gd").new()
var origin: Control
var pointer := -2
var start := Vector2.ZERO
var dragged := false
var focusables: Array[Control] = []
var x_button: Button
var background: Control

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter=MOUSE_FILTER_STOP
	UI.line(self,Rect2(Vector2.ZERO,size),Color("01080fc4")).set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(sheet)
	add_child(card)
	sheet.mouse_filter=MOUSE_FILTER_STOP
	resized.connect(_center)
	var skin := UI.box(UI.PANEL,UI.BRONZE)
	skin.shadow_color=Color("01080fa4")
	skin.shadow_size=22
	sheet.add_theme_stylebox_override("panel",skin)
	hide()

func open_panel(title: String, source: Control, area: Control, h: float) -> void:
	pointer=-2
	origin=source
	background=area
	background.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_DISABLED
	background.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
	show()
	reset(title,h)

func reset(title: String,h: float) -> void:
	card.dismiss()
	pointer=-2
	focusables.clear()
	for node in sheet.get_children():
		sheet.remove_child(node)
		node.queue_free()
	sheet.size=Vector2(minf(624,size.x-40),minf(h,size.y-28))
	_center()
	UI.text(sheet,Rect2(32,26,sheet.size.x-116,44),title,28,UI.TITLE,false,true)
	x_button=UI.button(sheet,"Close",Rect2(sheet.size.x-74,26,44,44),"×",close,"plain")
	x_button.add_theme_font_size_override("font_size",26)
	x_button.tooltip_text="Закрыть · Esc"
	UI.line(sheet,Rect2(32,86,sheet.size.x-64,1))

func _center() -> void:
	pointer=-2
	sheet.position=((size-sheet.size)/2).round()
	card.place()

func seal(target := "", rows: Array = [], previous := -1) -> void:
	focusables.clear()
	# После смены занятости прежний индекс может указывать на чужую строку.
	# У отключённого действия сначала ищем соседа в текущем порядке кнопок.
	var buttons := sheet.get_children() as Array
	buttons.append_array(rows)
	var next: Control
	var fallback: Control
	for b in buttons:
		if not b is Button: continue
		if not b.disabled and b.visible:
			focusables.append(b)
			if str(b.name)==target: next=b
		elif str(b.name)==target and focusables.size()>1:
			fallback=focusables.back()
	Nav.link([focusables])
	if not next: next=fallback
	if not next and previous>0:
		next=focusables[mini(previous,focusables.size()-1)]
	if next not in focusables:
		next=focusables[1] if focusables.size()>1 else x_button
	next.grab_focus()

func close() -> void:
	if not visible: return
	card.dismiss()
	pointer=-2
	hide()
	background.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_INHERITED
	background.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_INHERITED
	if is_instance_valid(origin) and origin.is_visible_in_tree() and origin.focus_mode!=FOCUS_NONE:
		origin.grab_focus()
	closed.emit()

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if e is InputEventKey and e.pressed:
		if e.keycode==KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close()
		elif e.keycode==KEY_TAB or e.keycode in [KEY_LEFT,KEY_UP,KEY_RIGHT,KEY_DOWN]:
			get_viewport().set_input_as_handled()
			var index := focusables.find(get_viewport().gui_get_focus_owner())
			var back: bool=e.shift_pressed or e.keycode in [KEY_LEFT,KEY_UP]
			focusables[posmod(index+(-1 if back else 1),focusables.size())].grab_focus()
	elif e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.device!=InputEvent.DEVICE_ID_EMULATION:
		# Окно получает ввод раньше страницы, которая поглощает второй щелчок.
		# За это время кнопка открытия уже могла оказаться под подложкой.
		_edge(-1,e.position,e.pressed,e.canceled or (e.pressed and e.double_click))
	elif e is InputEventScreenTouch:
		_edge(e.index,e.position,e.pressed,e.canceled)
	elif e is InputEventMouseMotion and pointer==-1:
		dragged=dragged or start.distance_to(e.position)>5.0
	elif e is InputEventScreenDrag and e.index==pointer:
		dragged=dragged or start.distance_to(e.position)>5.0

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		pointer=-2

func _edge(id: int,p: Vector2,pressed: bool,canceled: bool) -> void:
	if card.visible and card.get_global_rect().has_point(p):
		pointer=-2
		return
	var outside := not sheet.get_global_rect().has_point(p)
	if canceled:
		pointer=-2
	elif pressed:
		if pointer!=-2:
			dragged=true
			return
		start=p
		dragged=not outside
		pointer=id
	else:
		var dismiss := pointer==id and not dragged and outside and p.distance_to(start)<=5.0
		pointer=-2
		if dismiss:
			get_viewport().set_input_as_handled()
			close()
