extends Control

const UI := preload("skin.gd")
const Field := preload("field.gd")
const Beast := preload("beast.gd")
const Modal := preload("dialog.gd")
const Rewards := preload("rewards.gd")
const ROMAN := ["I","II","III","IV","V"]
signal requested(data: Dictionary)
signal collection_requested(source: Button)
signal place_changed(chapter_number: int, watching: bool)
var board := Control.new()
var world := preload("res://studio/world/overview.gd").new()
var _source_stage := -1
var _map_stage := -1
var field := Field.new()
var face := Beast.new()
var labels := Control.new()
var card := preload("drop_card.gd").new()
var modal := Modal.new()
var lineup := preload("lineup.gd").new()
var _dispatch := preload("dispatch.gd").new()
var view := {}
var home := {}
var receipt := {}
var gear_origin := {}
var party_origin := {}
var _party_scroll := 0
var _party_focus := -1
var _reviewable := false
var _return_index := -1
var _input_guard := preload("res://studio/loot.gd").new()
var campaign := ""
var selected := 1
var target := 1
var chapter := 1
var cleared := 0
var _panel := ""
var _origin := ""
var _started := 0
var _controls: Array[Control] = []
var _clock := 0.0
var _notice: Label
var _paused: Button
var _time: Label
var _watching := false
var _first_playback := false
var _awaiting_result := false
var _gold_before := ""
var _focus := "Action"
var _pending := false
var _compact := false
var _w := 0.0
var _h := 0.0
var _x := 0.0
var _a := 0.0
var _b := 0.0
var _gutter := 0.0
var _center := 0.0
var _entry := -1
var _slide: Tween
var parallax_enabled := false
var _parallax := preload("res://studio/desktop/scenery_parallax.gd").new()
var _chapter_window: Window
var _previous_size: Vector2i
var _adjusting := false
var _physical: Vector2i
var _zoom := 1.0
var _crest_y := 0.0
var _crest_scale := 1.0

func _ready() -> void:
	add_child(board)
	board.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	board.draw.connect(_frame)
	board.add_child(field)
	field.node_picked.connect(_picked)
	field.playback_finished.connect(_viewed)
	board.add_child(face)
	board.add_child(labels)
	labels.mouse_filter=MOUSE_FILTER_IGNORE
	labels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	board.add_child(card)
	add_child(world)
	world.returned.connect(_leave)
	world.destination.connect(_world_stage)
	add_child(modal)
	modal.visibility_changed.connect(card.dismiss)
	modal.closed.connect(_dismissed)
	add_child(lineup)
	lineup.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	lineup.closed.connect(_dispatch.close.bind(self))
	lineup.submitted.connect(_dispatch.submit.bind(self))
	for surface in [field.land,modal,lineup,card]:
		surface.visibility_changed.connect(_reset_look)
	resized.connect(_resize)
	visibility_changed.connect(_visibility)
	_visibility()

func _reset_look() -> void:
	_parallax.reset()
	field.relief.look(Vector2.ZERO)

func set_parallax(enabled: bool) -> void:
	if parallax_enabled==enabled: return
	parallax_enabled=enabled
	_reset_look()
	_frame_parallax()

func _frame_parallax() -> void:
	var land := field.land
	if not parallax_enabled or home.get("reduced_motion",false) or not land.is_visible_in_tree() \
			or not land.painting or land.battle:
		_reset_look()
		return
	var surface := land.material as ShaderMaterial
	surface.set_shader_parameter(&"still_band",field.parallax_band())
	_parallax.fit(land,surface,land.size,Vector2(8,3))
	field.relief.look(_parallax.shift)

func _point_parallax(at: Vector2) -> void:
	# Во время входа и шага отряда не накапливаем движение для следующего кадра.
	if not parallax_enabled or home.get("reduced_motion",false) or card.visible or _watching \
			or not field.land.is_visible_in_tree() or not field.land.painting or field.land.battle \
			or field.marching or (_slide and _slide.is_running()): return
	var local := field.land.get_global_transform_with_canvas().affine_inverse()*at
	if Rect2(Vector2.ZERO,field.land.size).has_point(local):
		_parallax.point(local/field.land.size)
	else:
		_parallax.center()

func _dismissed() -> void:
	_panel=""
	if _pending: _origin=""

func _visibility() -> void:
	if is_visible_in_tree():
		if _chapter_window==null:
			_chapter_window=get_window()
			_previous_size=_chapter_window.content_scale_size
			_chapter_window.size_changed.connect(_fit_window)
			_fit_window()
	else:
		card.dismiss()
		if lineup.visible: _dispatch.close(self)
		# Наведение на другую главу не меняет последний посещённый этап.
		_map_stage=world.stage if world.visible else -1
		world.hide()
		board.hide()
		_restore_window()
		modal.close()
		_pending=false
		_watching=false
		_first_playback=false
		_entry=-1

func _exit_tree() -> void:
	_reset_look()
	_restore_window()

func _restore_window() -> void:
	if not is_instance_valid(_chapter_window): return
	var win := _chapter_window
	_chapter_window=null
	win.size_changed.disconnect(_fit_window)
	win.content_scale_size=_previous_size

func _fit_window() -> void:
	if _adjusting or _chapter_window==null: return
	var win := _chapter_window
	if win.size.x<=0 or win.size.y<=0: return
	# В режиме keep считаем полотно по пропорциям физического окна.
	# При увеличении интерфейса оставляем место для карты и диалогов.
	_physical=win.size
	_zoom=win.content_scale_factor
	var width := clampi(roundi(720.0*win.size.x/win.size.y),740,1280)
	var factor := maxf(1.0,maxf(740.0/width,576.0/720.0)*_zoom)
	var canvas := Vector2i(ceili(width*factor-0.0001),ceili(720*factor-0.0001))
	if win.content_scale_size!=canvas:
		_adjusting=true
		win.content_scale_size=canvas
		_adjusting=false
		_resize()

func _resize() -> void:
	if _adjusting or _chapter_window==null or not is_visible_in_tree() or view.is_empty(): return
	if world.visible or not board.visible: return
	if size.x<739.9 or size.y<575.9: return
	var opener := modal.origin.name if modal.visible and is_instance_valid(modal.origin) else &""
	var active := get_viewport().gui_get_focus_owner()
	var keep_node := active and active.get_parent()==field.layer
	if active and active.get_parent()==labels: _focus=active.name
	_draw_page(true)
	if keep_node and not active.disabled: active.grab_focus()
	if opener!=&"":
		modal.origin=labels.get_node_or_null(NodePath(opener))

func _frame() -> void:
	if view.is_empty(): return
	board.draw_rect(Rect2(Vector2.ZERO,size),UI.DARK)
	var panel := Rect2(_x-18,80,_a+36,_b-80)
	board.draw_style_box(UI.box(UI.PANEL,UI.RULE),panel)
	board.draw_line(Vector2(_gutter,66),Vector2(size.x-_gutter,66),UI.RULE,1)
	var center := Vector2(_center,_crest_y)
	for i in 12:
		board.draw_circle(center,(96-i*7)*_crest_scale,Color("d4a65409"))
	board.draw_arc(center,76*_crest_scale,0,TAU,92,Color("d8b57863"),1,true)
	for j in 12:
		var dir:=Vector2.UP.rotated(j*TAU/12)
		board.draw_line(center+dir*73*_crest_scale,center+dir*79*_crest_scale,UI.BRONZE,1,true)

func reset_profile() -> void:
	_party_scroll=0
	_party_focus=-1
	if lineup.visible: _dispatch.close(self)
	_dispatch.reset()
	modal.close()
	card.dismiss()
	world.reset()
	board.hide()
	_map_stage=-1
	_source_stage=-1
	gear_origin={}
	party_origin={}
	_reviewable=false
	_return_index=-1
	receipt={}
	view={}
	home={}
	campaign=""
	_entry=-1
	_origin=""
	_focus="Action"
	_started=0
	_first_playback=false
	_watching=false
	field._clear()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or view.is_empty(): return
	# Когда меняются только боковые поля, логический размер viewport
	# остаётся тем же и Godot может не отправить size_changed.
	if _chapter_window!=null and (_physical!=_chapter_window.size or _zoom!=_chapter_window.content_scale_factor):
		_fit_window()
	if world.visible: return
	_parallax.advance(delta)
	if field.relief.visible:
		field.relief.look(_parallax.shift)
		if not _pending and not _watching and not field.paused and not modal.visible \
				and not card.visible and not lineup.visible and not (_slide and _slide.is_running()):
			field.relief.advance(delta)
	_dispatch.tick(self)
	_clock+=delta
	face.pose("idle",fmod(_clock*0.56,1.0),Vector2.LEFT)
	if _watching and is_instance_valid(_time):
		var now := minf(field.frame,float(receipt.last.ticks))
		_time.text="Бой %s   ·   %.1f / %.1f с"%[_number(int(receipt.last.stage)),now/60.0,receipt.last.ticks/60.0]
		_paused.text="Заново" if field.frame>=receipt.last.ticks+25 else "Дальше" if field.paused else "Пауза"

func _input(e: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if _input_guard.second_click(e):
		get_viewport().set_input_as_handled()
		return
	if modal.visible or _pending: return
	if lineup.visible:
		if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			lineup.back()
		return
	if world.visible:
		if e is InputEventKey: world.key(e)
		return
	if e is InputEventMouseMotion and e.button_mask==0:
		_point_parallax(e.position)
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if _watching: _stop()
			else: _world_open()
		elif e.keycode in [KEY_LEFT,KEY_RIGHT] and not _watching:
			var owner := get_viewport().gui_get_focus_owner()
			if owner!=null and owner.get_parent()==field.layer:
				get_viewport().set_input_as_handled()
				var focused := _index()*10+owner.get_index()+1
				_pick(clampi(focused+(1 if e.keycode==KEY_RIGHT else -1),chapter*40-39,chapter*40),"Stop")
		elif e.keycode==KEY_HOME and not _watching:
			get_viewport().set_input_as_handled()
			_pick(target,"Stop")

func shortcut_available() -> bool:
	return is_visible_in_tree() and not _pending and not modal.visible and not lineup.visible and not _watching and not card.visible

func _world_open(n := -1, lands := false) -> void:
	if _pending or modal.visible or lineup.visible or _watching or view.is_empty(): return
	if n>0 and not _known(n) and not world.can_advance(view,n): return
	if world.visible and n<0:
		world.set_layer(false)
		return
	card.dismiss()
	board.hide()
	_source_stage=-1
	world.open(view,n if n>0 else selected,home,lands)
	place_changed.emit(0,false)

func _world_stage(n: int) -> void:
	if not is_visible_in_tree() or not world.visible or world.showing_lands or world.stage!=n \
			or _pending or modal.visible or _watching or view.is_empty(): return
	if world.can_advance(view,n):
		_order({"kind":"advance"},"Advance")
		return
	if not _known(n): return
	world.hide()
	board.show()
	_focus="Drops" if _source_stage==n else "Stop"
	_source_stage=-1
	selected=n
	_started=0
	_draw_page()

func _chapter_for(n: int) -> int:
	return int(view.entries[n-1].chapter)

func _known(n: int) -> bool:
	return not view.is_empty() and n>=1 and n<=view.entries.size() and _chapter_for(n)<=int(view.chapter) \
			and (n<=int(view.cleared) or n==int(view.goal))

func _can_watch(result: Dictionary) -> bool:
	var row: Variant=result.get("last")
	return row is Dictionary and _known(int(row.get("stage",0))) and int(row.get("ticks",0))>0 \
			and row.get("events") is Array and row.get("heroes") is Array and not row.heroes.is_empty() \
			and row.get("targets") is Array and not row.targets.is_empty()

func present(data: Dictionary, account: Dictionary, refresh := false, map_first := false, lands := false) -> void:
	var same := not view.is_empty() and campaign==str(account.get("campaign_id",""))
	if not same: reset_profile()
	campaign=str(account.get("campaign_id",""))
	var refreshed_panel := _panel if same and refresh and modal.visible else ""
	var restored_focus := ""
	if refreshed_panel=="Party": _remember_party()
	if refresh:
		var b:=get_viewport().gui_get_focus_owner()
		if b and not refreshed_panel.is_empty() and modal.is_ancestor_of(b):
			restored_focus=str(b.name)
		elif b and b.get_parent()==labels and not _watching:
			_focus=str(b.name)
	var previous_gold:=str(view.get("gold",""))
	home=account
	view=data
	var before := cleared
	cleared=int(view.cleared)
	target=int(view.goal) if view.goal>0 else cleared
	_pending=false
	if not same or not _known(selected): selected=target
	if not gear_origin.is_empty() and not _known(int(gear_origin.stage)): gear_origin={}
	if not party_origin.is_empty() and not _known(int(party_origin.stage)): party_origin={}
	if not receipt.is_empty() and not _can_watch(receipt):
		receipt={}
		_reviewable=false
		_watching=false
		_first_playback=false
	if same and refresh and world.visible:
		world.refresh(view,world.stage,account)
		return
	if map_first:
		_origin=""
		_watching=false
		gear_origin={}
		party_origin={}
		modal.close()
		var landing := selected if same and _known(selected) else target
		if world.can_advance(view,cleared+1): landing=cleared+1
		if same and (_known(_map_stage) or world.can_advance(view,_map_stage)): landing=_map_stage
		_world_open(landing,lands)
		return
	world.hide()
	board.show()
	# Начисление соседнего отряда не закрывает просмотр и не меняет
	# сыгранный бой. Обновляются только казна и данные следующей команды.
	if refresh and _watching:
		labels.get_node("Gold").text=_gold_label()
		return
	if refreshed_panel in ["Drops","Loot"] and modal.visible:
		_draw_page(true)
		var origin := labels.get_node_or_null(NodePath(refreshed_panel))
		if origin:
			modal.origin=origin
			return
	if refresh and modal.visible: modal.close()
	if refresh and lineup.visible:
		if not _dispatch.stale(view.heroes):
			_draw_page(true)
			return
		_dispatch.close(self)
		_draw_page()
		show_error("У героев изменились задания. Проверьте отряд перед стартом.")
		return
	_watching=false
	_first_playback=false
	_started=0
	var reopen := -1
	var member := ""
	if view.receipt is Dictionary and _can_watch(view.receipt):
		receipt=view.receipt
		_awaiting_result=true
		_gold_before=previous_gold
		_dispatch.remember(self)
		_reviewable=not receipt.get("loot",[]).is_empty()
		selected=target if receipt.first else int(receipt.last.stage)
		_started=int(receipt.from) if receipt.first else 0
		_watching=true
		_first_playback=receipt.first and receipt.last.status=="win"
		_focus="Pause" if _first_playback else "Done" if _watching else "Action"
	elif _origin in ["Farming","RecallFarm"]:
		_reviewable=false
		_focus="Farms" if not home.get("farms",[]).is_empty() else "Action"
	elif not refresh and not party_origin.is_empty():
		selected=party_origin.stage
		member=party_origin.id
		party_origin={}
		_focus="Party"
	elif not refresh and not gear_origin.is_empty():
		selected=int(gear_origin.stage)
		_focus="Loot"
		reopen=_return_index
		gear_origin={}
	elif not refresh and _entry<0 and same and before==cleared and 1<=selected and selected<=cleared:
		# При возврате через ворота обновляем снаряжение и строй из ответа.
		# Выбор на карте сам по себе не запускает повтор.
		_focus="Stop"
	elif not refresh and (_entry<0 or before!=cleared or _origin=="Advance"):
		selected=target
		_focus="Action"
	if _panel!="" and not refresh:
		modal.close()
	if not refresh and _origin in ["Lessons","Party","Advance"] and not view.receipt is Dictionary:
		_reviewable=false
	_draw_page()
	if refreshed_panel in ["Lessons","Party"]:
		_open(refreshed_panel,"",restored_focus)
		return
	if refreshed_panel=="Farms" or _origin in ["Farming","RecallFarm"]:
		_origin=""
		_dispatch.show_groups(self,restored_focus)
		return
	if not member.is_empty():
		if view.capacity>1 and not view.copy and home.heroes.any(func(h): return str(h.id)==member):
			_open("Party","","Gear"+member)
		else:
			show_error("Герой больше недоступен. Проверьте состав отряда.")
		return
	if reopen>=0 and _reviewable:
		_panel="Loot"
		Rewards.choices(self,reopen,true)
	if _origin=="Lessons" or _origin=="Party":
		var previous := _origin
		_origin=""
		_open(previous)
	else:
		_origin=""

func show_error(message: String) -> void:
	_pending=false
	if _watching and _awaiting_result:
		_notice.text=message
		_notice.add_theme_color_override("font_color",UI.WARN)
		return
	_origin=""
	party_origin={}
	if world.visible:
		world.show_error(message)
		return
	if not gear_origin.is_empty():
		gear_origin={}
		if modal.visible and _panel=="Loot":
			var hint: Label=modal.sheet.get_node("Hint")
			hint.text=message
			hint.add_theme_color_override("font_color",UI.WARN)
			return
	modal.close()
	_notice.text=message
	_notice.add_theme_color_override("font_color",UI.WARN)

func _number(n: int) -> String:
	return str(view.entries[n-1].label)

func _index() -> int:
	return (selected-1)/10

func _picked(i: int) -> void:
	if i<0 or i>=10 or _watching: return
	_pick(_index()*10+1+i,"Stop")

func collection_source(stage: int, code: int) -> void:
	if not _known(stage) or stage > view.entries.size(): return
	for drop: Dictionary in view.entries[stage-1].get("drops",[]):
		if drop.get("item",{}).get("part",{}).get("code") == code:
			_world_open(stage)
			_source_stage=stage
			return

func _pick(n: int,focus := "Action") -> void:
	if _pending or _first_playback or modal.visible or lineup.visible or world.visible or not board.is_visible_in_tree() or not _known(n): return
	if _chapter_for(n)!=chapter:
		_world_open(n)
		return
	var keep_walk := not _watching and field.marching and _entry==(n-1)/10
	if not keep_walk: _started=0
	_watching=false
	_focus=focus
	selected=n
	_draw_page(false,keep_walk)

func _leave() -> void:
	if not _pending and not _first_playback and not lineup.visible:
		_reviewable=false
		requested.emit({"op":"home"})

func _order(order: Dictionary,again := "") -> void:
	if _pending or _first_playback or lineup.visible or view.is_empty(): return
	if order.has("stage"):
		var n := int(order.stage)
		if not _known(n) or order.kind not in ["fight","repeat","deploy","farm"]: return
		if order.kind=="fight" and n!=int(view.goal): return
		if order.kind in ["repeat","farm"] and n>cleared: return
		if order.kind=="repeat" and int(order.get("count",0))!=1: return
	_pending=true
	_origin=again
	requested.emit({"op":"chapter","key":view.key,"order":order})

func _remember_party() -> void:
	var scroll := modal.sheet.get_node_or_null("Members") as ScrollContainer
	_party_scroll=scroll.scroll_vertical if scroll else 0
	_party_focus=modal.focusables.find(get_viewport().gui_get_focus_owner())


func _party_gear(id: String) -> void:
	if _pending or _panel!="Party" or not modal.visible: return
	_remember_party()
	party_origin={"id":id,"stage":selected,"previous":home.get("hero_id","")}
	_personal("gear",id)

func _gear_input(event: InputEvent,button: Button) -> void:
	if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT or event.pressed: return
	# Без промежуточного MouseMotion Button считает, что мышь осталась на месте.
	if event.canceled or not Rect2(Vector2.ZERO,button.size).has_point(event.position):
		button.disabled=true
		button.disabled=false
		button.grab_focus()

func _personal(page: String,id := "1") -> void:
	if _pending: return
	_pending=true
	requested.emit({"op":"select_hero","id":id,"page":page})

func _label(r: Rect2,value: String,points := 16,tone := UI.INK,center := false,title := false,wrap := false) -> Label:
	return UI.text(labels,r,value,points,tone,center,title,wrap)

func _button(id: String,r: Rect2,title: String,action: Callable,kind := "normal") -> Button:
	var b := UI.button(labels,id,r,title,action,kind)
	_controls.append(b)
	return b

# Во время показа оставляем сумму перед отправкой. В ответе уже есть итог
# сражения и, возможно, выплаты других отрядов за прошедшее время.
func _gold_label() -> String:
	if _watching and _awaiting_result:
		return "" if _gold_before.is_empty() else _gold_before+" зол."
	return "%s зол."%view.gold

func _draw_page(resizing := false,keep_walk := false) -> void:
	if world.visible or not board.visible or view.is_empty(): return
	if not _known(selected):
		_watching=false
		_world_open(target)
		return
	card.dismiss()
	_controls.clear()
	for child in labels.get_children():
		labels.remove_child(child)
		child.queue_free()
	var current := int(receipt.last.stage) if _watching else selected
	chapter=_chapter_for(current)
	_compact=size.x<1030
	_gutter=12 if _compact else 24
	_b=size.y-_gutter
	_a=282 if _compact else 356
	_x=size.x-_gutter-_a-18
	_center=_x+_a/2
	_w=_x-18-2*_gutter
	_h=_b-82-127
	field.position=Vector2(_gutter,82)
	field.size=Vector2(_w,_h)
	var item: Dictionary=view.entries[current-1]
	var place := (current-1)/10
	if resizing or _entry!=place or _watching:
		_parallax.reset()
	if is_instance_valid(_slide): _slide.kill()
	field.modulate.a=1
	var still: bool=home.get("reduced_motion",false)
	if _entry!=place and not still:
		var direction := 1.0 if _entry<place else -1.0
		field.modulate.a=0.25
		field.position.x+=direction*minf(14,_gutter-1)
		_slide=create_tween().set_parallel()
		_slide.tween_property(field,"modulate:a",1.0,0.28)
		_slide.tween_property(field,"position:x",_gutter,0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_entry=place
	face.dress(current,int(item.art),item.shield>0)
	var lost := maxf(0,720-size.y)
	_crest_y=249-lost*0.42
	_crest_scale=1.0-lost/270.0
	var baseline := 40 if place<4 and int(item.art)==1 else 53
	face.position=Vector2(_center,_crest_y+baseline*_crest_scale)
	face.scale=Vector2.ONE*1.16*_crest_scale
	board.queue_redraw()
	var back_w := 154
	_button("Back",Rect2(_gutter,11,back_w,44),"‹  К этапу" if _watching else "‹  Карта мира",_stop if _watching else _world_open)
	var heading := _gutter+back_w+24
	var active_groups: int=home.get("farms",[]).size() if not _watching else 0
	var right := size.x-_gutter-(226 if active_groups else 151)
	_label(Rect2(heading,8,right-heading-8,48),"%s  ·  %s"%[ROMAN[chapter-1],view.regions[chapter-1]],20 if _compact else 26,UI.TITLE,false,true).name="Region"
	_label(Rect2(right,11,108 if active_groups else 151,44),_gold_label(),17,UI.GOLD,true).name="Gold"
	if active_groups:
		var held: bool=home.get("farm_hold",false)
		var group_label:="Фарм · !" if held else "Фарм · %d"%active_groups
		var groups_button:=_button("Farms",Rect2(size.x-_gutter-112,11,112,44),group_label,_dispatch.show_groups.bind(self),"selected")
		groups_button.accessibility_name="Фарм приостановлен. "+_dispatch.hold_note(home) if held else "Отряды на фарме · %d"%active_groups
	if _watching:
		if resizing: field.fit_replay()
		else: field.play(receipt.last,item)
		_play_controls()
	else:
		if keep_walk:
			# При осмотре соседнего знака меняется только выделение на карте.
			# Повторный chart пересоздал бы отряд и сбросил его положение.
			field.layer.get_child(field.target).queue_redraw()
			field.target=(selected-1)%10
			field.layer.get_child(field.target).queue_redraw()
		else:
			var elapsed := field.elapsed if resizing else 0.0
			field.chart(place,cleared,int(view.goal),selected,0 if still else _started,_line_for(selected),still)
			field.elapsed=elapsed
		_chart_controls(place)
	_frame_parallax()
	_details(current,item)
	if _first_playback: _playback_controls(true)
	_nav()
	if not resizing:
		place_changed.emit(chapter, _watching)

func _nav() -> void:
	var index := 1
	if not _watching:
		for b in field.layer.get_children():
			_controls.insert(index,b)
			index+=1
	var enabled := _controls.filter(func(b): return b.visible and not b.disabled)
	for i in enabled.size():
		var b: Button=enabled[i]
		b.focus_previous=b.get_path_to(enabled[i-1])
		b.focus_next=b.get_path_to(enabled[(i+1)%enabled.size()])
	if lineup.visible or modal.visible or focus_behavior_recursive == FOCUS_BEHAVIOR_DISABLED: return
	var focus: Button=field.layer.get_child((selected-1)%10) if _focus=="Stop" and not _watching else labels.get_node_or_null(NodePath(_focus))
	if not focus or focus.disabled: focus=labels.get_node_or_null("Target")
	if not focus or focus.disabled: focus=labels.get_node("Back")
	focus.grab_focus()

func _collections() -> void:
	if _pending: return
	card.dismiss()
	collection_requested.emit(labels.get_node("Collections"))

func _chart_controls(place: int) -> void:
	var local := clampi(cleared-40*(chapter-1),0,40)
	var caption := "%d–%d   ·   %s"%[(place%4)*10+1,(place%4+1)*10,view.places[place]]
	_label(Rect2(_gutter+17,84,_w-136,52),caption,17 if _compact else 22,UI.TITLE,false,true,true)
	var journal := _button("Collections",Rect2(_gutter+_w-108,88,96,44),"Журнал",_collections)
	journal.tooltip_text = "Журнал комплектов"
	journal.accessibility_name = journal.tooltip_text
	var next := "Пройдено" if local==40 else "Рубеж %d"%((local/10+1)*10)
	var progress := "%d из 40   ·   %s"%[local,next]
	_label(Rect2(_gutter+17,82+_h-53,_w-34,30),progress,16 if _compact else 17,UI.TITLE)
	for i in 40:
		var step := (_w-32)/40.0
		UI.line(labels,Rect2(_gutter+16+i*step,82+_h-19,step-2,7),UI.GOOD if i<local else UI.GOLD if i+1==int(view.goal)-40*(chapter-1) else UI.RULE)
	var w := (_w-112)/4.0
	for i in 4:
		var n := (chapter-1)*40+i*10+1
		var slot := target if target>=n and target<n+10 else n
		var section := _button("Section%d"%i,Rect2(_gutter+i*w,_b-115,w,48),
				"%d–%d"%[1+i*10,10+i*10],_pick.bind(slot))
		UI.section(section,i,cleared>=n+9,i==place%4,_known(slot))
	UI.target(_button("Target",Rect2(_gutter+_w-112,_b-115,112,48),"",_pick.bind(target)))
	var team := int(view.capacity)>1
	var count := 4 if team else 3
	var width := (_w-(count-1)*8)/count
	for i in count:
		var commands := [_personal.bind("gear"),_personal.bind("progress"),_open.bind("Lessons"),_open.bind("Party")]
		var titles := ["Вещи" if _compact else "Снаряжение","Навыки","Обучение","Отряд %d/%d"%[view.line.size(),view.capacity]]
		var btn:=_button(["Gear","Skills","Lessons","Party"][i],Rect2(_gutter+i*(width+8),_b-56,width,52),titles[i],commands[i])
		if i>=2: btn.disabled=view.copy
		if _compact and team: btn.add_theme_font_size_override("font_size",14)
		if i==3 and view.line.size()<view.capacity and not _compact: btn.text="Спутники"
		if i==3: btn.tooltip_text="Выбрать спутника · свободно мест %d"%(int(view.capacity)-view.line.size())

func _play_controls() -> void:
	_time=_label(Rect2(_gutter+17,89,_w-34,36),"",18,UI.TITLE)
	var w := (_w-16)/3
	_paused=_button("Pause",Rect2(_gutter,_b-112,w,46),"Пауза",_pause)
	_button("Speed",Rect2(_gutter+w+8,_b-112,w,46),"×%d"%field.speed,_speed)
	_button("Done",Rect2(_gutter+2*w+16,_b-112,w,46),"К этапам",_stop,"primary")
	_label(Rect2(_gutter,_b-59,_w,55),"Первое прохождение" if receipt.first else "Бой "+_number(int(receipt.last.stage)),16,UI.MUTED,true).name="BattleTitle"

func _playback_controls(locked: bool) -> void:
	for id in ["Back","Done","Loot"]:
		var b := labels.get_node_or_null(NodePath(id)) as Button
		if b: UI.path_access(b,not locked)

func _viewed() -> void:
	if not _watching or not _awaiting_result: return
	_awaiting_result=false
	_first_playback=false
	var active := get_viewport().gui_get_focus_owner()
	if active and active.get_parent()==labels: _focus=active.name
	# Изменение размера и повторная отрисовка последнего кадра тоже
	# вызывают playback_finished. Переход к итогу выполняется один раз.
	if not labels.has_node("StageStatus"): return
	_playback_controls(false)
	labels.get_node("Gold").text=_gold_label()
	labels.get_node("StageStatus").text=_stage_status(int(receipt.last.stage))
	_notice.text=_result()
	_notice.add_theme_color_override("font_color",UI.GOOD if receipt.last.status=="win" else UI.WARN)
	if _reviewable: _reveal_loot(receipt.loot.size())
	_nav()

func _speed() -> void:
	field.speed=1 if field.speed>=4 else field.speed*2
	labels.get_node("Speed").text="×%d"%field.speed

func _pause() -> void:
	if field.frame>=receipt.last.ticks+25:
		field.frame=0
		field.paused=false
	else:
		field.paused=not field.paused

func _stop() -> void:
	if not _watching or _first_playback or _pending: return
	_watching=false
	_focus="Stop"
	_draw_page()

func _result() -> String:
	if receipt.is_empty(): return ""
	var last: Dictionary=receipt.last
	var row: Dictionary=view.entries[int(last.stage)-1]
	var gain := "+%d зол.  ·  +%d опыта"%[receipt.gold,receipt.xp]
	if last.heroes.size()>1: gain+=" каждому"
	if last.status=="win":
		var outcome := "Пройдено" if receipt.first else "Повтор"
		if int(last.stage)%40==0 and receipt.first:
			outcome="Глава пройдена"
			if last.stage==120: return "Победа  ·  %s\nВ главе IV можно взять спутника."%gain
			if last.stage==160: return "Победа  ·  %s\nВ главе V можно взять ещё одного."%gain
		return "%s  ·  %s\n%s"%[outcome,_number(int(last.stage)),gain]
	var previous := "+%d зол. до остановки. "%receipt.gold if receipt.wins>0 else ""
	if last.status=="timeout":
		return "%sВремя вышло. Осталось %d из %d за %d с.\nНужно ещё %.1f урона/с."%[previous,last.rest,last.total,row.seconds,ceilf(10.0*last.rest/row.seconds)/10.0]
	if not last.hit is Dictionary: return previous+"Отряд пал."
	var hit: Dictionary=last.hit
	var blow: String={"heavy":"Тяжёлый удар","flank":"Удар в тыл","pressure":"Натиск"}.get(hit.threat,"Удар")
	var fallen := "Герой пал" if last.heroes.size()==1 else "Отряд пал"
	return "%s%s на %.2f с.\n%s  ·  −%d здоровья.\nУсильте защиту."%[previous,fallen,hit.contact_tick/60.0,blow,hit.damage]

func _forecast(n: int) -> void:
	if _pending or _watching or not board.is_visible_in_tree() or n!=selected or not _known(n) or not labels.has_node("Drops"): return
	_panel="Drops"
	Rewards.forecast(modal,view.entries[n-1].drops,labels.get_node("Drops"),board,_number(n),n<=cleared,Rewards.newly_available(view,n))

func _loot() -> void:
	if _pending or (_watching and _awaiting_result) or not _reviewable: return
	if receipt.loot.size()==1: inspect_reward(0)
	else:
		_panel="Loot"
		Rewards.choices(self,0,true)

func inspect_reward(index: int) -> void:
	if _pending or (_watching and _awaiting_result) or not _reviewable or index<0 or index>=receipt.loot.size(): return
	var row: Dictionary=receipt.loot[index]
	if not row.item_id is String or row.item_id.is_empty() or row.stage!=receipt.last.stage:
		show_error("Не удалось определить вещь из этого боя.")
		return
	_return_index=index if receipt.loot.size()>1 else -1
	gear_origin={"item_id":row.item_id,"stage":row.stage,"win":row.win,"hero_id":"1"}
	_pending=true
	requested.emit({"op":"chapter_gear","key":view.key,"id":row.item_id})

func return_to_stage() -> void:
	_return_index=-1

func _single_icon(at: Vector2) -> int:
	var icon := card.icon(labels,"FoundIcon",at,receipt.loot[0])
	if not icon: return 0
	_controls.append(icon)
	return 50

func _stage_status(n: int) -> String:
	var kind := "Элитный босс" if n%20==0 else "Мини-босс" if n%10==0 else "Встреча"
	var status := "Пройдено" if n<=cleared else "Цель"
	if _watching and _awaiting_result: status="В бою"
	return "%s   ·   %s   ·   %s"%[_number(n),kind,status]

func _details(n: int,item: Dictionary) -> void:
	var played := n<=cleared
	var advance: bool=view.can_advance and selected==cleared
	var ending: bool = view.complete and selected==cleared
	var low := size.y<640
	_label(Rect2(_x,85 if low else 92,_a,28),_stage_status(n),15,UI.GOLD,true).name="StageStatus"
	_label(Rect2(_x,109 if low else 120,_a,40),item.name,22 if _compact else 26,UI.TITLE,true,true)
	var hp := "%d здоровья"%item.hp
	if item.count>1: hp="Две цели по %d"%item.hp
	if item.shield>0: hp+=" + %d щит"%item.shield
	var stats_y := 333.0-maxf(0,720-size.y)*0.82
	_label(Rect2(_x,stats_y,_a,26),"%s   ·   %d с"%[hp,item.seconds],16,UI.INK,true)
	_label(Rect2(_x,stats_y+25,_a,45),item.hint,16,UI.MUTED,true,false,true)
	var repeat_battle: bool=not receipt.first if _watching else played
	var prizes: Array=item.repeat if repeat_battle else item.first
	var prize := "Повтор" if repeat_battle else "Впервые"
	if not _watching and not item.get("drops",[]).is_empty():
		var title := "%d зол.  ·  %d опыта  ·  Шансы  ›"%[prizes[0],prizes[1]]
		var odds := _button("Drops",Rect2(_x,stats_y+70,_a,40),title,_forecast.bind(n),"selected")
		odds.tooltip_text=prize+" · Посмотреть шансы на вещи"
		if not Rewards.newly_available(view,n).is_empty():
			Rewards.mark(odds)
			odds.tooltip_text+="\n+  Впервые доступно на этом этапе"
		odds.add_theme_font_size_override("font_size",15)
	else:
		_label(Rect2(_x,stats_y+80,_a,25),"%s  ·  %d зол.  ·  %d опыта"%[prize,prizes[0],prizes[1]],15,UI.GOLD,true)
	UI.line(labels,Rect2(_x,stats_y+110,_a,1))
	var notice := ""
	var tone := UI.MUTED
	var result_visible := not receipt.is_empty() and (selected==target or int(receipt.last.stage)==selected or _watching)
	if _watching and _awaiting_result:
		notice="Идёт бой"
	elif view.copy:
		notice="Главы доступны в отдельной копии. Исходная кампания сохранится."
	elif result_visible:
		notice=_result()
		tone=UI.GOOD if receipt.last.status=="win" else UI.WARN
	elif advance:
		notice="Пройдено 40 из 40.\nДоступна следующая глава."
	elif ending:
		notice="Пройдены все пять глав."
	_notice=_label(Rect2(_x,stats_y+114,_a,_b-244-stats_y),notice,16,tone,true,false,true)
	var loot_count: int = receipt.get("loot",[]).size() if _reviewable and result_visible else 0
	if _watching:
		if not _awaiting_result: _reveal_loot(loot_count)
		return
	if view.copy:
		_button("Action",Rect2(_x,_b-68,_a,52),"Создать продолжение",_order.bind({"kind":"continue"}),"primary")
		return
	var actions := []
	if played: actions.append(["Farm","Фарм",_dispatch.open.bind(self,n,true,"Farm")])
	if advance: actions.append(["NextChapter","К главе "+ROMAN[int(view.chapter)],_world_open.bind(cleared+1)])
	if loot_count>0: actions.append(["Loot","Находки · %d"%loot_count if loot_count>1 else "Находка",_loot])
	for i in actions.size():
		var a: Array=actions[i]
		var width: float=(_a-8*(actions.size()-1))/actions.size()
		var secondary:=_button(a[0],Rect2(_x+i*(width+8),_b-124,width,44),a[1],a[2])
		if actions.size()>2: secondary.add_theme_font_size_override("font_size",14)
		if a[0]=="Farm": secondary.accessibility_name="Назначить фарм на "+_number(n)
		if a[0]=="Loot": secondary.accessibility_name="Сравнить находки · "+_number(int(receipt.last.stage))
	var main:=_button("Action",Rect2(_x,_b-68,_a,52),"В бой",_dispatch.open.bind(self,n,false,"Action"),"primary")
	main.accessibility_name="В бой · "+_number(n)

func _reveal_loot(count: int) -> void:
	if count<=0: return
	var caption := "Получено вещей  ·  %d"%count
	var gap := 0
	if count==1:
		caption="№%s  ·  %s"%[receipt.loot[0].item_id,receipt.loot[0].title]
		gap=_single_icon(Vector2(_x,_b-121))
	_label(Rect2(_x+gap,_b-125,_a-gap,52),caption,16,UI.GOOD,true,false,true).name="Found"
	_button("Loot",Rect2(_x,_b-68,_a,52),"Сравнить находку" if count==1 else "Выбрать находку",_loot,"selected")

func _line_for(n: int) -> Array:
	return view.lines[_chapter_for(n)-1].map(func(id): return int(id))

func _open(which: String,source := "",focus := "") -> void:
	if _pending: return
	var origin := labels.get_node_or_null(NodePath(which if source.is_empty() else source)) as Button
	if not origin: return
	_panel=which
	modal.open_panel("Обучение" if which=="Lessons" else "Отряд",origin,board,548)
	if which=="Lessons":
		_training()
		modal.seal(focus)
	else:
		var list := _party()
		var restored := not focus.is_empty()
		modal.seal(focus,list.get_children() if list else [],_party_focus if restored else -1)
		if list:
			var scroll := list.get_parent() as ScrollContainer
			# До раскладки координаты кнопки ещё не учитывают прокрутку.
			# Восстанавливаем одно смещение сразу в координатах списка.
			var offset := _party_scroll if restored else 0
			var selected_button := get_viewport().gui_get_focus_owner()
			if selected_button and selected_button.get_parent()==list:
				var row := selected_button.get_rect()
				offset=clampi(offset,ceili(row.end.y-scroll.size.y),floori(row.position.y))
			scroll.set_deferred("scroll_vertical",offset)

func _training() -> void:
	var p := modal.sheet
	var lead: Dictionary=home.heroes[0]
	var attack := int(view.attack)
	var life := int(view.health)
	UI.person(p,Rect2(32,93,560,52),lead.name,int(lead.id))
	UI.text(p,Rect2(32,145,560,26),"Уровень %s  ·  атака %d  ·  здоровье %d"%[lead.level,attack,life],17,UI.INK)
	UI.text(p,Rect2(32,171,560,24),"Только в главах  ·  казна %s зол."%view.gold,16,UI.MUTED)
	for i in 2:
		var y := 201+i*59
		var lesson := "Атака  +1" if i==0 else "Здоровье  +6"
		var level := int(view.lessons[i])
		var price := int(view.prices[i])
		var short := maxi(0,price-int(view.gold))
		var limit := level>=int(view.limit)
		UI.text(p,Rect2(32,y,333,28),lesson,21,UI.TITLE,false,true)
		var effect := "Ступень %d / %d"%[level,view.limit]
		if short>0 and not limit: effect+="   ·   не хватает %d зол."%short
		UI.text(p,Rect2(32,y+28,344,24),effect,15,UI.WARN if short and not limit else UI.MUTED)
		var caption := ("Предел" if int(view.limit)==20 else "После рубежа") if limit else "Обучить  ·  %d зол."%price
		var teach := UI.button(p,"Train%d"%i,Rect2(380,y,212,48),caption,_order.bind({"kind":"train","index":i},"Lessons"))
		teach.disabled=limit or short>0 or not str(lead.busy_reason).is_empty()
	UI.line(p,Rect2(32,318,560,1))
	UI.text(p,Rect2(32,322,560,26),"Стойка основателя  ·  смена бесплатна",16,UI.MUTED)
	for i in 2:
		var choice := UI.button(p,"Guard%d"%i,Rect2(32+i*286,352,274,48),
			"Натиск  ·  +1 к атаке" if i==0 else "Стена  ·  +10 здоровья",
			_order.bind({"kind":"guard","on":i==1},"Lessons"),"selected" if view.guard==(i==1) else "normal")
		choice.disabled=not str(lead.busy_reason).is_empty()
		if view.guard==(i==1): choice.text="✓  "+choice.text
	UI.line(p,Rect2(32,410,560,1))
	if view.income is Dictionary:
		var income: Dictionary=view.income
		var stage := int(income.stage)
		UI.text(p,Rect2(32,416,560,26),"Этап %s  ·  %d зол. за победу"%[_number(stage),income.gold],16,UI.GOOD)
		UI.text(p,Rect2(32,442,560,27),"Фарм повторяет этот этап раз в минуту до отзыва отряда.",15,UI.MUTED)
		UI.button(p,"Earn",Rect2(32,476,560,48),"К этапу "+_number(stage),_income_stage.bind(stage),"primary")
	else:
		UI.text(p,Rect2(32,422,560,98),"Победите в первом бою, чтобы получать добычу на пройденном пути." if cleared==0 else "Нет доступной победы для заработка. Проверьте снаряжение и занятость.",16,UI.MUTED,false,false,true)

func _income_stage(stage: int) -> void:
	modal.close()
	_pick(stage)

func _party() -> Control:
	var p: Control = modal.sheet
	var cap := int(view.capacity)
	UI.text(p,Rect2(32,98,560,32),"Глава %s   ·   %d из %d мест   ·   свободно %d"%[ROMAN[int(view.chapter)-1],view.line.size(),cap,cap-view.line.size()],18,UI.TITLE)
	UI.text(p,Rect2(32,131,560,54),"Для новой цели нужен основатель. Позиции выбираются перед боем.\n"+("Следующее место откроется в главе V." if cap==2 else "На пройденный этап можно отправить только спутников."),16,UI.MUTED,false,false,true)
	var rows: Array=home.heroes.duplicate()
	for add in view.recruits:
		rows.append({"name":add[1],"id":add[0],"new":true})
	var list: Control
	var top := 193
	if top+113*rows.size()-13>p.size.y-16:
		var scroll := ScrollContainer.new()
		scroll.name="Members"
		scroll.position=Vector2(12,188)
		scroll.size=Vector2(p.size.x-24,p.size.y-204)
		scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus=true
		p.add_child(scroll)
		list=Control.new()
		list.custom_minimum_size=Vector2(596,113*rows.size())
		list.mouse_filter=MOUSE_FILTER_PASS
		scroll.add_child(list)
		p=list
		top=5
	for i in rows.size():
		var hero: Dictionary=rows[i]
		var y := top+113*i
		var id := int(hero.id)
		var line: Array=view.line.map(func(n): return int(n))
		var where := line.find(id)
		var candidate: bool=hero.get("new",false)
		var busy := not str(hero.get("busy_reason","")).is_empty()
		var marker := "Впереди" if where==0 else "Тыл" if where>0 else "В гильдии"
		if candidate: marker="Бесплатное приглашение"
		elif busy:
			marker="Занят"
			for member in view.heroes:
				if int(member.id)==id and not str(member.busy).is_empty():
					marker=member.busy
					break
		else: marker+="  ·  ур. %s"%hero.level
		UI.line(p,Rect2(32,y-5,560,1))
		UI.person(p,Rect2(32,y,560 if candidate else 392,52),hero.name,id)
		if not candidate:
			var member := str(hero.id)
			var gear := UI.button(p,"Gear"+member,Rect2(436,y+3,156,46),"Снаряжение",_party_gear.bind(member))
			gear.gui_input.connect(_gear_input.bind(gear))
			gear.accessibility_name="Снаряжение · %s · №%s"%[hero.name,member]
			if busy:
				gear.tooltip_text=hero.busy_reason
				gear.accessibility_description=hero.busy_reason
			if rows.any(func(h): return h.name==hero.name and str(h.id)!=member):
				gear.text+=" №"+member
		UI.text(p,Rect2(32,y+54,260,46),marker,16,UI.WARN if busy else UI.MUTED,false,false,true)
		if where>0:
			var front := line.duplicate()
			front.remove_at(where)
			front.push_front(id)
			UI.button(p,"Front%d"%id,Rect2(296,y+54,128,46),"Вперёд",_order.bind({"kind":"choose","ids":front},"Party")).disabled=busy
		if id!=1:
			var command: Dictionary
			var title: String
			if candidate:
				title="Пригласить"
				command={"kind":"recruit","id":id}
			elif where>=0:
				title="Убрать"
				line.erase(id)
				command={"kind":"choose","ids":line}
			else:
				title="В отряд"
				line.append(id)
				command={"kind":"choose","ids":line}
			UI.button(p,"Pick%d"%id,Rect2(436,y+54,156,46),title,_order.bind(command,"Party")).disabled=where<0 and (busy or view.line.size()>=cap)
	return list
