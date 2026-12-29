extends "res://verification/desktop_entry.gd"

# Обычный прогон проверяет границу запуска без ожидания. С GL_FARM_MINUTE=1
# ждём два настоящих интервала, не подменяя часы и не ускоряя награды.
var page
var start := 0
var gold := 0
var id := 0


func _run() -> void:
	deadline += 160000
	if not await _start(): return
	root.size = Vector2i(740,720)
	root.content_scale_factor = 1.25
	if not await _wait_for_camera(): return
	page = game.get_node("Chapters")
	_click(game.get_node("Home")._entrances.gate)
	if not await _page("chapters"): return
	_click(page.world.get_node("Go"))
	if page.view.copy:
		_click(page.labels.get_node("Action"))
		if not await _page("saves"): return
		_click(game.get_node("Saves")._confirm)
		if not await _page("chapters"): return
		if page.world.visible: _click(page.world.get_node("Go"))
	if not await _first_battle(): return
	if not await _assign(): return
	if not await _cancel(): return
	if OS.get_environment("GL_FARM_MINUTE")=="1":
		_click(page.labels.get_node("Lessons"))
		page.modal.x_button.grab_focus()
		if not await _minute(1): return
		if not _check(page.modal.visible and page._panel=="Lessons" and page.modal.x_button.has_focus(),
				"начисление не должно закрыть обучение или потерять фокус"): return
		_key(KEY_ESCAPE)
		await process_frame
		_click(page.labels.get_node("Action"))
		_click(page.lineup.start)
		if not await _minute(2): return
		if not _check(page.lineup.visible and page.lineup._confirming and page.lineup.cancel.has_focus(),
				"начисление не должно подтвердить или отменить отзыв"): return
		_key(KEY_ESCAPE)
		_key(KEY_ESCAPE)
		await process_frame
	if not await _recall(): return
	if not _check(not errors.failed,"ошибка в журнале клиента"): return
	print("GL_CHAPTER_FARMING_OK")
	quit(0)


func _first_battle() -> bool:
	id = int(game.snapshot.founder_id)
	if not _check(not page.labels.has_node("Farm") and page.labels.get_node("Action").text=="В бой",
			"первое прохождение вручную"): return false
	var old_gold: String=page.labels.get_node("Gold").text
	_click(page.labels.get_node("Action"))
	if not _check(page.lineup.visible and page.lineup._stage.text==page.view.places[0]+" · Уровень 1"
			and game.pending.is_empty(), "открыта подготовка без боя"): return false
	_click(page.lineup._places[1])
	_click(page.lineup.start)
	if not await _page("chapters"): return false
	if not _check(page._first_playback and page.receipt.slots[1]==id,"участник на выбранном месте"): return false
	var member: Dictionary=page.receipt.last.heroes[0]
	if not _check(int(member.slot)==1 and page.field.actors[int(member.actor_id)].at==Vector2(304,400),
			"позиция на поле должна соответствовать выбору в отряде"): return false
	_key(KEY_ESCAPE)
	if not _check(page._watching and page.labels.get_node("Done").disabled,"первый бой нельзя пропустить"): return false
	if not _check(page.labels.get_node("Gold").text==old_gold and "В бою" in page.labels.get_node("StageStatus").text
			and page._notice.text=="Идёт бой","до завершения показа нельзя раскрывать исход и выплату"): return false
	if not await _finish_first(page): return false
	if not _check(page.labels.get_node("Gold").text=="%s зол."%page.view.gold
			and "Пройдено" in page.labels.get_node("StageStatus").text and "Пройдено" in page._notice.text,
			"после последнего кадра должны появиться результат и новая сумма"): return false
	_key(KEY_ESCAPE)
	await process_frame
	page._pick(1)
	return _check(page.labels.get_node("Action").text=="В бой" and page.labels.has_node("Farm")
			and not page.labels.has_node("Single") and not page.labels.has_node("Replay"),
			"после победы доступны обычный бой и фарм")


func _assign() -> bool:
	_click(page.labels.get_node("Farm"))
	if not _check(page.lineup.visible and page.lineup._farm, "отдельная подготовка фарма"): return false
	start = Time.get_ticks_msec()
	gold = int(game.snapshot.gold)
	_click(page.lineup.start)
	if not await _page("chapters"): return false
	if not _check(game.snapshot.farms.size()==1 and int(game.snapshot.gold)==gold
			and game.snapshot.farms[0].attempts==0 and page.cleared==1,"сразу нет награды"): return false
	var timer: Label = page.modal.sheet.get_node("List/Rows/Timer"+str(id))
	if not _check(timer.text in ["До боя  1:00","До боя  0:59"],"первый отсчёт "+timer.text): return false
	if not _backlog(timer): return false
	_key(KEY_ESCAPE)
	await process_frame
	return true


# Меняется только тестовое представление окна. Время сеанса и его
# снимок остаются прежними, как и при последующей проверке реальной минуты.
func _backlog(timer: Label) -> bool:
	var stop: Button=page.modal.sheet.get_node("List/Rows/Stop"+str(id))
	var original: Dictionary=page.home
	page.home=original.duplicate(true)
	page.home.farms[0].next_at_ms=floori(Time.get_unix_time_from_system()*1000.0)-12*60000
	stop.grab_focus()
	page._dispatch._clock=-1
	page._dispatch.tick(page)
	var waiting: bool=stop.disabled and timer.text=="Расчёт за 13 мин" and page.modal.x_button.has_focus()
	page.home.farm_hold=true
	page._dispatch._clock=-1
	page._dispatch.tick(page)
	var held: bool=stop.disabled and "Пауза" in timer.text
	page.home=original
	page._dispatch._clock=-1
	page._dispatch.tick(page)
	return _check(waiting and held and not stop.disabled and "До боя" in timer.text,
			"во время расчёта отряд нельзя отозвать, после него кнопка снова доступна")


func _cancel() -> bool:
	var before: Dictionary = game.snapshot.duplicate(true)
	_click(page.labels.get_node("Action"))
	_click(page.lineup.start)
	if not _check(page.lineup._confirming and page.lineup.cancel.has_focus()
			and not page.lineup._warning.text.is_empty(),"отзыв требует подтверждения"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	await process_frame
	return _check(not page.lineup.visible and before==game.snapshot,"отмена сохраняет задание")


func _minute(turn: int) -> bool:
	while Time.get_ticks_msec()-start < turn*60000+5000 and game.snapshot.farms.size()==1 \
			and game.snapshot.farms[0].attempts<turn:
		await process_frame
	var waited := Time.get_ticks_msec()-start
	if not _check(game.snapshot.farms.size()==1 and game.snapshot.farms[0].wins==turn
			and waited>=turn*60000 and int(game.snapshot.gold)==gold+2*turn and page.cleared==1,
			"ровно один повтор за минуту, глава без продвижения"): return false
	print("GL_MINUTE ",turn," ",waited," ms")
	return true


func _recall() -> bool:
	_click(page.labels.get_node("Farms"))
	_click(page.modal.sheet.get_node("List/Rows/Stop"+str(id)))
	if not await _page("chapters"): return false
	if not _check(game.snapshot.farms.is_empty(),"отзыв из списка отрядов"): return false
	_click(page.labels.get_node("Action"))
	_click(page.lineup.start)
	if not await _page("chapters"): return false
	return _check(page._watching and not page.receipt.first and page.receipt.last.stage==1
			and page.receipt.wins==1 and page.cleared==1,"обычный повтор после отзыва")
