extends Control

# Дочерний маршрут двора. Снимок и время принадлежат кампании.
const Workroom := preload("workroom.gd")
const Sheet := preload("../design/dialog.gd")
signal requested(request: Dictionary)
signal land_requested(plot_index: int, work_index: int)
signal closed

var room := Workroom.new()
var confirmation: Sheet
var _timer := Timer.new()
var _index := 0
var _pending := ""
var _campaign := ""
var _data := {}
var _reduced := false
var _taps := 0
var _leaving := false
var _window: Window
var _original_size: Vector2i


func _init() -> void:
	name = "Construction"
	hide()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(room)
	room.exited.connect(_back)
	room.selected.connect(_select)
	room.action.pressed.connect(_act)
	room.site.helped.connect(_help)
	room.guard.pressed.connect(_lands)
	room.retry.pressed.connect(_read)
	add_child(_timer)
	_timer.one_shot = true
	_timer.timeout.connect(_read)
	visibility_changed.connect(_canvas)
	tree_exiting.connect(_restore)


func _canvas() -> void:
	if not is_visible_in_tree():
		_restore()
		return
	if get_viewport() != get_window(): return
	if _window == null:
		_window = get_window()
		_original_size = _window.content_scale_size
		_window.size_changed.connect(_canvas)
	var target := _window.size.max(Vector2i(740,720))
	if _window.content_scale_size != target:
		_window.content_scale_size = target


func _restore() -> void:
	if not is_instance_valid(_window): return
	_window.size_changed.disconnect(_canvas)
	_window.content_scale_size = _original_size
	_window = null


func open(index := 0) -> void:
	if visible: return
	_index = clampi(index,0,1)
	show()
	room.message("Сверяем запасы…")
	room.back.grab_focus()
	_read()


func reset() -> void:
	if is_instance_valid(confirmation): confirmation.close()
	_timer.stop()
	room.site.clear()
	hide()
	_data = {}
	_campaign = ""
	_pending = ""
	_leaving = false
	_taps = 0


func _back() -> void:
	if not visible or is_instance_valid(confirmation): return
	if not _pending.is_empty():
		_leaving = true
		_taps = 0
		return
	reset()
	closed.emit()


func _lands() -> void:
	if _data.is_empty() or not _pending.is_empty() or not visible: return
	var target := int(_data.works[_index].resource_index)
	reset()
	land_requested.emit(target, _index)


func _read() -> void:
	if not visible or not _pending.is_empty() or is_instance_valid(confirmation): return
	_pending = "lands"
	requested.emit({"op":"lands"})


func _write(action: String) -> void:
	if not visible or _data.is_empty() or not _pending.is_empty(): return
	_timer.stop()
	var order := {"action":action}
	if action != "settle": order.index = _index
	_pending = action
	requested.emit({"op":"land","key":_data.key,"revision":_data.revision,"order":order})


func _schedule() -> void:
	if not visible or _data.is_empty() or not _pending.is_empty() or is_instance_valid(confirmation): return
	for item in _data.works:
		if item.remaining_secs > 0:
			_timer.start(1)
			return
	if _data.plots.any(func(plot): return plot.get("guard","") != "" or plot.get("remaining_secs",0) > 0):
		_timer.start(5)


func _select(index: int) -> void:
	if _pending not in ["","lands"] or _taps > 0 or _data.is_empty() or is_instance_valid(confirmation): return
	_index = index
	_render()


func _act() -> void:
	if _data.is_empty() or not visible or is_instance_valid(confirmation): return
	var work: Dictionary = _data.works[_index]
	if work.remaining_secs > 0:
		_help()
	elif _pending.is_empty() and work.can_build and not work.built:
		_timer.stop()
		confirmation = room.confirm(work, _data.plots, _submit)
		confirmation.closed.connect(func():
			confirmation = null
			_schedule())


func _submit() -> void:
	if not is_instance_valid(confirmation) or not confirmation.visible: return
	confirmation.close()
	room.action.disabled = true
	room.notice("Проверяем смету…")
	_write("build")


func _help() -> void:
	if _data.is_empty() or not visible or _leaving or is_instance_valid(confirmation): return
	var work: Dictionary = _data.works[_index]
	if not work.can_assist or work.remaining_secs <= 0: return
	# Только отдельные уже совершённые нажатия. Каждый следующий приказ
	# требует нового ключа и положительного остатка из предыдущего ответа.
	if _pending in ["assist","lands"]:
		if _taps + int(_pending == "assist") < work.remaining_secs: _taps += 1
	elif _pending.is_empty():
		_write("assist")


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if event is InputEventKey and event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		get_viewport().set_input_as_handled()


static func _valid(data: Dictionary) -> bool:
	if not data.get("key") is String or data.key.is_empty() or not data.get("revision") is String \
			or not data.get("works") is Array or data.works.size() != 2 \
			or not data.get("plots") is Array or data.plots.size() != Workroom.Stock.KEYS.size():
		return false
	for i in Workroom.KEYS.size():
		var work: Variant = data.works[i]
		var plot: Variant = data.plots[i]
		if not work is Dictionary or not plot is Dictionary or work.get("index") != i \
				or work.get("key") != Workroom.KEYS[i] or work.get("resource_index") != i \
				or not work.get("can_build") is bool or not work.get("can_assist") is bool or not work.get("built") is bool:
			return false
		for field in ["name","rate","future_rate","bonus_rate","reason"]:
			if not work.get(field) is String: return false
		for field in ["name","resource_name","rate","stock","guard"]:
			if not plot.get(field) is String: return false
		if not plot.stock.is_valid_int() or plot.stock.begins_with("-") or plot.stock.length() > 20: return false
		for field in ["duration_secs","remaining_secs"]:
			if typeof(work.get(field)) not in [TYPE_INT,TYPE_FLOAT] or work[field] < 0: return false
		for field in ["cost","deficit"]:
			if not work.get(field) is Array or work[field].size() != data.plots.size(): return false
			for j in data.plots.size():
				var amount: Variant = work[field][j]
				if not amount is String or not amount.is_valid_int() or amount.begins_with("-"): return false
				if j >= 2 and amount != "0": return false
				if field == "deficit" and work.can_build and amount != "0": return false
	return true


func _render() -> void:
	room.present(_data, _index, _reduced)
	room.guard.visible = not land_requested.get_connections().is_empty()


func _problem(text: String) -> void:
	_taps = 0
	_data = {}
	room.message(text, true)


func receive(answer: Dictionary, reduced_motion := false) -> bool:
	if not visible or answer.get("page","home") != "home":
		reset()
		return false
	if _pending.is_empty(): return true
	var phase := _pending
	_pending = ""
	if _leaving:
		_back()
		return true
	var home: Dictionary = answer.home if answer.get("home") is Dictionary else {}
	var data: Dictionary = home.lands if home.get("lands") is Dictionary else {}
	if not _campaign.is_empty() and home.get("campaign_id",_campaign) != _campaign:
		reset()
		return false
	var error: Variant = answer.get("error")
	var valid := _valid(data)
	if not valid or not answer.get("ok",false):
		# Последняя секунда могла истечь в пути. Свежий отказ возвращает
		# актуальные запасы и готовность. Старые нажатия уже неприменимы.
		if phase in ["assist","build"] and not _data.is_empty() and valid and _data.key != data.key:
			_taps = 0
			_data = data
			_render()
			if not data.works[_index].built:
				room.notice(error if error is String and not error.is_empty() else "Условия изменились. Проверьте смету.",true)
			room.tabs[_index].grab_focus()
			_schedule()
		else:
			_problem(error if error is String and not error.is_empty() else "Сведения о стройке недоступны. Обновите данные.")
		return true
	var fresh := _data.is_empty()
	var completed := false
	if phase == "lands":
		for i in data.works.size():
			if data.works[i].built and (fresh or not _data.works[i].built): completed = true
	_campaign = home.get("campaign_id","")
	_reduced = reduced_motion or home.get("reduced_motion",false) == true
	_data = data
	_render()
	var work: Dictionary = _data.works[_index]
	if fresh or (work.built and phase in ["assist","lands"] and not get_viewport().gui_get_focus_owner()):
		room.tabs[_index].grab_focus()
	elif phase == "build" and work.can_assist:
		room.action.grab_focus()
	if completed:
		_taps = 0
		_write("settle")
	elif _taps > 0 and work.can_assist and work.remaining_secs > 0:
		_taps -= 1
		_write("assist")
	else:
		_taps = 0
		_schedule()
	return true


# Главный маршрут снимает отложенный land, если run_ack сменил ключ.
func sync_after_run(home: Dictionary) -> bool:
	if not visible or _pending == "lands" or _data.is_empty(): return false
	var queued := not _pending.is_empty()
	if home.get("campaign_id") != _campaign:
		reset()
		closed.emit()
		return queued
	var data: Dictionary = home.lands if home.get("lands") is Dictionary else {}
	if data.get("key") == _data.key and data.get("revision") == _data.revision: return false
	var interrupted := queued or is_instance_valid(confirmation)
	if is_instance_valid(confirmation): confirmation.close()
	_timer.stop()
	_taps = 0
	_pending = ""
	if _leaving:
		_back()
	elif not _valid(data):
		_problem("Сведения о стройке изменились. Обновите данные.")
	else:
		_data = data
		_render()
		if interrupted:
			room.notice("Данные изменились. Проверьте условия заново.",true)
			room.tabs[_index].grab_focus()
		_schedule()
	return queued
