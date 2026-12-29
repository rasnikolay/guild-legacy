extends "res://verification/desktop_entry.gd"

# Те же условия запуска, что у world.gd. Сцену карты проверяем на копии
# ответа, чтобы перехватить вход до перехода с карты.
const Overview := preload("res://studio/world/overview.gd")
var atlas := Overview.new()
var terrain := atlas.terrain
var clicks := []
var entries := []

func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_user_data_dir().begins_with(home+"/")
			and OS.get_environment("CFFIXED_USER_HOME")==home and AudioServer.get_driver_name()=="Dummy","изоляция"): return
	if not await _start(): return
	game._send({"op":"chapters"})
	if not await _page("chapters"): return
	var road: Dictionary=game.get_node("Chapters").view.duplicate(true)
	var account: Dictionary=game.snapshot.duplicate(true)
	root.remove_child(game)
	game.free()
	root.add_child(atlas)
	atlas.set_anchors_preset(Control.PRESET_TOP_LEFT)
	terrain.picked.connect(func(i): clicks.append(i))
	terrain.approached.connect(func(i): entries.append(i))
	atlas.open(road,1,account)
	for width in [740,1280]:
		atlas.size=Vector2(width,720)
		atlas.set_layer(false)
		terrain.overview()
		if not _locked(): return
		if not _gestures(): return
		if not _switch_while_pressed(): return
		for pinch in [false,true]:
			if not _edge_zoom(pinch): return
		if not _select(): return
		if not _reveal(): return
		if not _layout(): return
	if errors.failed:
		quit(1)
		return
	print("GL_WORLD_MARKS_OK")
	quit()

func _mouse(p: Vector2,down: bool,button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position=terrain.global_position+p
	event.button_index=button
	event.pressed=down
	root.push_input(event,true)

func _motion(p: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position=terrain.global_position+p
	event.button_mask=MOUSE_BUTTON_MASK_LEFT
	root.push_input(event,true)

func _zoom(p: Vector2,pinch: bool) -> void:
	if pinch:
		var event := InputEventMagnifyGesture.new()
		event.position=terrain.global_position+p
		event.factor=1.25
		root.push_input(event,true)
	else:
		_mouse(p,true,MOUSE_BUTTON_WHEEL_UP)
		_mouse(p,false,MOUSE_BUTTON_WHEEL_UP)

func _locked() -> bool:
	for i in range(1,terrain.signs.size()):
		for pinch in [false,true]:
			var p := terrain._pin(i) if pinch else terrain.signs[i].get_center()
			_mouse(p,true)
			_mouse(p,false)
			for tick in 3: _zoom(p,pinch)
			if not _check(terrain.zoom>=terrain.ENTRY_ZOOM and clicks.is_empty() and entries.is_empty(),
					"закрытая метка не должна допускать выбор и вход"): return false
			terrain.overview()
	return true

func _gestures() -> bool:
	var p := terrain.signs[0].get_center()
	_mouse(p,true)
	var pan := InputEventPanGesture.new()
	pan.position=terrain.global_position+p
	pan.delta=Vector2(0.1,0)
	root.push_input(pan,true)
	_mouse(p,false)
	if not _check(clicks.is_empty(),"после панорамирования отпускание не должно выбирать главу"): return false
	_mouse(p,true)
	_motion(p+Vector2(18,0))
	_motion(p)
	_mouse(p,false)
	if not _check(clicks.is_empty(),"возврат после перетаскивания не должен выбирать главу"): return false
	_mouse(p,true)
	for tick in 3: _zoom(p,true)
	_mouse(p,false)
	return _check(terrain.zoom>=terrain.ENTRY_ZOOM and entries.is_empty() and clicks.is_empty(),
			"приближение с зажатой кнопкой и её отпускание не должны открывать главу")

func _switch_while_pressed() -> bool:
	terrain.overview()
	var p := terrain.signs[0].get_center()
	_mouse(p,true)
	atlas.set_layer(true)
	atlas.set_layer(false)
	_mouse(p,false)
	return _check(clicks.is_empty(),"после смены слоя отпускание не должно выбирать метку")

func _edge_zoom(pinch: bool) -> bool:
	terrain.overview()
	terrain.magnify(1.5,terrain.size*0.5)
	terrain._move(terrain.frame.position+Vector2(0,terrain.size.y-59-terrain._pin(0).y))
	var p := terrain._pin(0)-Vector2(0,34)
	if not _check(terrain._at(p)==-1,"приближение должно начаться на фоне"): return false
	_zoom(p,pinch)
	if not _check(terrain._at(p)==0,"плашка должна перейти над знаком к указателю"): return false
	if pinch: p+=Vector2(8,0)
	_zoom(p,pinch)
	return _check(terrain.zoom>=terrain.ENTRY_ZOOM and entries.is_empty(),"смещение плашки не должно открывать главу")

func _select() -> bool:
	for lands in [false,true]:
		atlas.set_layer(lands)
		terrain.overview()
		var i := 1 if lands else 0
		var p := terrain.signs[i].position+Vector2(6,20)
		_mouse(p,true)
		_mouse(p,false)
		if not _check(clicks==[i] and terrain._hover==i,"щелчок у края плашки должен выбрать свою метку"): return false
		clicks.clear()
		for tick in 3: _zoom(p,lands)
		if not _check(entries==[i],"приближение у края плашки должно выбрать только свою метку"): return false
		entries.clear()
	return true

func _reveal() -> bool:
	atlas.terrain.grab_focus()
	var key := InputEventKey.new()
	key.keycode=KEY_HOME
	key.pressed=true
	atlas.key(key)
	var i := atlas._site
	terrain.magnify(2.0,terrain.size*0.5)
	var under := Vector2(90,35)
	terrain._move(terrain.frame.position+under-terrain._pin(i))
	if not _check(not terrain._shown(i) and terrain._at(under)<0,"знак за кнопками не должен принимать ввод"): return false
	var frame := terrain.frame
	atlas.set_layer(false)
	atlas.set_layer(true)
	if not _check(terrain.frame.is_equal_approx(frame),"смена слоя не должна менять камеру"): return false
	terrain.reveal()
	return _check(terrain._shown(i) and terrain.frame.size==frame.size and _geometry(),
			"возврат должен показать знак и плашку участка с прежним масштабом")

func _layout() -> bool:
	for lands in [false,true]:
		atlas.set_layer(lands)
		for factor in [1.0,1.25,1.94,2.0,3.0]:
			terrain.overview()
			terrain.magnify(factor,terrain.size*0.5)
			for x in 9:
				for y in 9:
					terrain._move((terrain.size-terrain.frame.size)*Vector2(x,y)/8)
					if not _geometry(): return false
	return true

func _geometry() -> bool:
	var bounds := Rect2(Vector2.ZERO,terrain.size)
	var tools := atlas._tools[0].get_rect().merge(atlas._tools[2].get_rect())
	tools.position-=terrain.position
	var used := [tools]
	for i in terrain.signs.size():
		var p := terrain._pin(i)
		var pin := Rect2(p-Vector2(14,14),Vector2(28,28))
		var box := terrain.signs[i]
		var where := "%s, %s, %d, %s, %s"%[terrain.size,terrain.frame,i,p,box]
		if not terrain._shown(i):
			if not _check(not bounds.grow(-5).encloses(pin) or tools.grow(6).intersects(pin),"потерян видимый знак "+where): return false
			continue
		if not _check(bounds.encloses(pin) and bounds.encloses(box) and box.grow(15).has_point(p)
				and not box.intersects(pin),"границы и привязка метки "+where): return false
		for other: Rect2 in used:
			if not _check(not other.intersects(box) and not other.intersects(pin),"пересечение %s с %s"%[where,other]): return false
		used.append(box)
		used.append(pin)
		if not _check(terrain._at(p)==i and terrain._at(box.get_center())==i,"попадание "+where): return false
	return true
