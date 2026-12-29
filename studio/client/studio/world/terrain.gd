extends Control

# Координаты на картине 1672 × 941. Подпись и указатель всегда следуют
# за той же точкой изображения, размер шрифта от приближения не зависит.
const UI := preload("res://studio/design/ui.gd")
const ART := preload("atlas.png")
const PINS := [Vector2(526,727),Vector2(1468,658),Vector2(845,460),Vector2(610,177),Vector2(1131,190)]
const ROMAN := ["I","II","III","IV","V"]
signal picked(index: int)

var zoom := 1.0
var frame := Rect2()
var signs: Array[Rect2] = []
var _center := Vector2(0.5,0.5)
var _names := []
var _entered := 0
var _complete := 0
var _choice := 0
var _hover := -1
var _held := false
var _drag := false
var _start := Vector2.ZERO
var _origin := Vector2.ZERO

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
	_names=regions
	_entered=entered
	_complete=complete
	_choice=choice
	accessibility_name="Глава %s · %s. Стрелки влево и вправо выбирают главу."%[ROMAN[choice],regions[choice]]
	_fit()

func _cancel() -> void:
	_held=false
	_drag=false
	_point(Vector2(-1,-1))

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
	if _names.is_empty(): return
	if not Rect2(Vector2.ZERO,size).encloses(signs[_choice].grow(5).expand(_pin(_choice)-Vector2(0,14))):
		_center=PINS[_choice]/ART.get_size()
		_fit()

func _pin(i: int) -> Vector2:
	return (frame.position+PINS[i]/ART.get_size()*frame.size).round()

func _fit() -> void:
	_cancel()
	if size.x<1 or size.y<1: return
	var ratio := ART.get_size().aspect()
	var extent := Vector2(maxf(size.x,minf(size.x*1.04,size.y*ratio)),maxf(size.y,minf(size.y*1.12,size.x/ratio)))
	frame.size=extent*zoom
	_move(size*0.5-_center*frame.size)

func _move(offset: Vector2) -> void:
	frame.position=offset.clamp(size-frame.size,Vector2.ZERO)
	_center=(size*0.5-frame.position)/frame.size
	signs.clear()
	for i in _names.size():
		var width := ceili(UI.face("control").get_string_size(_caption(i),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+46
		var point := _pin(i)
		var x := clampf(point.x-width/2.0,7,size.x-width-7)
		var y := point.y+14 if point.y+60<=size.y else point.y-54
		signs.append(Rect2(roundf(x),y,width,40))
	queue_redraw()

func _caption(i: int) -> String:
	return "%s   %s"%[ROMAN[i],_names[i]]

func _shown(i: int) -> bool:
	return Rect2(Vector2.ZERO,size).grow(-3).has_point(_pin(i))

func _at(p: Vector2) -> int:
	if not Rect2(Vector2.ZERO,size).has_point(p): return -1
	for i in signs.size():
		if _shown(i) and (signs[i].has_point(p) or _pin(i).distance_to(p)<=14): return i
	return -1

func _point(p: Vector2) -> void:
	var i := _at(p)
	mouse_default_cursor_shape=CURSOR_DRAG if _drag else CURSOR_POINTING_HAND if i>=0 and i<_entered else CURSOR_MOVE
	if _hover==i: return
	_hover=i
	queue_redraw()

func _get_tooltip(at_position: Vector2) -> String:
	var i := _at(at_position)
	if i<0 or _drag: return ""
	if i>=_entered: return "Сначала войдите в главу "+ROMAN[_entered] if _complete==_entered else "Сначала пройдите %s–40."%ROMAN[_entered-1]
	return "Выбрать главу "+ROMAN[i]

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if _held and (_drag or e.position.distance_to(_start)>5):
			_drag=true
			_move(_origin+e.position-_start)
		_point(e.position)
	elif e is InputEventMouseButton:
		if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			magnify(1.25 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 0.8,e.position)
		elif e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed and not e.canceled:
				_held=true
				_drag=false
				_start=e.position
				_origin=frame.position
				grab_focus()
			else:
				var i := _at(e.position)
				var click: bool= _held and not _drag and not e.canceled and e.position.distance_to(_start)<=5
				_cancel()
				if click and i>=0 and i<_entered and i==_at(_start): picked.emit(i)

func _draw() -> void:
	draw_texture_rect(ART,frame,false)
	for i in signs.size():
		if _shown(i): _sign(i)

func _sign(i: int) -> void:
	var p := _pin(i)
	var box := signs[i]
	var locked := i>=_entered
	var selected := i==_choice
	var tone := UI.MUTED if locked else UI.GOLD
	var ink := UI.ON_GOLD if selected else UI.MUTED if locked else UI.TITLE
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
	if selected:
		var tip := box.get_center()+Vector2(0,29)
		draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-10,-10),tip+Vector2(10,-10)]),UI.FOCUS)
	if (selected and has_focus()) or (_hover==i and not locked):
		draw_style_box(UI.ring(),box)
	var icon := box.position+Vector2(17,20)
	if locked:
		draw_arc(icon+Vector2(0,-2),4,PI,TAU,14,ink,2,true)
		draw_rect(Rect2(icon-Vector2(6,2),Vector2(12,9)),ink)
		draw_circle(icon+Vector2(0,2),1.6,UI.DARK)
	elif i<_complete:
		draw_polyline(PackedVector2Array([icon+Vector2(-6,0),icon+Vector2(-2,5),icon+Vector2(6,-6)]),UI.ON_GOLD if selected else UI.GOOD,2.4,true)
	else:
		draw_circle(icon,6,ink,false,2,true)
		draw_circle(icon,2,ink,true,-1,true)
	var font := UI.face("control")
	draw_string(font,box.position+Vector2(32,20+(font.get_ascent(16)-font.get_descent(16))*0.5),_caption(i),HORIZONTAL_ALIGNMENT_LEFT,-1,16,ink)
