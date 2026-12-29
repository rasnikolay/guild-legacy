extends "res://verification/chapters.gd"

# Штатное продвижение до двух приглашений в новой кампании.
func _prepare() -> bool:
	var args := OS.get_cmdline_user_args()
	if not _check(DisplayServer.get_name()=="headless" and args.size()==1,"режим проверки"): return false
	var dir := args[0].simplify_path()
	var folder := DirAccess.open(dir)
	if not _check(dir.is_absolute_path() and dir.get_file().begins_with("gl-studio-") and folder!=null,"изоляция"): return false
	folder.include_hidden=true
	if not _check(folder.get_directories().is_empty() and folder.get_files()==PackedStringArray([".gl-test"])
			and not folder.is_link(".gl-test"),"нужна чистая папка проверки"): return false
	root.size=WINDOWS[1]
	game=load("res://studio/main.tscn").instantiate()
	game.studio_root=dir.path_join("r02-studio-v4")
	game.muted=true
	root.add_child(game)
	if not await _page("home"): return false
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"create","guild":"Гильдия","founder":"Ш".repeat(36)})
	if not await _page("home"): return false
	screen=game.get_node("Chapters")
	if not await _gate(): return false
	if screen.view.copy:
		if not _press("Action") or not await _page("saves"): return false
		if not _click(game.get_node("Saves")._confirm) or not await _page("chapters"): return false
		if screen.world.visible and not _enter_stage(): return false
	for n in range(10,161,10):
		if not _press("Action") or not await _page("chapters"): return false
		if not _check(screen.view.goal==n,"подход к рубежу %d"%n): return false
		if not await _train(0,n/10) or not await _train(1,n/10): return false
		if not await _fight() or not _check(screen.view.cleared==n,"рубеж %d"%n): return false
		if n==130 and not await _check_loot(): return false
		if n%40==0:
			if not await _advance(): return false
		if n in [120,160]:
			var id := "2" if n==120 else "3"
			if not _press("Party"): return false
			if not _check(not screen.modal.sheet.has_node("Gear"+id),"нет снаряжения кандидата"): return false
			if not _press("Pick"+id) or not await _page("chapters"): return false
			if not _check(screen.modal.sheet.has_node("Gear"+id),"вход после приглашения"): return false
			if n==120 and (not _press("Front2") or not await _page("chapters")): return false
			if not _press("Close"): return false
	return _check(screen.view.line.map(func(id): return int(id))==[2,1,3],"выбранный строй "+str(screen.view.line))

func _gate() -> bool:
	return _click(game.get_node("Home")._entrances.gate) and await _page("chapters") and _enter_stage()

func _check_loot() -> bool:
	var issued: Dictionary=screen.receipt.duplicate(true)
	if not _check(not issued.loot.is_empty(),"находка перед переходом"): return false
	if not await _round_trip("2",false) or not _press("Loot"): return false
	if screen.modal.visible and not _press("Item0"): return false
	if not await _page("gear"): return false
	var gear=game.get_node("Gear")
	if not _check(gear._review.visible and gear._review._right.id==issued.loot[0].item_id,"сравнение прежней находки"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if screen.modal.visible: _key(KEY_ESCAPE)
	return _check(screen.receipt==issued,"без второй выдачи") and _press("Target")

func _mixed_press() -> bool:
	if not _press("Party"): return false
	var sheet: Control=screen.modal.sheet
	var at := (sheet.get_node("Gear2") as Button).get_global_rect().get_center()
	for end in [sheet.get_global_rect().position-Vector2(1,1),sheet.get_node("Gear3").get_global_rect().get_center(),at]:
		_mouse(at,true)
		_mouse(end,false,end==at)
		if not _check(game.pending=="" and screen.modal.visible,"смешанный или отменённый жест"): return false
	return _press("Close")

func _round_trip(id: String,keyboard: bool,namesake := false) -> bool:
	var stage: int=screen.selected
	var line: Array=screen.view.line.duplicate()
	var state: Dictionary=game.snapshot.duplicate(true)
	var receipt: Dictionary=screen.receipt.duplicate(true)
	var busy: String=screen.home.heroes.filter(func(h): return h.id==id).front().busy_reason
	if not _press("Party"): return false
	await process_frame
	await process_frame
	var sheet: Control=screen.modal.sheet
	var button: Button=sheet.get_node("Gear"+id)
	if not _fits(sheet) or not _name_fits(sheet,1): return false
	if busy!="" and not _check(button.accessibility_description==busy,"причина занятости"): return false
	var bounds: Rect2=root.get_final_transform()*button.get_global_rect()
	if not _check(Rect2(Vector2.ZERO,root.size).encloses(bounds) and bounds.size.y>=40,"доступная цель"): return false
	if namesake and not _check(button.text.ends_with("№"+id),"отличие тёзок"): return false
	var move := InputEventMouseMotion.new()
	move.position=bounds.get_center()
	root.push_input(move,false)
	if not _check(game.pending=="" and game.snapshot==state,"наведение без смены героя"): return false
	if keyboard:
		for i in screen.modal.focusables.size():
			if button.has_focus(): break
			_key(KEY_TAB)
		if not _check(button.has_focus(),"переход Tab"): return false
		_key(KEY_ENTER)
	elif not _click(button): return false
	if not await _page("gear"): return false
	var gear=game.get_node("Gear")
	if not _check(game.snapshot.hero_id==id and gear._sets.hero_id==id and gear._data.size()==16
			and not gear._review.visible,"снаряжение выбранного участника"): return false
	if busy!="" and not _check(gear._busy==busy and gear._equip.disabled and gear._trial.disabled
			and gear._fit.disabled,"занятому доступен только осмотр"): return false
	if keyboard: _key(KEY_ESCAPE)
	elif not _click(gear._back): return false
	if not await _page("chapters"): return false
	if not _check(screen.modal.visible and screen.modal.sheet.get_node("Gear"+id).has_focus(),"фокус у исходной строки"): return false
	if not _check(screen.selected==stage and screen.view.line==line and screen.receipt==receipt
			and game.snapshot==state and not screen._watching,"этап и состав без боя, награды и смены героя двора"): return false
	_key(KEY_ESCAPE)
	return _check(not screen.modal.visible and screen.labels.get_node("Party").has_focus(),"обратно к отряду")

# Только отображение имён и порядок на входе вымышлены. Идентификаторы,
# снаряжение и повторный состав при возврате получаем от адаптера.
func _namesakes() -> bool:
	for id in ["2","3"]:
		screen.home=game.snapshot.duplicate(true)
		var rows: Array=screen.home.heroes
		rows[1].name="Сокол"
		rows[2].name="Сокол"
		screen.home.heroes=[rows[0],rows[2],rows[1]]
		if not await _round_trip(id,id=="2",true): return false
	return true

func _equip_member() -> bool:
	var line: Array=screen.view.line.duplicate()
	var stage: int=screen.selected
	var founder: Dictionary=game.snapshot.equipment.duplicate(true)
	if not _press("Party") or not _press("Gear2") or not await _page("gear"): return false
	var gear=game.get_node("Gear")
	var rows: Array=gear._rows.filter(func(b): return b.visible and b._item.slot not in [12,13] and b._item.can_equip)
	if not _check(not rows.is_empty(),"доступна вещь для спутника") or not _click(rows.front()): return false
	var item: String=gear._selected_id
	var slot: int=gear._slot
	if not _click(gear._equip) or not await _page("gear"): return false
	if not _check(gear._sets.hero_id=="2" and gear._data[slot].worn.id==item,"надето на спутника"): return false
	var revision=game.snapshot.revision
	if not _click(gear._back) or not await _page("chapters"): return false
	if not _check(screen.modal.sheet.get_node("Gear2").has_focus() and screen.selected==stage and screen.view.line==line
			and game.snapshot.equipment==founder and game.snapshot.revision==revision,"после замены сохранены выбор и строй"): return false
	return _press("Close")

func _switch_hero() -> bool:
	if not _press("Party") or not _press("Gear2") or not await _page("gear"): return false
	var gear=game.get_node("Gear")
	if not _click(gear._party[2]) or not await _page("gear"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(game.snapshot.hero_id=="3" and screen.modal.sheet.get_node("Gear2").has_focus(),
			"явная смена героя и возврат к кнопке входа"): return false
	return _press("Close")

func _pause_run() -> bool:
	if not await _yard_from_stage(): return false
	if not _click(game.get_node("Home")._buttons.begin) or not await _page("map"): return false
	if not _click(game.get_node("Map")._depart) or not await _page("fight"): return false
	var fight=game.get_node("Fight")
	fight._hud.speed_requested.emit(0)
	if not await _page("fight") or not _check(fight._speed==0,"пауза вылазки"): return false
	fight._leave()
	return await _page("home") and await _gate()

func _run() -> void:
	if not await _prepare(): return
	if not _chapter_first(4): return
	for dims in WINDOWS.slice(0,2):
		for zoom in [1.0,1.25]:
			if not await _resize_window(dims,zoom): return
			if not _mixed_press(): return
			if not await _round_trip("1",true) or not await _namesakes(): return
	if not await _equip_member() or not await _switch_hero() or not await _pause_run(): return
	var busy: Array=screen.home.heroes.filter(func(h): return not h.busy_reason.is_empty())
	if not _check(not busy.is_empty(),"есть участник действующей вылазки"): return
	for dims in WINDOWS.slice(0,2):
		for zoom in [1.0,1.25]:
			if not await _resize_window(dims,zoom) or not await _round_trip(busy[0].id,zoom>1): return
	root.remove_child(game)
	game.free()
	print("CHAPTER_PARTY_GEAR_OK")
	quit(0)
