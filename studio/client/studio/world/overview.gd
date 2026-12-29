extends Control

# Карта только выбирает этап для показа. Команд похода у неё нет.
const UI := preload("res://studio/design/ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Terrain := preload("terrain.gd")
signal returned
signal destination(stage: int)

var terrain := Terrain.new()
var stage := 1
var _road := {}
var _title := UI.label("Карта мира","title")
var _progress := UI.label("","text",UI.MUTED)
var _region := UI.label("","item")
var _party := UI.label("","note",UI.GOLD)
var _top: Array[Button] = []
var _sections: Array[Button] = []
var _steps: Array[Button] = []
var _go: Button

func _ready() -> void:
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(terrain)
	terrain.picked.connect(_chapter)
	for label in [_title,_progress,_region,_party]:
		add_child(label)
		label.mouse_filter=MOUSE_FILTER_IGNORE
		label.clip_text=true
	_progress.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_top.append(_button("Back","‹  Назад",returned.emit,"Вернуться без выбора · Esc"))
	_top.append(_button("Plus","+",_zoom.bind(1.25),"Приблизить · +"))
	_top.append(_button("All","Вся",terrain.overview,"Вся карта · 0"))
	_top.append(_button("Minus","−",_zoom.bind(0.8),"Отдалить · −"))
	_top.append(_button("Target","",_home,"Показать текущий этап · Home"))
	for i in 4:
		_sections.append(_button("Section%d"%i,"%d–%d"%[i*10+1,i*10+10],_section.bind(i)))
	for i in 10:
		_steps.append(_button("Step%d"%i,"",_step.bind(i)))
	_go=_button("Go","",_enter,"Показать этап в главе без начала боя")
	_go.theme_type_variation=UI.button_variant("primary")
	resized.connect(_layout)

func _button(id: String,caption: String,action: Callable,hint := "") -> Button:
	var button := UI.button(caption)
	button.name=id
	button.custom_minimum_size.y=UI.HIT
	button.clip_text=true
	button.tooltip_text=hint
	button.pressed.connect(action)
	button.gui_input.connect(_release.bind(button))
	add_child(button)
	return button

func _release(e: InputEvent,button: Button) -> void:
	# Отпускание вне кнопки может прийти без промежуточного движения.
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and not e.pressed and not button.disabled:
		if e.canceled or not Rect2(Vector2.ZERO,button.size).has_point(e.position):
			button.disabled=true
			button.disabled=false

func reset() -> void:
	hide()
	_road={}
	terrain.overview()

func open(road: Dictionary,selected: int) -> void:
	show()
	refresh(road,selected)
	terrain.grab_focus()

func refresh(road: Dictionary,selected: int) -> void:
	_road=road
	stage=selected if _available(selected) else _target()
	_layout()
	terrain.reveal()
	var active := get_viewport().gui_get_focus_owner()
	if active==null or (active is Button and active.disabled): terrain.grab_focus()

func _available(n: int) -> bool:
	return n>=1 and n<=int(_road.chapter)*40 and (n<=int(_road.cleared) or n==int(_road.goal))

func _target() -> int:
	return int(_road.goal) if _road.goal>0 else int(_road.cleared)

func _number(n: int) -> String:
	return "%s–%d"%[Terrain.ROMAN[(n-1)/40],(n-1)%40+1]

func _enter() -> void:
	if visible and _available(stage): destination.emit(stage)

func _home() -> void:
	_select(_target())
	terrain.grab_focus()

func _chapter(i: int) -> void:
	_select(mini(_target(),(i+1)*40))

func _section(i: int) -> void:
	_select((stage-1)/40*40+i*10+1)

func _step(i: int) -> void:
	_select((stage-1)/10*10+i+1)

func _select(n: int) -> void:
	if not _available(n): return
	stage=n
	_update()
	terrain.reveal()

func _zoom(amount: float) -> void:
	terrain.magnify(amount,terrain.size*0.5)

func key(e: InputEventKey) -> void:
	if not e.pressed or e.echo: return
	match e.keycode:
		KEY_ESCAPE: returned.emit()
		KEY_HOME: _home()
		KEY_END: _chapter((stage-1)/40)
		KEY_EQUAL,KEY_PLUS,KEY_KP_ADD: _zoom(1.25)
		KEY_MINUS,KEY_KP_SUBTRACT: _zoom(0.8)
		KEY_0,KEY_KP_0: terrain.overview()
		KEY_LEFT,KEY_RIGHT:
			if not terrain.has_focus(): return
			var i := (stage-1)/40+(1 if e.keycode==KEY_RIGHT else -1)
			if i>=0 and i<int(_road.chapter): _chapter(i)
		KEY_ENTER,KEY_KP_ENTER,KEY_SPACE:
			if not terrain.has_focus(): return
			_enter()
		_: return
	get_viewport().set_input_as_handled()

func _place(node: Control,x: float,y: float,w: float,h: float) -> void:
	node.position=Vector2(x,y)
	node.size=Vector2(w,h)

func _layout() -> void:
	if not visible or _road.is_empty() or size.x<739: return
	var narrow := size.x<940
	var single := size.x>=1260
	var pad := 12 if narrow else 20
	var base := size.y-(78 if single else 132)
	var right := size.x-pad
	var tools := right-312
	_place(_top[0],pad,7,102,44)
	_place(_title,pad+118,5,172,48)
	_place(_progress,pad+290,5,tools-pad-302,48)
	for i in 3: _place(_top[i+1],tools+i*51,7,44,44)
	_place(_top[4],right-152,7,152,44)
	_place(terrain,0,58,size.x,base-58)
	var start := pad+(248 if single else 238 if narrow else 350)
	_place(_region,pad,base+10,start-pad-10,30)
	_place(_party,pad,base+40,start-pad-10,24)
	var span := 68.0 if single else (right-start+8)/4
	for i in 4: _place(_sections[i],start+i*span,base+13,span-8,43)
	var action := 218 if single or narrow else 280
	var first: float=start+span*4+12 if single else pad
	var step := (right-first-action-8)/10
	var row := base+(17 if single else 74)
	for i in 10: _place(_steps[i],first+i*step,row,step-6,44)
	_place(_go,right-action,row-2,action,48)
	_update()

func _update() -> void:
	var chapter := (stage-1)/40
	var place := (stage-1)/10
	var cleared := int(_road.cleared)
	var local := clampi(cleared-chapter*40,0,40)
	var target := "Цель" if _road.goal>0 else "Рубеж" if cleared<200 else "Финал"
	_top[4].text="%s  %s"%[target,_number(_target())]
	_progress.text=("Пройдено этапов   %d / 200" if size.x>=940 else "%d / 200")%cleared
	_region.text="%s  ·  %s"%[Terrain.ROMAN[chapter],_road.regions[chapter]]
	_party.text="Пройдено %d / 40   ·   В строю %d"%[local,_road.lines[chapter].size()]
	terrain.present(_road.regions,int(_road.chapter),cleared/40,chapter)
	for i in 4:
		var first := chapter*40+i*10+1
		var b := _sections[i]
		b.disabled=not _available(first)
		b.tooltip_text="К началу участка · "+_road.places[chapter*4+i] if not b.disabled else "Участок пока недоступен"
		b.theme_type_variation=UI.button_variant("selected" if i==place%4 else "normal")
	for i in 10:
		var n := place*10+i+1
		var b := _steps[i]
		b.text=str((n-1)%40+1)
		b.disabled=not _available(n)
		b.theme_type_variation=UI.button_variant("selected" if n==stage else "normal")
		b.tooltip_text=_number(n)+" · "+("Пройдено" if n<=cleared else "Цель" if not b.disabled else "Пока недоступно")
		b.accessibility_name=b.tooltip_text
	_go.text="К этапу %s\n%s"%[_number(stage),_road.places[place]]
	Nav.link([_top,[terrain],_sections,_steps+[_go]])
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),UI.PANEL)
	if _road.is_empty(): return
	for y in [57,terrain.get_rect().end.y]:
		draw_line(Vector2(0,y),Vector2(size.x,y),UI.BRONZE,2)
	var local := int(_road.cleared)-(stage-1)/40*40
	for i in 4:
		var bar := _sections[i].get_rect()
		bar.position.y=bar.end.y+4
		bar.size.y=4
		draw_rect(bar,UI.RULE)
		bar.size.x*=clampf((local-i*10)/10.0,0,1)
		draw_rect(bar,UI.GOLD)
