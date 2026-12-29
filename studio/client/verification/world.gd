extends "res://verification/chapters.gd"

var atlas
var requests := []
var places := []

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var home := OS.get_environment("HOME")
	if not _check(DisplayServer.get_name()=="headless" and AudioServer.get_driver_name()=="Dummy" and args.size()==1
			and home.begins_with("/private/tmp/gl-") and OS.get_user_data_dir().begins_with(home+"/"),"режим проверки"): return
	var dir := args[0].simplify_path()
	var folder := DirAccess.open(dir)
	if not _check(dir.is_absolute_path() and dir.get_file().begins_with("gl-studio-") and folder!=null,"изоляция"): return
	folder.include_hidden=true
	if not _check(folder.get_directories().is_empty() and folder.get_files()==PackedStringArray([".gl-test"])
			and not folder.is_link(".gl-test"),"нужна чистая папка проверки"): return
	root.size=WINDOWS[1]
	game=load("res://studio/main.tscn").instantiate()
	game.studio_root=dir.path_join("r02-studio-v4")
	game.muted=true
	root.add_child(game)
	if not await _page("home"): return
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"create","guild":"Гильдия","founder":"Основатель"})
	if not await _page("home"): return
	if not _click(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return
	screen=game.get_node("Chapters")
	if screen.view.copy:
		if not _enter_stage(): return
		if not _press("Action") or not await _page("saves"): return
		if not _click(game.get_node("Saves")._confirm) or not await _page("chapters"): return
	atlas=screen.world
	screen.requested.connect(func(command): requests.append(command.op))
	screen.place_changed.connect(func(chapter,watching): places.append([chapter,watching]))
	if not await _windows_world(): return
	if not await _route(): return
	if not await _party_return(): return
	root.remove_child(game)
	game.free()
	if not _check(true,"конец"): return
	print("GL_WORLD_OK")
	quit()

func _open_world() -> bool:
	places.clear()
	requests.clear()
	if not _press("Back") or not _check(atlas.visible and not screen.board.visible and atlas.terrain.has_focus()
			and places==[[0,false]],"открытие карты без боя"): return false
	places.clear()
	return true

func _tap_world(id: String) -> bool:
	return _click(atlas.get_node(NodePath(id)))

func _arrived(n: int) -> bool:
	if not _check(places==[[(n-1)/40+1,false]],"место при выходе с карты %s, масштаб %s"%[places,atlas.terrain.zoom]): return false
	_key(KEY_ENTER)
	return _check(not atlas.visible and screen.board.visible and screen.selected==n and screen.field.layer.get_child((n-1)%10).has_focus()
			and requests.is_empty() and game.pending=="","возврат на знак %d без приказа"%n)

func _geometry() -> bool:
	var terrain=atlas.terrain
	var rect := Rect2(Vector2.ZERO,terrain.size)
	var used := []
	for sign: Rect2 in atlas.terrain.signs:
		if not _check(rect.encloses(sign) and not used.any(func(b): return b.intersects(sign)),"границы меток"): return false
		used.append(sign)
	used.clear()
	for node in atlas.get_children():
		if not node.visible or node==terrain: continue
		var box: Rect2=node.get_rect()
		if not _check(atlas.get_rect().encloses(box) and not used.any(func(b): return b.intersects(box)),"границы "+node.name): return false
		used.append(box)
		if node is Button:
			if not _check(box.size.x>=40 and box.size.y>=40,"размер "+node.name): return false
		if node is Button and node in atlas._tools:
			for sign: Rect2 in terrain.signs:
				if not _check(not box.intersects(Rect2(terrain.position+sign.position,sign.size)),"метки и масштаб"): return false
		if node is Button or node is Label:
			var font: Font=node.get_theme_font("font")
			var measured := font.get_multiline_string_size(node.text,HORIZONTAL_ALIGNMENT_LEFT,-1,node.get_theme_font_size("font_size"))
			if not _check(measured.x<=box.size.x and measured.y<=box.size.y,"подпись %s %s в %s"%[node.name,measured,box.size]): return false
	return true

func _windows_world() -> bool:
	if not _check(atlas.visible and not screen.board.visible and atlas.terrain.has_focus(),"первый вход через карту"): return false
	for dims in WINDOWS.slice(0,2):
		for scale_factor in [1.25,1.0]:
			root.size=dims
			root.content_scale_factor=scale_factor
			await process_frame
			await process_frame
			var bounds: Rect2=root.get_final_transform()*atlas.get_global_rect()
			if not _check(bounds.size.distance_to(Vector2(dims))<3 and atlas.terrain.has_focus(),"окно и фокус"): return false
			if not _geometry(): return false
			if dims.x==1280 and scale_factor==1.0:
				if not _check(atlas.terrain.position.y==58 and atlas.terrain.size.y==584 and atlas.get_node("Go").size.y==48,"высоты по эскизу"): return false
	_key(KEY_TAB)
	if not _check(atlas.get_node("Go").has_focus(),"переход к участкам"): return false
	_key(KEY_HOME)
	if not _locks() or not _layers(): return false
	if not _tap_world("Go") or not _arrived(1): return false
	await process_frame
	if not _box() or not _open_world(): return false
	if not _tap_world("Lands"): return false
	_key(KEY_END)
	var site: int=atlas._site
	if not _tap_world("Go") or not await _page("home"): return false
	if not _check(game._lands.visible and game._lands._index==site,"открыт выбранный участок"): return false
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	if not _check(atlas.visible and atlas.showing_lands and atlas._site==site,"возврат к выбранной земле"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	var home=game.get_node("Home")
	if not _click(home._ledger.lands) or not await _page("chapters"): return false
	if not _check(atlas.visible and atlas.showing_lands,"вход со значка карты во дворе"): return false
	if not _tap_world("Chapters"): return false
	places.clear()
	requests.clear()
	for label in [true,false]:
		_wheel_at(0,3,label)
		if not _arrived(1) or not _open_world(): return false
		_key(KEY_0)
	return _tap_world("Go") and _arrived(1)

func _wheel_at(i: int,ticks: int,label := false) -> void:
	var point: Vector2=atlas.terrain.get_global_rect().position
	point+=atlas.terrain.signs[i].get_center() if label else atlas.terrain._pin(i)
	for tick in ticks:
		var wheel := InputEventMouseButton.new()
		wheel.button_index=MOUSE_BUTTON_WHEEL_UP
		wheel.position=point
		wheel.pressed=true
		root.push_input(wheel,true)
		wheel.pressed=false
		root.push_input(wheel,true)

func _locks() -> bool:
	var revision: String=game.snapshot.revision
	_key(KEY_RIGHT)
	for i in range(1,5):
		_pin(i)
		for label in [true,false]:
			_wheel_at(i,4,label)
			if not _check(atlas.terrain.zoom>2 and atlas.stage==1 and atlas.visible and not screen.board.visible
					and requests.is_empty() and game.snapshot.revision==revision and places.is_empty(),"закрытая глава при выборе и приближении"): return false
			_key(KEY_0)
	return true

func _layers() -> bool:
	_wheel_at(0,1)
	var before: Rect2=atlas.terrain.frame
	if not _tap_world("Lands"): return false
	if not _check(atlas.showing_lands and atlas.terrain.signs.size()==6 and atlas.terrain.frame.is_equal_approx(before),"участки на той же карте"): return false
	if not _tap_world("Chapters"): return false
	if not _check(not atlas.showing_lands and atlas.terrain.signs.size()==5 and atlas.terrain.frame.is_equal_approx(before)
			and requests.is_empty() and game.pending=="","смена слоя без записи и сброса камеры"): return false
	_key(KEY_0)
	return true

func _pin(i: int) -> void:
	var point: Vector2=atlas.terrain.get_global_rect().position+atlas.terrain.signs[i].get_center()
	_mouse(point,true)
	_mouse(point,false)

func _gestures() -> bool:
	var map: Control=atlas.terrain
	var point: Vector2=map.get_global_rect().position+atlas.terrain.signs[0].get_center()
	var wheel := InputEventMouseButton.new()
	wheel.position=point
	wheel.button_index=MOUSE_BUTTON_WHEEL_UP
	wheel.pressed=true
	root.push_input(wheel,true)
	wheel.pressed=false
	root.push_input(wheel,true)
	if not _check(atlas.terrain.zoom>1,"приближение у указателя"): return false
	var before: Rect2=atlas.terrain.frame
	_mouse(point,true)
	for shift in [Vector2(45,-25),Vector2.ZERO,Vector2(42,-30)]:
		var move := InputEventMouseMotion.new()
		move.button_mask=MOUSE_BUTTON_MASK_LEFT
		move.position=point+shift
		root.push_input(move,true)
	_mouse(point+Vector2(42,-30),false)
	if not _check(before!=atlas.terrain.frame and atlas.stage==200,"перетаскивание за метку без выбора"): return false
	_key(KEY_0)
	if not _check(atlas.terrain.zoom==1,"возврат к общему виду"): return false
	var button: Button=atlas.get_node("Go")
	point=button.get_global_rect().get_center()
	_mouse(point,true)
	_mouse(map.get_global_rect().get_center(),false)
	_mouse(point,true)
	_mouse(point,false,true)
	return _check(atlas.visible and requests.is_empty(),"отмена и отпускание вне кнопки")

func _party_return() -> bool:
	if not _open_world() or not _gestures(): return false
	_pin(0)
	if not _arrived(40): return false
	if not _press("Section0") or not _click(screen.field.layer.get_child(4)) or not _open_world(): return false
	if not _check(atlas.stage==5,"выбор пройденного этапа"): return false
	var focus := root.gui_get_focus_owner()
	game._send({"op":"settle"})
	if not await _page("chapters"): return false
	if not _check(atlas.visible and atlas.stage==5 and focus.has_focus() and places.is_empty(),"фоновый итог сохраняет выбор"): return false
	var point: Vector2=atlas.get_node("Go").get_global_rect().get_center()
	if not _tap_world("Go"): return false
	for down in [true,false]:
		var click := InputEventMouseButton.new()
		click.position=point
		click.pressed=down
		click.button_index=MOUSE_BUTTON_LEFT
		click.double_click=down
		root.push_input(click,true)
	if not _arrived(5): return false
	if not _press("Party") or not _press("Front3") or not await _page("chapters"): return false
	if not _press("Close"): return false
	if not _check(screen.selected==5 and screen.view.line[0]==3 and screen.labels.get_node("Party").has_focus(),"перестроение и возврат к прежней главе"): return false
	if not _open_world(): return false
	if not _check(atlas.stage==5 and screen._line_for(5).size()==1,"состав ранней главы"): return false
	_key(KEY_HOME)
	if not _check(atlas.stage==200 and screen._line_for(200).size()==3,"состав текущей главы"): return false
	_key(KEY_ESCAPE)
	return await _page("home") and _check(screen.selected==5 and requests==["home"],"возврат во двор без смены этапа")

func _route() -> bool:
	for n in range(10,201,10):
		if not _press("Action") or not await _page("chapters"): return false
		if not _check(screen.view.goal==n,"подход к рубежу %d"%n): return false
		if not _open_world(): return false
		if not _geometry(): return false
		if not _check(atlas.stage==n,"цель на рубеже"): return false
		if not _tap_world("Go") or not _arrived(n): return false
		if not await _train(0,n/10) or not await _train(1,n/10): return false
		if not await _fight() or not _check(screen.view.cleared==n,"рубеж %d"%n): return false
		if n%40!=0: continue
		if not await _boundary(n): return false
		if n==200: break
		if not _check(screen.view.goal==n+1,"смена главы"): return false
		if n in [120,160]:
			if not _press("Party") or not _press("Pick2" if n==120 else "Pick3") or not await _page("chapters"): return false
			if n==120:
				if not _press("Front2") or not await _page("chapters"): return false
			if not _press("Close"): return false
		if not _open_world(): return false
		if not _check(atlas.stage==n+1 and screen.board.visible==false,"начало главы"): return false
		_key(KEY_LEFT)
		if not _check(atlas.stage==n,"последний этап предыдущей главы"): return false
		_key(KEY_HOME)
		_key(KEY_ENTER)
		if not _arrived(n+1): return false
	return _check(screen.view.cleared==200 and screen.view.chapter==5,"последний этап")

func _boundary(n: int) -> bool:
	if not _open_world(): return false
	if not _check(screen.view.goal==0 and atlas.stage==n,"завершённая глава"): return false
	if n==200:
		_key(KEY_RIGHT)
		return _tap_world("Go") and _arrived(n)
	_pin(n/40)
	if not _check(atlas.visible and atlas.stage==n+1 and requests.is_empty() and game.pending=="","на границе нужен явный вход"): return false
	return _tap_world("Go") and await _page("chapters") and _check(not atlas.visible and screen.board.visible and screen.selected==n+1,"смена главы")
