extends "res://verification/chapter_loot.gd"

var sent := []


func _walk_to_gate() -> bool:
	await _resize(778,1.0)
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"create","guild":"Гильдия","founder":"Основатель"})
	if not await _page("home"): return false
	if not _tap(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return false
	screen=game.get_node("Chapters")
	if screen.view.copy:
		if not _tap(screen.world.get_node("Go")): return false
		if not _tap(screen.labels.get_node("Action")) or not await _page("saves"): return false
		if not _tap(game.get_node("Saves")._confirm) or not await _page("chapters"): return false
	if not _tap(screen.world.get_node("Go")): return false
	screen.requested.connect(func(command): sent.append(command))
	for n in range(1,10):
		if not _deploy() or not await _page("chapters"): return false
		var expected := {"kind":"deploy","stage":n,"slots":[1,0,0,0,0],"confirmed":false}
		if not _check(screen._watching and screen.receipt.wins==1 and sent.size()==n
				and sent.back().order==expected,"один бой по явному нажатию"): return false
		if not _finish_view(): return false
	return _check(screen.target==10 and screen.field.marching and screen.field._first_stop==8,
			"после девятой победы отряд идёт от последней остановки к рубежу")


func _inspect() -> bool:
	var field=screen.field
	var hero: Node2D=field.map_hero
	field._process(0.04)
	var nine: Button=field.layer.get_child(8)
	var point := Vector2(359,320)
	var move := InputEventMouseMotion.new()
	move.position=point
	move.global_position=point
	root.push_input(move,false)
	if not _check(root.gui_get_hovered_control()==nine and field.marching,"наведение на I–9 по координатам окна"): return false
	var position := hero.position
	var time: float=field.elapsed
	_mouse(point)
	if not _check(screen.selected==9 and nine.has_focus() and field.target==8 and screen.target==10,
			"осмотр выделяет I–9, цель остаётся I–10"): return false
	if not _check(field.map_hero==hero and field.marching and field.elapsed==time and field.map_hero.position==position,
			"щелчок не переносит героя с %s в %s"%[position,field.map_hero.position]): return false
	await process_frame
	if not _check(field.elapsed>time and field.marching and hero.position!=position,
			"ход продолжается со следующего кадра"): return false
	_key(KEY_LEFT)
	_key(KEY_ENTER)
	if not _check(screen.selected==8 and field.target==7 and field.layer.get_child(7).has_focus(),
			"осмотр предыдущего этапа с клавиатуры"): return false
	_key(KEY_HOME)
	if not _check(screen.selected==10 and field.target==9 and field.map_hero==hero and field.marching
			and field.elapsed>time,"возврат к цели не начинает ход заново"): return false
	return _tap(nine) and _check(screen.selected==9 and field.map_hero==hero,"повторный осмотр I–9")


func _arrival() -> bool:
	var field=screen.field
	while field.marching and field.elapsed<2.0: await process_frame
	var gate: Vector2=field.layer.get_child(9).get_rect().get_center()
	if not _check(not field.marching and absf(field.map_hero.position.x-gate.x)<0.1
			and screen.selected==9 and field.layer.get_child(8).has_focus(),
			"отряд остановился у ворот, осмотр I–9 сохраняет фокус"): return false
	if not _press("Action") or not _check(screen.lineup.visible and not screen.lineup._first,
			"подготовка на выбранном пройденном этапе"): return false
	_key(KEY_ESCAPE)
	await process_frame
	return _check(not screen.lineup.visible and not screen._watching and not field.marching and screen.selected==9
			and screen.labels.get_node("Action").has_focus() and absf(field.map_hero.position.x-gate.x)<0.1,
			"отмена подготовки не начинает движение заново")


func _run() -> void:
	if not await _start() or not await _walk_to_gate(): return
	var before: Dictionary=game.snapshot.duplicate(true)
	var receipt: Dictionary=screen.receipt.duplicate(true)
	var key: String=screen.view.key
	if not await _inspect() or not await _arrival(): return
	if not _check(sent.size()==9 and game.pending=="" and game.page=="chapters" and screen.view.key==key
			and game.snapshot==before and screen.receipt==receipt,"без повторного входа, приказа и выдачи"): return
	print("CHAPTER_WALK_OK")
	quit(0)
