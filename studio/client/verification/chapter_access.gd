extends "res://verification/desktop_entry.gd"

# Изолированный профиль как в world.gd. Меняем только копию ответа.
const Page := preload("res://studio/chapters/page.gd")
var screen := Page.new()
var road: Dictionary
var account: Dictionary
var sent := []

func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_user_data_dir().begins_with(home+"/")
			and OS.get_environment("CFFIXED_USER_HOME")==home and AudioServer.get_driver_name()=="Dummy","изоляция"): return
	if not await _start(): return
	game._send({"op":"chapters"})
	if not await _page("chapters"): return
	road=game.get_node("Chapters").view.duplicate(true)
	account=game.snapshot.duplicate(true)
	root.remove_child(game)
	game.free()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.requested.connect(func(command): sent.append(command))
	for width in [740,1280]:
		for scale_factor in [1.0,1.25]:
			root.size=Vector2i(width,720)
			root.content_scale_factor=scale_factor
			for i in 3: await process_frame
			for cleared in [0,2,9,10,40]:
				_show(cleared)
				if not _navigation(): return
				if not _availability(cleared): return
				if not _blocked(cleared) or not _preparation(cleared): return
				if cleared==2 and not _gestures(): return
				if cleared==10 and not _sections(): return
			if not _boundary(): return
			if not _stale() or not _stale_preparation(): return
			if not _still(): return
	if not _check(sent.is_empty() and not errors.failed,"осмотр пути не должен отправлять команды"): return
	print("GL_CHAPTER_ACCESS_OK")
	quit()

func _navigation() -> bool:
	var target: Button=screen.labels.get_node("Target")
	if not _check(target.text.is_empty() and target.tooltip_text=="К цели" and target.accessibility_name=="К цели"
			and target.size.x>=112 and target.size.y>=44,"у мишени есть подсказка, доступное имя и прежняя область нажатия"): return false
	var last := target.get_rect()
	for i in [3,2,1,0]:
		var b: Button=screen.labels.get_node("Section%d"%i)
		var r := b.get_rect()
		if not _check(r.size.y==last.size.y and r.size.x>=62 and r.position.y==last.position.y
				and is_equal_approx(r.end.x,last.position.x),"отрезки должны образовать непрерывную строку без перекрытий"): return false
		for style in ["normal","disabled","focus","pressed","hover"]:
			if not _check(b.get_theme_stylebox(style) is StyleBoxEmpty and target.get_theme_stylebox(style) is StyleBoxEmpty,
					"у пути и мишени не должно быть прямоугольных рамок"): return false
		var font := b.get_theme_font("font")
		var width := font.get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x
		if not _check(width+(15 if b.disabled else 0)<=b.size.x,"диапазон и замок должны помещаться"): return false
		last=r
	return true

func _still() -> bool:
	var original: Variant=account.get("reduced_motion",false)
	account.reduced_motion=true
	_show(10)
	_click(screen.labels.get_node("Section0"))
	_click(screen.labels.get_node("Target"))
	account.reduced_motion=original
	return _check(screen.selected==11 and screen.field.position.x==screen._gutter and screen.field.modulate.a==1.0,
			"при снижении движения мишень сразу возвращает к цели без сдвига и затухания")

func _show(cleared: int) -> void:
	var data := road.duplicate()
	data.copy=false
	data.chapter=1
	data.receipt=null
	data.cleared=cleared
	data.goal=0 if cleared==40 else cleared+1
	screen.present(data,account,false,true)
	screen.world._select(mini(cleared+1,40))
	_click(screen.world.get_node("Go"))

func _availability(cleared: int) -> bool:
	var last := mini(cleared+1,40)
	if not _check(screen.board.visible and screen.selected==last,"открыта доступная цель %d"%last): return false
	for i in 4:
		var b: Button=screen.labels.get_node("Section%d"%i)
		var locked := i*10+1>last
		if not _check(b.disabled==locked and (b.focus_mode==Control.FOCUS_NONE)==locked,
				"доступность отрезка %d при %d"%[i,cleared]): return false
		if locked:
			_click(b)
			if not _check(screen.selected==last,"закрытый отрезок не должен принимать щелчок"): return false
	for i in 10:
		var b: Button=screen.field.layer.get_child(i)
		var n := screen._index()*10+i+1
		if not _check(b.disabled==(n>last) and (b.focus_mode==Control.FOCUS_NONE)==b.disabled,
				"доступность этапа %d при %d"%[n,cleared]): return false
		if b.disabled:
			_click(b)
			if not _check(b.tooltip_text=="" and screen.selected==last and not b.has_focus(),
					"закрытый этап не должен выдавать подсказку или получать выбор"): return false
	return _check(screen.field.goal==(-1 if cleared==40 else cleared%10),"золотая цель только на открытом этапе")

func _blocked(cleared: int) -> bool:
	var last := screen.selected
	var stop := screen.field.layer.get_child((last-1)%10)
	stop.grab_focus()
	_key(KEY_RIGHT)
	if not _check(screen.selected==last,"стрелка не должна уходить за цель"): return false
	_key(KEY_TAB)
	if not _check(root.gui_get_focus_owner()==screen.labels.get_node("Collections"),"Tab должен обойти недоступные этапы"): return false
	for n in [last+1,40,41]:
		if n<=last: continue
		screen._pick(n)
		screen._forecast(n)
		for kind in ["deploy","farm"]:
			screen._dispatch.open(screen,n,kind=="farm","Action")
			screen._order({"kind":kind,"stage":n,"slots":[1,0,0,0,0],"confirmed":false})
		if not _check(not screen.modal.visible and not screen.world.visible and not screen.lineup.visible
				and screen.selected==last and sent.is_empty(),"прогноз и приказы недоступны при %d"%cleared): return false
	return true

func _preparation(cleared: int) -> bool:
	var stage := screen.selected
	var first := stage>cleared
	var action: Button=screen.labels.get_node("Action")
	if not _check(action.text=="В бой" and screen.labels.has_node("Farm")==(stage<=cleared),
			"бой доступен на цели и пройденном этапе, фарм только на пройденном"): return false
	_click(action)
	if not _check(screen.lineup.visible and screen.lineup._first==first and not screen.lineup._farm
			and sent.is_empty(),"подготовка не должна отправлять приказ"): return false
	_key(KEY_ESCAPE)
	if not _check(not screen.lineup.visible and action.has_focus() and screen.selected==stage,
			"отмена возвращает к кнопке боя"): return false
	if first:
		screen._dispatch.open(screen,stage,true,"Farm")
		screen._order({"kind":"farm","stage":stage,"slots":[1,0,0,0,0],"confirmed":false})
		return _check(not screen.lineup.visible and sent.is_empty(),"фарм цели закрыт")
	var farm: Button=screen.labels.get_node("Farm")
	_click(farm)
	if not _check(screen.lineup.visible and screen.lineup._farm and not screen.lineup._first
			and sent.is_empty(),"подготовка фарма без назначения"): return false
	_click(screen.lineup.cancel)
	return _check(not screen.lineup.visible and farm.has_focus() and screen.selected==stage
			and sent.is_empty(),"отмена фарма сохраняет выбор без приказа")

func _button(p: Vector2,down: bool,index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position=p
	event.button_index=index
	event.pressed=down
	root.push_input(event,true)

func _gestures() -> bool:
	var current := screen.field.layer.get_child(2) as Button
	var closed := screen.field.layer.get_child(3) as Button
	var p := closed.get_global_rect().get_center()
	for button in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		_button(p,true,button)
		_button(p,false,button)
	var pinch := InputEventMagnifyGesture.new()
	pinch.position=p
	pinch.factor=2.0
	root.push_input(pinch,true)
	_button(p,true)
	var pan := InputEventPanGesture.new()
	pan.position=p
	pan.delta=Vector2(1,0)
	root.push_input(pan,true)
	_button(p,false)
	_button(current.get_global_rect().get_center(),true)
	var drag := InputEventMouseMotion.new()
	drag.position=p
	drag.button_mask=MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag,true)
	_button(p,false)
	if not _check(screen.selected==3 and screen.field.goal==2 and not closed.has_focus(),
			"колесо, жест и перетаскивание не должны выбирать будущий этап"): return false
	_click(screen.field.layer.get_child(0))
	if not _check(screen.selected==1 and screen.field.goal==2 and screen.field.target==0,
			"при выборе повтора золотая цель остаётся на следующем этапе"): return false
	if not _preparation(2): return false
	_key(KEY_HOME)
	return _check(screen.selected==3 and current.has_focus(),"Home возвращает к открытой цели")

func _sections() -> bool:
	_click(screen.labels.get_node("Section0"))
	_click(screen.field.layer.get_child(9))
	_key(KEY_RIGHT)
	if not _check(screen.selected==11 and screen.field.land.place==1,"стрелка открывает доступный соседний отрезок"): return false
	_key(KEY_RIGHT)
	return _check(screen.selected==11 and screen.field.layer.get_child(0).has_focus(),"стрелка должна остановиться на цели")

func _boundary() -> bool:
	_click(screen.field.layer.get_child(8))
	if not _check(screen.selected==39 and not screen.labels.has_node("NextChapter"),
			"переход к новой главе доступен только на последнем этапе"): return false
	_click(screen.field.layer.get_child(9))
	if not _check(screen.labels.has_node("NextChapter"),"доступен переход к карте"): return false
	_click(screen.labels.get_node("NextChapter"))
	if not _check(screen.world.visible and screen.world.stage==41 and sent.is_empty(),"смена главы должна требовать карты"): return false
	screen.world._select(40)
	_click(screen.world.get_node("Go"))
	if not _check(screen.board.visible and screen.selected==40,"возврат к завершённому этапу"): return false
	var next := screen.view.duplicate()
	next.chapter=2
	next.goal=41
	screen.present(next,account)
	_key(KEY_HOME)
	if not _check(screen.world.visible and screen.world.stage==41,"переход к цели в другой главе только через карту"): return false
	_click(screen.world.get_node("Go"))
	screen._pick(40)
	return _check(screen.world.visible and screen.world.stage==40,"возврат в другую главу только через карту")

func _stale() -> bool:
	var data := road.duplicate()
	data.cleared=0
	data.goal=1
	data.receipt=null
	screen.gear_origin={"stage":40}
	screen.present(data,account)
	if not _check(screen.selected==1 and not screen.modal.visible,"устаревший возврат из вещей не должен раскрывать будущий этап"): return false
	screen._pick(3)
	if not _check(screen.selected==1,"не должен открываться третий этап при нуле побед"): return false
	_show(9)
	screen._forecast(10)
	if not _check(screen.modal.visible,"прогноз открытой цели"): return false
	var other := account.duplicate()
	other.campaign_id="test-other"
	screen.present(data,other)
	if not _check(screen.selected==1 and not screen.modal.visible and not screen.labels.has_node("Drops")
			and screen.field.layer.get_child(9).disabled,"смена кампании убирает прежний прогноз и выбор"): return false
	data.receipt={"first":true,"last":{"stage":1,"ticks":0}}
	screen.present(data,other)
	_key(KEY_ESCAPE)
	return _check(screen.world.visible and not screen._watching,"повреждённая запись не должна блокировать выход")

func _stale_preparation() -> bool:
	# Номер этапа совпадёт в обеих кампаниях. В старой это повтор, в новой — цель.
	_show(2)
	_click(screen.field.layer.get_child(0))
	_click(screen.labels.get_node("Action"))
	if not _check(screen.selected==1 and screen.lineup.visible and not screen.lineup._first,
			"подготовка повтора до смены кампании"): return false
	var other := account.duplicate()
	other.campaign_id="test-new"
	var data := screen.view.duplicate()
	data.cleared=0
	data.goal=1
	screen.present(data,other)
	screen.lineup.submitted.emit([1,0,0,0,0],false)
	return _check(not screen.lineup.visible and screen.selected==1 and sent.is_empty(),
			"устаревшее подтверждение после смены кампании не отправляет приказ")
