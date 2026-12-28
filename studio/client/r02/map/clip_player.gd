extends ColorRect

signal closed(index: int)

const Frames := preload("res://r02/map/clip_frames.gd")
const FieldScene := preload("res://r02/field/field.tscn")
const Interface := preload("res://r02/insignia/interface.gd")
var _border := preload("res://r02/insignia/rehearsal.gd").new()
var _fields := []
var _tabs: Array[Button] = []
var _title := Label.new()
var _caption := Label.new()
var _clock := Label.new()
var _pause := Button.new()
var _rate := Button.new()
var _streams := []
var _active := 0
var _speed := 1
var _tick := 0
var _last := 0
var _paused := false
var _actor := 0
var _notes := ["",""]
var _actions := [-1,-1]


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	if node is Label:
		node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		node.clip_text = true
		node.add_theme_font_size_override("font_size",19)
	else:
		Interface.button(node,"")


func _ready() -> void:
	size = Vector2(1280,720)
	color = Color("101e26")
	set_physics_process(false)
	hide()
	add_child(_border)
	_place(_title,Rect2(36,12,284,56))
	for i in 2:
		var tab := Button.new()
		_place(tab,Rect2(330+286*i,12,272,56))
		tab.clip_text = true
		tab.toggle_mode = true
		tab.pressed.connect(select.bind(i))
		_tabs.append(tab)
	var back := Button.new()
	_place(back,Rect2(918,12,324,56))
	back.text = "К сравнению   Esc"
	back.pressed.connect(leave)
	_place(_clock,Rect2(38,624,724,40))
	_clock.add_theme_color_override("font_color",Color("ffda99"))
	_place(_caption,Rect2(38,663,724,44))
	_place(_pause,Rect2(778,642,292,56))
	_pause.pressed.connect(toggle)
	_place(_rate,Rect2(1088,642,154,56))
	_rate.pressed.connect(func():
		_speed = 4 if _speed == 1 else 1
		_update()
	)


func open(streams: Array, rows: Array, hero: String, room: int, index: int) -> void:
	_streams = streams
	_title.text = "Примерка · №%s · зал %d" % [hero,room]
	_title.tooltip_text = _title.text
	_speed = 1
	_last = maxi(streams[0].size(),streams[1].size()) - 1
	for member in streams[0][0].heroes:
		if member.hero_id == hero:
			_actor = int(member.actor_id)
	for i in 2:
		var row: Dictionary = rows[i]
		var role: String = row.role.title if row.get("role") is Dictionary else row.name
		_tabs[i].text = ("А" if i == 0 else "Б") + " · " + role
		_tabs[i].tooltip_text = _tabs[i].text + " · " + row.name
		if _fields.size() <= i:
			var field = FieldScene.instantiate()
			add_child(field)
			field._focus.set_process_unhandled_key_input(false)
			field._focus.tooltip_text = "Наблюдать за героем · ← → сменить набор"
			_fields.append(field)
	move_child(_border,-1)
	show()
	_restart()
	select(index)


func _restart() -> void:
	_tick = 0
	_paused = false
	for i in 2:
		_notes[i] = ""
		_actions[i] = -1
		var first: Dictionary = _streams[i][0]
		_fields[i].start(int(first.room),first,{})
	_update()


func select(index: int) -> void:
	_active = index
	for i in 2:
		_tabs[i].set_pressed_no_signal(i == index)
		# Обе стороны получают те же шаги с нуля. Смена вкладки не сбрасывает замах.
		_fields[i].modulate.a = 1.0 if i == index else 0.0
		_fields[i]._focus.mouse_filter = MOUSE_FILTER_STOP if i == index else MOUSE_FILTER_IGNORE
		_fields[i]._focus.focus_mode = FOCUS_CLICK if i == index else FOCUS_NONE
	_border.present(index,_tabs[index].get_rect().get_center().x)
	_tabs[index].grab_focus()
	_update()


func toggle() -> void:
	if _tick == _last:
		_restart()
	else:
		_paused = not _paused
		_update()


func _update() -> void:
	var ended := _tick == _last
	_pause.text = "Сначала · Пробел" if ended else ("Продолжить · Пробел" if _paused else "Пауза · Пробел")
	_rate.text = "Темп ×%d" % _speed
	_clock.text = "Прогноз · шаг %d / %d    ·    ← → набор    ·    без отправки" % [_tick,_last]
	_caption.text = _notes[_active] if _notes[_active] else "Показан только начальный отрезок зала"
	set_physics_process(not _paused and not ended)


func _note(i: int, events: Array) -> void:
	for event in events:
		if event.kind != "contact":
			continue
		if event.actor_id == _actor and event.attack in ["sweep","brace_hit"] and event.get("damage") != null:
			var line := "Шаг %d · цель №%d · урон %d" % [event.tick,event.victim_id,event.damage]
			if event.attack == "sweep" and _actions[i] == event.action_id:
				_notes[i] += "    ·    №%d · урон %d" % [event.victim_id,event.damage]
			else:
				_notes[i] = line
				_actions[i] = event.action_id
		elif event.victim_id == _actor and event.get("blocked",0) > 0:
			_notes[i] += "    Шаг %d · блок %d" % [event.tick,event.blocked]


func _physics_process(_delta: float) -> void:
	if not is_visible_in_tree() or _paused or _tick >= _last:
		return
	var end := mini(_tick + _speed,_last)
	for i in 2:
		var frame := Frames.interval(_streams[i],_tick,end)
		if not frame.is_empty():
			_fields[i].present(frame)
			_note(i,frame.events)
	_tick = end
	_update()


func handle(event: InputEventKey) -> void:
	if event.keycode not in [KEY_LEFT,KEY_RIGHT,KEY_SPACE,KEY_ESCAPE]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE: leave()
		KEY_SPACE: toggle()
		_: select(1 - _active)


func leave() -> void:
	set_physics_process(false)
	for field in _fields:
		field.stop()
	_border.hide()
	hide()
	_streams = []
	closed.emit(_active)
