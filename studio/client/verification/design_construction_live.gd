extends "res://verification/lands_live.gd"

# Тот же транспорт и ограничение времени запроса, что у Земель.
# Только экспорт учебной кампании с двумя улучшениями и караулами.
const ARCHIVE := "95608cdda97bedf2205f7ddb8287ff043d49593d8cb369e5b83ac894ffb245dc"
const Construction := preload("res://studio/construction/construction.gd")
var building: Construction
var orders: Array[String] = []


func _run() -> void:
	var home := OS.get_environment("HOME")
	var saves := OS.get_user_data_dir().path_join("construction-%d" % Time.get_ticks_usec())
	var archive := home.path_join("yard-before.glstudio")
	if not home.begins_with("/private/tmp/gl-") or OS.get_environment("CFFIXED_USER_HOME") != home \
			or DisplayServer.get_name() != "headless" or AudioServer.get_driver_name() != "Dummy" \
			or not saves.begins_with(home + "/") or DirAccess.dir_exists_absolute(saves) \
			or not FileAccess.file_exists(archive) or DirAccess.open(home).is_link(archive) \
			or FileAccess.get_sha256(archive) != ARCHIVE or DirAccess.make_dir_absolute(saves) != OK:
		push_error("Нужны изолированный профиль и учебный экспорт перед стройкой.")
		quit(1)
		return
	create_timer(70).timeout.connect(func(): quit(1))
	bridge = ClassDB.instantiate(&"GuildStudio")
	var init := {"op":"init","root":saves.path_join("r02-studio-v4")}
	if _request(init).is_empty() or _request({"op":"saves"}).is_empty():
		quit(1)
		return
	var preview := _request({"op":"preview","path":archive})
	if preview.is_empty() or _request({"op":"confirm_copy","key":preview.view.preview.key}).get("page") != "home":
		quit(1)
		return
	building = Construction.new()
	root.add_child(building)
	building.requested.connect(func(request): pending.append(request))
	building.open()
	if not _deliver() or not await _natural() or not await _assisted():
		quit(1)
		return
	building.reset()
	bridge = ClassDB.instantiate(&"GuildStudio")
	var fresh := _request(init)
	if not fresh.is_empty():
		var works: Array = fresh.home.lands.works
		_check(works[0].built and works[1].built and works[0].rate == "24" and works[1].rate == "16",
			"После перезапуска должны сохраниться оба объекта и обе ставки")
	_check(orders.count("build") == 2, "Нужно по одной оплате каждой постройки")
	if not failed: print("DESIGN_CONSTRUCTION_LIVE_OK")
	quit(1 if failed else 0)


func _deliver() -> bool:
	while not pending.is_empty():
		var request: Dictionary = pending.pop_front()
		if request.op == "land": orders.append(request.order.action)
		var answer := _request(request)
		if answer.is_empty() or not _check(building.receive(answer) and not building.room.retry.visible,
				"Ответ модели должен обновить стройку"): return false
	return true


func _press(key: Key, repeats := 0) -> void:
	for i in repeats + 2:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = i <= repeats
		event.echo = i > 0 and event.pressed
		root.push_input(event,true)


func _start_build(index: int) -> bool:
	var room := building.room
	room.tabs[index].grab_focus()
	_press(KEY_ENTER)
	if not _check(not room.action.disabled and building._index == index,"Работа должна быть доступна"): return false
	var before := building._data
	room.action.grab_focus()
	_press(KEY_SPACE)
	if not _check(is_instance_valid(building.confirmation) and building.confirmation.cancel.has_focus()
			and pending.is_empty(),"Просмотр не должен списывать материалы"): return false
	building.confirmation.action.grab_focus()
	_press(KEY_ENTER,8)
	if not _check(pending.size() == 1 and pending[0].order == {"action":"build","index":index},
			"Удержание подтверждения должно отправить одну покупку") or not _deliver(): return false
	var data := building._data
	for j in 2:
		var paid := int(before.plots[j].stock) - int(data.plots[j].stock)
		# Между чтением и подтверждением могла пройти граница секунды.
		var income := ceili((int(data.now) - int(before.now)) * int(before.works[j].rate) / 60.0)
		var price := int(before.works[index].cost[j])
		if not _check(paid <= price and paid >= price - income, "Расход должен совпасть со сметой"): return false
	return _check(data.works[index].remaining_secs > 0 and data.works[index].can_assist
		and room.action.has_focus(), "После оплаты нужен доступ к помощи")


func _natural() -> bool:
	if not _start_build(0): return false
	var deadline := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < deadline and not building._data.works[0].built:
		await process_frame
		if not _deliver(): return false
	return _check(building._data.works[0].built and orders == ["build","settle"]
		and building._data.works[0].rate == "24", "Первый заказ должен завершиться без помощи")


func _assisted() -> bool:
	if not _start_build(1): return false
	for key in [KEY_SPACE,KEY_ENTER]:
		var before := int(building._data.works[1].remaining_secs)
		var count := orders.size()
		_press(key,12)
		if not _deliver(): return false
		if not _check(orders.size() == count + 1 and orders.back() == "assist"
				and building._data.works[1].remaining_secs < before, "Удержание должно помочь один раз"): return false
	var left := int(building._data.works[1].remaining_secs)
	for i in left:
		_press(KEY_SPACE)
	_press(KEY_SPACE)
	if not _deliver(): return false
	return _check(building._data.works[1].built and not building.room.action.visible
		and building._data.works[1].rate == "16", "Последняя секунда должна закрыть помощь")
