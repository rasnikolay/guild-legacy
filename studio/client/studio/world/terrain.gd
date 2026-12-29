extends Control

# Координаты на картине 1672 × 941. Подпись и указатель всегда следуют
# за той же точкой изображения, размер шрифта от приближения не зависит.
const UI := preload("res://studio/design/ui.gd")
const ART := preload("atlas.png")
const PINS := [Vector2(526,727),Vector2(1468,658),Vector2(845,460),Vector2(610,177),Vector2(1131,190)]
const ROMAN := ["I","II","III","IV","V"]
# Одна и та же система координат для маршрутов и добычи.
const SITES := {
	"wood":Vector2(464,528), "stone":Vector2(198,732), "wheat":Vector2(535,744),
	"marble":Vector2(880,761), "silver_ore":Vector2(239,378), "gold_ore":Vector2(852,466)
}
const LOCKED := Color("b0b4ba")
const ENTRY_ZOOM := 1.95
const PIN_RADIUS := 14
const GAP := 6
const DRAG_DISTANCE := 5
signal picked(index: int)
signal approached(index: int)
var _plots: Array = []

var zoom := 1.0
var frame := Rect2()
var tools_rect := Rect2()
var signs: Array[Rect2] = []
var _sizes: Array[Vector2] = []
var _center := Vector2(0.5,0.5)
var _names := []
var _entered := 0
var _complete := 0
var _choice := 0
var _hover := -1
var _pointer := Vector2(-1,-1)
var _held := false
var _drag := false
var _pressed := -1
var _start := Vector2.ZERO
var _origin := Vector2.ZERO
var _zoom_start := Vector2.INF
var _zoom_target := -1

func _ready() -> void:
	clip_contents=true
	focus_mode=FOCUS_ALL
	texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(_fit)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_exited.connect(_point.bind(Vector2(-1,-1)))
	visibility_changed.connect(_cancel)

func present(regions: Array,entered: int,complete: int,choice: int) -> void:
	_plots=[]
	_names=regions
	_entered=entered
	_complete=complete
	_choice=choice
	accessibility_name="Глава %s · %s. Стрелки влево и вправо выбирают главу."%[ROMAN[choice],regions[choice]]
	_fit()

func show_plots(plots: Array,choice: int) -> void:
	_plots=plots
	_names=plots.map(func(p): return p.name)
	_entered=plots.size()
	_choice=choice
	accessibility_name="Земли гильдии · %s. Стрелки выбирают участок."%_names[choice]
	_fit()

func _coords(i: int) -> Vector2:
	return PINS[i] if _plots.is_empty() else SITES[_plots[i].key]

func _cancel() -> void:
	_held=false
	_drag=false
	_zoom_start=Vector2.INF
	_point(Vector2(-1,-1))

func _after_gesture(p: Vector2) -> void:
	# Нажатую кнопку можно продолжать тянуть, но отпускание уже не щелчок.
	if _held:
		_drag=true
		_start=p
		_origin=frame.position
	_zoom_start=Vector2.INF
	_point(p)

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT: _cancel()

func overview() -> void:
	zoom=1.0
	_center=Vector2(0.5,0.5)
	_fit()

func magnify(ratio: float,anchor: Vector2) -> void:
	var next := clampf(zoom*ratio,1.0,3.0)
	if next<=1:
		overview()
		return
	var fixed := (anchor-frame.position)/frame.size
	_center=fixed+(size*0.5-anchor)/(frame.size*next/zoom)
	zoom=next
	_fit()

func reveal() -> void:
	if _names.is_empty() or signs.size()!=_names.size(): return
	if not _shown(_choice):
		_center=_coords(_choice)/ART.get_size()
		_fit()

func _pin(i: int) -> Vector2:
	return (frame.position+_coords(i)/ART.get_size()*frame.size).round()

func _fit() -> void:
	if size.x<1 or size.y<1: return
	var ratio := ART.get_size().aspect()
	var extent := Vector2(maxf(size.x,minf(size.x*1.10,size.y*ratio)),maxf(size.y,minf(size.y*1.24,size.x/ratio)))
	frame.size=extent*zoom
	_sizes.clear()
	for i in _names.size():
		var width := ceili(UI.face("control").get_string_size(_caption(i),HORIZONTAL_ALIGNMENT_LEFT,-1,_font_size()).x)
		width+=45 if i>=_entered else 26
		if not _plots.is_empty():
			var status := UI.face("text").get_string_size(_plot_status(_plots[i]),HORIZONTAL_ALIGNMENT_LEFT,-1,13)
			width=maxi(width,ceili(status.x)+24)
		_sizes.append(Vector2(width,40 if _plots.is_empty() else 56))
	_move(size*0.5-_center*frame.size)
	_after_gesture(_pointer)

func _move(offset: Vector2) -> void:
	frame.position=offset.clamp(size-frame.size,Vector2.ZERO)
	_center=(size*0.5-frame.position)/frame.size
	# Сначала оставляем место всем знакам. За краем или под кнопками
	# скрываем метку целиком, сохраняя её индекс на обоих слоях.
	var bounds := Rect2(Vector2.ZERO,size).grow(-3)
	var tools := tools_rect.grow(GAP)
	var occupied: Array[Rect2]=[tools]
	signs.clear()
	for i in _sizes.size():
		var pin := Rect2(_pin(i),Vector2.ZERO).grow(PIN_RADIUS)
		if bounds.encloses(pin) and not tools.intersects(pin):
			occupied.append(pin)
			signs.append(pin)
		else:
			signs.append(Rect2())
	for i in signs.size():
		if not signs[i].has_area(): continue
		signs[i]=_place(signs[i].get_center(),_sizes[i],bounds,occupied)
		if _shown(i): occupied.append(signs[i].grow(GAP))
	queue_redraw()

func _place(p: Vector2,extent: Vector2,bounds: Rect2,occupied: Array[Rect2]) -> Rect2:
	var x := roundf(clampf(p.x-extent.x/2,7,size.x-extent.x-7))
	var y := roundf(clampf(p.y-extent.y/2,7,size.y-extent.y-7))
	for corner in [Vector2(x,p.y+PIN_RADIUS),Vector2(x,p.y-PIN_RADIUS-extent.y),
			Vector2(p.x+PIN_RADIUS,y),Vector2(p.x-PIN_RADIUS-extent.x,y)]:
		var box := Rect2(corner,extent)
		if bounds.encloses(box) and not occupied.any(func(other): return other.intersects(box)):
			return box
	return Rect2()

func _font_size() -> int:
	return 14 if size.x<925 else 16

func _caption(i: int) -> String:
	if not _plots.is_empty(): return _names[i]
	return "%s   %s"%[ROMAN[i],_names[i]]

func _plot_status(plot: Dictionary) -> String:
	if plot.guard!="": return "+%s/мин"%plot.rate
	return "Без охраны" if plot.owned else "Свободна"

func _shown(i: int) -> bool:
	return signs[i].has_area()

func _at(p: Vector2) -> int:
	if not Rect2(Vector2.ZERO,size).has_point(p) or tools_rect.has_point(p): return -1
	for i in signs.size():
		if _shown(i) and (signs[i].has_point(p) or _pin(i).distance_to(p)<=PIN_RADIUS): return i
	return -1

func _point(p: Vector2) -> void:
	_pointer=p
	var i := -1 if _drag else _at(p)
	mouse_default_cursor_shape=CURSOR_DRAG if _drag else CURSOR_POINTING_HAND if i>=0 and i<_entered else CURSOR_MOVE
	if _hover==i: return
	_hover=i
	queue_redraw()

func _get_tooltip(at_position: Vector2) -> String:
	var i := _at(at_position)
	if i<0 or _drag: return ""
	if not _plots.is_empty(): return "%s · %s"%[_plots[i].name,_plots[i].resource_name]
	if i>=_entered: return "Закрыто · пройдите %s–40"%ROMAN[i-1]
	return "Выбрать главу "+ROMAN[i]

func _wheel(amount: float, point: Vector2) -> void:
	if amount<=0: return
	var i := _at(point)
	var before := zoom
	# У края плашка может перейти на другую сторону знака прямо под
	# указатель. Смещение центра щипка само по себе не меняет цель.
	var target := i if _zoom_start==Vector2.INF else _zoom_target
	_pointer=point
	# Подпись сохраняет размер. Привязка к её знаку удерживает всю метку под мышью.
	magnify(amount,_pin(i) if i>=0 else point)
	if amount>=1:
		_zoom_start=point
		_zoom_target=target
	if not _held and i==target and i>=0 and i<_entered and before<ENTRY_ZOOM and zoom>=ENTRY_ZOOM:
		approached.emit(i)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMagnifyGesture:
		_wheel(e.factor,e.position)
		accept_event()
	elif e is InputEventPanGesture:
		_move(frame.position-e.delta*26.0)
		_after_gesture(e.position)
		accept_event()
	elif e is InputEventMouseMotion:
		if e.position.distance_to(_zoom_start)>DRAG_DISTANCE: _zoom_start=Vector2.INF
		if _held and (_drag or e.position.distance_to(_start)>DRAG_DISTANCE):
			_drag=true
			_move(_origin+e.position-_start)
		_point(e.position)
	elif e is InputEventMouseButton:
		if e.pressed and not e.canceled and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_wheel(1.25 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 0.8,e.position)
			accept_event()
		elif e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed and not e.canceled:
				_held=true
				_drag=false
				_point(e.position)
				_pressed=_hover
				_start=e.position
				_origin=frame.position
				grab_focus()
			else:
				var i := _at(e.position)
				var click: bool= _held and not _drag and not e.canceled and e.position.distance_to(_start)<=DRAG_DISTANCE
				_cancel()
				if not e.canceled: _point(e.position)
				if click and i>=0 and i<_entered and i==_pressed: picked.emit(i)

func _draw() -> void:
	draw_texture_rect(ART,frame,false)
	for j in 28:
		var shade := Color(0.01,0.05,0.08,0.44*pow(1-j/28.0,2))
		draw_rect(Rect2(0,j*2,size.x,2),shade)
		draw_rect(Rect2(0,size.y-(j+1)*2,size.x,2),shade)
	for i in signs.size():
		if _shown(i): _sign(i)

func _sign(i: int) -> void:
	var p := _pin(i)
	var box := signs[i]
	var locked := i>=_entered
	var selected := not locked and i==_choice
	var tone := Color("7e8991") if locked else UI.GOLD
	var ink := UI.ON_GOLD if selected else LOCKED if locked else UI.TITLE
	for r in [16,12]:
		draw_circle(p,r,Color("03101e68"),true,-1,true)
	draw_set_transform(p,PI/4)
	draw_rect(Rect2(-7,-7,14,14),UI.DARK)
	draw_rect(Rect2(-7,-7,14,14),tone,false,1.5,true)
	draw_rect(Rect2(-4,-4,8,8),UI.FOCUS if selected else tone)
	draw_set_transform(Vector2.ZERO)
	var plate := UI.box(UI.GOLD if selected else Color("142532fa") if locked else Color("081822fa"),tone)
	plate.shadow_size=5
	plate.shadow_color=Color("010812aa")
	draw_style_box(plate,box)
	var hovering := _hover>=0 and _hover<_entered
	if (_hover==i and hovering) or (selected and has_focus() and not hovering):
		draw_style_box(UI.box(Color.TRANSPARENT,UI.FOCUS,1),box.grow(2))
	var icon := box.position+Vector2(box.size.x-17,20)
	if locked:
		draw_arc(icon+Vector2(0,-2),4,PI,TAU,14,ink,2,true)
		draw_rect(Rect2(icon-Vector2(6,2),Vector2(12,9)),ink)
		draw_circle(icon+Vector2(0,2),1.6,UI.DARK)
	var font := UI.face("control")
	var fs := _font_size()
	var line := box.position+Vector2(13,20+(font.get_ascent(fs)-font.get_descent(fs))*0.5)
	if locked:
		draw_string(font,line,_caption(i),HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
	else:
		draw_string(font,line,_caption(i),HORIZONTAL_ALIGNMENT_CENTER,box.size.x-26,fs,ink)
	if not _plots.is_empty():
		var plot: Dictionary=_plots[i]
		var guarded: bool=plot.guard!=""
		var state := _plot_status(plot)
		draw_string(UI.face("text"),box.position+Vector2(3,44),state,HORIZONTAL_ALIGNMENT_CENTER,box.size.x-6,13,UI.ON_GOLD if selected else UI.GOOD if guarded else UI.MUTED)
