extends Button

# Карточка читает только строку своего окна. В прогнозе ещё нет экземпляра,
# а в итоге нет шанса, с которым он был выдан.
const Collection := preload("res://r02/gear/collection.gd")
const UI := preload("skin.gd")
const Art := preload("res://r02/gear/art.gd")
const WIDTH := 336
const GAP := 6
var source: Button
var pinned := false
var _returning := false
var _waiting: Button
var _row := {}
var _preview_left := 0.0
var _leave_timer := Timer.new()
var _close: Button
var _hint: Label


func _ready() -> void:
	name="DropCard"
	focus_mode=FOCUS_NONE
	mouse_default_cursor_shape=CURSOR_POINTING_HAND
	hide()
	set_process(false)
	# Небольшой зазор между значком и уже открытой карточкой.
	add_child(_leave_timer)
	_leave_timer.one_shot=true
	_leave_timer.wait_time=0.28
	_leave_timer.timeout.connect(dismiss)
	mouse_entered.connect(_leave_timer.stop)
	mouse_exited.connect(_leave)
	pressed.connect(_pin)
	get_parent_control().resized.connect(place)


static func _portrait(parent: Control, rect: Rect2, item: Dictionary) -> void:
	var canvas := Control.new()
	canvas.mouse_filter=MOUSE_FILTER_IGNORE
	parent.add_child(canvas)
	canvas.position=rect.position
	canvas.size=rect.size
	var art := Art.new(canvas)
	# Замыкание удерживает Art до удаления значка. Сам сигнал не хранит сильную ссылку на получателя.
	canvas.draw.connect(func(): art.icon(rect.size/2,int(item.slot),item,rect.size.x/2))


func icon(parent: Control, id: String, at: Vector2, row: Dictionary) -> Button:
	var item: Variant=row.get("item")
	if not item is Dictionary or not item.has_all(["slot","kind","power"]): return null
	if not (0<=int(item.slot) and int(item.slot)<16): return null
	var b := UI.button(parent,id,Rect2(at,Vector2(44,44)),"",_activate.bind(parent,id,row),"plain")
	b.accessibility_name="Свойства · "+str(row.title)
	if row.has("item_id"): b.accessibility_name+=" · №"+row.item_id
	if item.has("part"): b.accessibility_name+=" · "+Collection.source(item)
	_portrait(b,Rect2(3,3,38,38),item)
	b.mouse_entered.connect(_preview.bind(b,row))
	b.mouse_exited.connect(_leave.bind(b))
	b.focus_entered.connect(_preview.bind(b,row))
	b.focus_exited.connect(_leave.bind(b))
	return b


func _leave(b: Button=null) -> void:
	if b!=null and b==_waiting:
		dismiss()
	elif visible and not pinned and (b==null or b==source) and _leave_timer.is_inside_tree():
		_leave_timer.start()


func _preview(b: Button, row: Dictionary) -> void:
	if _returning or pinned or not b.is_visible_in_tree(): return
	_leave_timer.stop()
	if source==b or _waiting==b: return
	dismiss()
	_clear_row_hint(b)
	_waiting=b
	_row=row
	_preview_left=-1.0
	set_process(true)


func _clear_row_hint(b: Button) -> void:
	# При переходе клавиатурой Godot убирает подсказку другой строки
	# только в конце кадра. Скрываем её до появления нового номера.
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered and hovered!=b and hovered.get_parent()==b.get_parent() and not hovered.tooltip_text.is_empty():
		for hint in hovered.get_children(true):
			if hint is PopupPanel: hint.hide()
		# До появления PopupPanel у Godot уже запущен таймер наведения.
		# Сбрасываем его в этом же кадре, сохраняя подсказку для следующего наведения.
		hovered.hide()
		hovered.show()


func _process(delta: float) -> void:
	# Первый кадр включает время до наведения или Tab. Считаем только
	# полные интервалы и открываем карточку уже после последнего из них.
	if _preview_left<0.0:
		_preview_left=ProjectSettings.get_setting("gui/timers/tooltip_delay_sec",0.7)
		return
	if _preview_left>0.0:
		_preview_left=maxf(0.0,_preview_left-delta)
		return
	if not is_instance_valid(_waiting) or not _waiting.is_visible_in_tree():
		dismiss()
		return
	_show_card(_waiting,_row)


func _show_card(b: Button, row: Dictionary) -> void:
	_cancel_preview()
	_clear_row_hint(b)
	if source==b: return
	source=b
	_fill(row)
	place()
	show()


func _activate(parent: Control, id: String, row: Dictionary) -> void:
	_show_card(parent.get_node(NodePath(id)),row)
	_pin()


func _pin() -> void:
	if not visible: return
	pinned=true
	_leave_timer.stop()
	_hint.text="Карточка закреплена  ·  Esc"
	_hint.add_theme_color_override("font_color",UI.GOLD)
	_close.grab_focus()


func _cancel_preview() -> void:
	set_process(false)
	_waiting=null
	_row={}


func dismiss(restore := false) -> void:
	_cancel_preview()
	_leave_timer.stop()
	pinned=false
	var previous := source
	source=null
	hide()
	if restore and is_instance_valid(previous) and previous.is_visible_in_tree():
		_returning=true
		previous.grab_focus()
		_returning=false


func _input(e: InputEvent) -> void:
	if not is_visible_in_tree():
		if _waiting and e is InputEventKey and e.pressed and e.keycode in [KEY_ESCAPE,KEY_TAB,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
			_cancel_preview()
		return
	if e is InputEventKey and e.pressed:
		if e.keycode==KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			dismiss(true)
		elif e.keycode in [KEY_TAB,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
			dismiss(_close.has_focus())
	elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
		if not get_global_rect().has_point(e.position) and not source.get_global_rect().has_point(e.position):
			dismiss()


func place() -> void:
	if not is_instance_valid(source): return
	var area := get_parent_control()
	var anchor := Rect2(source.global_position-area.global_position,source.size)
	var x := anchor.position.x-WIDTH-GAP
	var y := anchor.get_center().y-size.y/2
	if x<8:
		# В узком окне оставляем строку сравнения доступной для нажатия.
		x=anchor.end.x+GAP
		y=anchor.end.y+2 if anchor.end.y+size.y+10<=area.size.y else anchor.position.y-size.y-2
	position=Vector2(clampf(x,8,area.size.x-WIDTH-8),clampf(y,8,area.size.y-size.y-8)).round()


func _fill(row: Dictionary) -> void:
	for child in get_children():
		if child==_leave_timer: continue
		remove_child(child)
		child.queue_free()
	var item: Dictionary=row.item
	var issued := row.has("item_id")
	var accent := Color.from_string(item.get("color",""),UI.GOLD)
	var frame := UI.box(Color("081821"),accent,2)
	frame.shadow_color=Color("010608cc")
	frame.shadow_size=12
	for state in ["normal","hover","pressed"]:
		add_theme_stylebox_override(state,frame)
	_portrait(self,Rect2(14,14,54,54),item)
	var title: String=row.title if issued else row.get("name",item.kind)
	UI.text(self,Rect2(78,9,198,54),title,19,UI.TITLE,false,true,true).name="Title"
	_close=UI.button(self,"Close",Rect2(WIDTH-54,10,44,44),"×",dismiss.bind(true),"plain")
	_close.accessibility_name="Закрыть карточку"
	_close.add_theme_font_size_override("font_size",26)
	_close.mouse_entered.connect(_leave_timer.stop)
	_close.mouse_exited.connect(_leave)
	var y := 76
	UI.line(self,Rect2(16,y,WIDTH-32,1),UI.BRONZE)
	if issued:
		var number := UI.text(self,Rect2(16,y+5,WIDTH-32,24),"№"+row.item_id,16,UI.GOLD,false,false,true)
		number.name="Number"
		# У полного u128 до 39 цифр. Номер из ответа остаётся строкой.
		if number.get_line_count()>1: number.size.y=48
		y+=int(number.size.y)+5
		var win := "Победа №%d"%row.win
		if title!=item.kind: win="%s  ·  %s"%[item.kind,win]
		UI.text(self,Rect2(16,y,WIDTH-32,25),win,16,UI.INK).name="Kind"
	else:
		if title!=item.kind:
			UI.text(self,Rect2(16,y+3,WIDTH-32,25),item.kind,16,UI.MUTED).name="Kind"
			y+=25
		var odds := "Впервые %d %%   ·   Повтор %d %%"%[row.first_pct,row.repeat_pct]
		if row.first_pct==0 and row.repeat_pct>0:
			odds="Только на повторах  ·  %d %%"%row.repeat_pct
		UI.text(self,Rect2(16,y+3,WIDTH-32,25),odds,16,UI.INK).name="Odds"
	y+=30
	UI.text(self,Rect2(16,y,148,27),item.get("stat","База +%d"%item.power),18,UI.GOOD).name="Power"
	UI.text(self,Rect2(164,y,156,27),item.get("quality",""),16,accent).name="Quality"
	y+=32
	if not str(item.get("property","")).is_empty():
		UI.text(self,Rect2(16,y,WIDTH-32,26),item.property,16,UI.INK).name="Property"
		y+=31
	if item.has("part"): y=_part(item,y)
	UI.line(self,Rect2(16,y,WIDTH-32,1))
	_hint=UI.text(self,Rect2(16,y+5,WIDTH-32,28),"Нажмите, чтобы закрепить",15,UI.MUTED,true)
	size=Vector2(WIDTH,y+40)


# И доска, и диалог принадлежат странице глав. В автономном предпросмотре
# можно показать условие пары даже без сведений о текущем герое.
func _part(item: Dictionary, y: int) -> int:
	UI.line(self,Rect2(16,y,WIDTH-32,1),UI.BRONZE)
	y+=5
	UI.text(self,Rect2(16,y,WIDTH-32,25),Collection.source(item),17,UI.GOLD).name="Part"
	y+=26
	var info := Collection.condition(item)
	var page := get_parent().get_parent()
	var view: Variant=page.get("view") if page else null
	if view is Dictionary:
		var family := Collection.family(view.get("collection",{}),int(item.part.family))
		if not family.is_empty():
			var state := "Надето %d/2"%family.count
			for missing: Dictionary in family.get("missing",[]):
				if missing.code==item.part.code:
					state+=" · нужна эта часть"
				else:
					state+=" · %s · %s"%[Collection.SLOTS[int(missing.slot)],Collection.stage(missing)]
			info=state+"\n"+info
	var details := UI.text(self,Rect2(16,y,WIDTH-32,24),info,15,UI.INK,false,false,true)
	details.name="Condition"
	details.size.y=details.get_line_count()*(details.get_line_height()+details.get_theme_constant("line_spacing"))
	return y+int(details.size.y)+6
