extends Control

# Два слоя одной карты. Вход не запускает бой и не назначает караул.
const UI := preload("res://studio/design/ui.gd")
const Nav := preload("res://studio/navigation.gd")
const Terrain := preload("terrain.gd")
signal returned
signal destination(stage: int)
signal plot_requested(index: int)

var terrain := Terrain.new()
var stage := 1
var showing_lands := false
var _road := {}
var _plots: Array = []
var _site := 0
var _return_plot := -1
var _title := UI.label("Карта мира","title",UI.TITLE)
var _region := UI.label("","item",UI.TITLE)
var _subtitle := UI.label("","control",UI.GOLD)
var _progress := UI.label("","control")
var _count := UI.label("","control",UI.GOLD)
var _hint := UI.label("","note",UI.WARN)
var _header: Array[Button] = []
var _tools: Array[Button] = []
var _go: Button

func _ready() -> void:
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(terrain)
	terrain.picked.connect(_picked.bind(false))
	terrain.approached.connect(_picked.bind(true))
	for label in [_title,_region,_subtitle,_progress,_count,_hint]:
		add_child(label)
		label.mouse_filter=MOUSE_FILTER_IGNORE
		label.clip_text=true
	_count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	_header.append(_button("Back","‹  Во двор",returned.emit,"Во двор · Esc"))
	_header.append(_button("Chapters","Главы",set_layer.bind(false),"Карта глав · M"))
	_header.append(_button("Lands","Земли",set_layer.bind(true),"Добыча и караулы"))
	_tools.append(_button("Plus","+",_zoom.bind(1.25),"Приблизить · +"))
	_tools.append(_button("All","",terrain.overview,"Вся карта · 0"))
	_tools.append(_button("Minus","−",_zoom.bind(0.8),"Отдалить · −"))
	_tools[1].accessibility_name="Вся карта"
	_tools[1].draw.connect(_compass)
	for b in _tools:
		b.add_theme_font_size_override("font_size",24)
		b.add_theme_stylebox_override("normal",UI.box(Color("091724eb"),UI.BRONZE))
	_go=_button("Go","",_enter)
	_go.theme_type_variation=UI.button_variant("primary")
	_go.add_theme_font_size_override("font_size",17)
	resized.connect(_layout)

func _compass() -> void:
	var b := _tools[1]
	var at := b.size*0.5
	b.draw_arc(at,9,0,TAU,32,UI.GOLD,1.5,true)
	for j in 4:
		var ray := Vector2.UP.rotated(j*PI*0.5)
		b.draw_colored_polygon(PackedVector2Array([at+ray*13,at+ray.orthogonal()*2,at-ray.orthogonal()*2]),UI.GOLD)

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
	_plots=[]
	_site=0
	_return_plot=-1
	showing_lands=false
	terrain.overview()

func remember_plot(index: int) -> void:
	_return_plot=index

func open(road: Dictionary,selected: int,account: Dictionary={},lands:=false) -> void:
	showing_lands=lands
	_hint.text=""
	show()
	refresh(road,selected,account)
	if not showing_lands or _return_plot>=0: terrain.reveal()
	_return_plot=-1
	terrain.grab_focus()

func refresh(road: Dictionary,selected: int,account: Dictionary={}) -> void:
	_road=road
	var data: Variant=account.get("lands")
	_plots=data.plots if data is Dictionary and data.get("plots") is Array else []
	_header[2].visible=not _plots.is_empty()
	showing_lands=showing_lands and not _plots.is_empty()
	_site=clampi(_site,0,maxi(0,_plots.size()-1))
	if showing_lands and _return_plot>=0:
		for i in _plots.size():
			if int(_plots[i].index)==_return_plot:
				_site=i
				break
	stage=selected if _available(selected) or can_advance(road,selected) else _target()
	_layout()
	var active := get_viewport().gui_get_focus_owner()
	if active==null or (active is Button and active.disabled): terrain.grab_focus()

func show_error(message: String) -> void:
	_hint.text=message
	_hint.tooltip_text=message
	_layout()

func set_layer(lands: bool) -> void:
	if not is_visible_in_tree() or (lands and _plots.is_empty()): return
	showing_lands=lands
	_hint.text=""
	_layout()
	terrain.grab_focus()

static func can_advance(road: Dictionary,n: int) -> bool:
	return not road.is_empty() and int(road.goal)==0 and int(road.chapter)<road.regions.size() \
		and int(road.cleared)==int(road.chapter)*40 and n==int(road.cleared)+1

func _available(n: int) -> bool:
	return n>=1 and n<=int(_road.chapter)*40 and (n<=int(_road.cleared) or n==int(_road.goal))

func _target() -> int:
	if int(_road.goal)>0: return int(_road.goal)
	var last := int(_road.cleared)
	return last+1 if can_advance(_road,last+1) else last

func _number(n: int) -> String:
	return "%s–%d"%[Terrain.ROMAN[(n-1)/40],(n-1)%40+1]

func _enter() -> void:
	if not is_visible_in_tree(): return
	if showing_lands:
		plot_requested.emit(int(_plots[_site].index))
	elif _available(stage) or can_advance(_road,stage):
		destination.emit(stage)

func _picked(i: int,zoomed: bool) -> void:
	if not is_visible_in_tree(): return
	if showing_lands:
		if i<0 or i>=_plots.size(): return
		_site=i
		_update()
		return
	if i<0 or i>(_target()-1)/40: return
	if i!=(stage-1)/40: _select(mini(_target(),(i+1)*40))
	# Первый вход в новую главу сохраняет прогресс. Для него нужна отдельная кнопка.
	if not can_advance(_road,stage) and (not zoomed or i<int(_road.chapter)):
		_enter()

func _select(n: int) -> void:
	if not _available(n) and not can_advance(_road,n): return
	stage=n
	_hint.text=""
	_update()
	terrain.reveal()

func _zoom(amount: float) -> void:
	terrain.magnify(amount,terrain.size*0.5)

func key(e: InputEventKey) -> void:
	if not e.pressed or e.echo or e.is_command_or_control_pressed() or e.alt_pressed: return
	match e.keycode:
		KEY_ESCAPE: returned.emit()
		KEY_HOME,KEY_END:
			if showing_lands:
				_site=0 if e.keycode==KEY_HOME else _plots.size()-1
				_update()
				terrain.reveal()
			else:
				_select(_target() if e.keycode==KEY_HOME else mini(_target(),((stage-1)/40+1)*40))
			terrain.grab_focus()
		KEY_EQUAL,KEY_PLUS,KEY_KP_ADD: _zoom(1.25)
		KEY_MINUS,KEY_KP_SUBTRACT: _zoom(0.8)
		KEY_0,KEY_KP_0: terrain.overview()
		KEY_LEFT,KEY_RIGHT:
			if not terrain.has_focus(): return
			var step := 1 if e.keycode==KEY_RIGHT else -1
			if showing_lands:
				_site=clampi(_site+step,0,_plots.size()-1)
				_update()
				terrain.reveal()
			else:
				var i := (stage-1)/40+step
				if i>=0 and i<=(_target()-1)/40: _select(mini(_target(),(i+1)*40))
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
	var pad := 14 if narrow else 26
	var base := size.y-78
	var right := size.x-pad
	var w := 182 if narrow else 254
	var middle := size.x*0.34
	_place(_header[0],pad,7,106,44)
	_place(_title,pad+128,4,172,49)
	_place(_header[1],pad+312,7,100,44)
	_place(_header[2],pad+416,7,100,44)
	_place(terrain,0,58,size.x,base-58)
	for i in 3: _place(_tools[i],pad+i*44,74,44,42)
	var tools := _tools[0].get_rect().merge(_tools[2].get_rect())
	terrain.tools_rect=Rect2(tools.position-terrain.position,tools.size)
	_place(_subtitle,pad,base+8,middle-pad-6,24)
	_place(_region,pad,base+32,middle-pad-6,34)
	_region.add_theme_font_size_override("font_size",19 if narrow else 24)
	var line_end := right-w-(18 if narrow else 60)
	var span := line_end-middle
	_place(_progress,middle,base+(13 if not showing_lands else 8),span-(76 if not showing_lands else 0),28)
	_place(_count,middle if showing_lands else line_end-76,base+(13 if not showing_lands else 38),span if showing_lands else 76,28)
	_place(_hint,pad,base+4,right-w-2*pad,69)
	_place(_go,right-w,base+15,w,48)
	_update()

func _update() -> void:
	UI.select_tab(_header[1],not showing_lands)
	UI.select_tab(_header[2],showing_lands)
	for label in [_subtitle,_region,_progress,_count]: label.visible=_hint.text.is_empty()
	_hint.visible=not _hint.text.is_empty()
	_progress.tooltip_text=""
	if showing_lands:
		var plot: Dictionary=_plots[_site]
		_subtitle.text=plot.resource_name+"  ·  "+str(plot.stock)
		_region.text=plot.name
		_progress.text="Без караула" if plot.guard=="" else "Караул · "+plot.guard_name
		_progress.tooltip_text=_progress.text
		_count.text="Добыча  +%s/мин"%plot.rate if plot.guard!="" else "С караулом  +%s/мин"%plot.base_rate
		_count.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
		_go.text="К участку"
		_go.tooltip_text="Управление участком · "+plot.name
		terrain.show_plots(_plots,_site)
	else:
		var chapter := (stage-1)/40
		var cleared := int(_road.cleared)
		var done := clampi(cleared-chapter*40,0,40)
		_subtitle.text="Глава "+Terrain.ROMAN[chapter]
		_region.text=_road.regions[chapter]
		_count.text="%d из 40"%done
		_count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
		_progress.text="Пройдено" if done==40 else "Последний рубеж" if done==39 else "Путь главы"
		_go.text="Войти в главу "+Terrain.ROMAN[chapter] if can_advance(_road,stage) else "К этапу "+_number(stage)
		_go.tooltip_text="Открыть главу без боя"
		terrain.present(_road.regions,(_target()-1)/40+1,cleared/40,chapter)
	Nav.link([_header,_tools,[terrain],[_go]])
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),UI.PANEL)
	if _road.is_empty(): return
	for y in [57,terrain.get_rect().end.y]:
		draw_line(Vector2(0,y),Vector2(size.x,y),UI.BRONZE,1)
	if showing_lands or not _hint.text.is_empty(): return
	var local := int(_road.cleared)-(stage-1)/40*40
	var area := _count.get_rect()
	area=area.merge(_progress.get_rect())
	var length := (area.size.x-15)/4
	for i in 4:
		var bar := Rect2(area.position.x+i*(length+5),area.end.y+9,length,5)
		draw_rect(bar,UI.RULE)
		bar.size.x*=clampf((local-i*10)/10.0,0,1)
		draw_rect(bar,UI.GOLD)
