extends SceneTree

# Только свежая тестовая папка с собственной меткой.
var game
var screen
var failed := false
var deadline := 0
var drawn := {}

class Errors extends Logger:
	var failed := false
	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify, error_type, _script_backtraces) -> void:
		if error_type!=ERROR_TYPE_WARNING: failed=true

var errors := Errors.new()

func _initialize() -> void:
	OS.add_logger(errors)
	deadline=Time.get_ticks_msec()+60000
	_run.call_deferred()

func _process(_delta: float) -> bool:
	if not failed and Time.get_ticks_msec()>deadline: return not _check(false,"тайм-аут")
	return false

func _check(ok: bool,step: String) -> bool:
	if ok and not errors.failed: return true
	if not failed:
		failed=true
		push_error("GL_CHAPTERS: "+step)
		quit(1)
	return false

func _page(expected: String) -> bool:
	for i in 650:
		await process_frame
		if errors.failed or not game.last_error.is_empty(): break
		if game.pending=="" and game.page==expected:
			await process_frame
			return _check(true,"экран "+expected)
		OS.delay_msec(2)
	return _check(false,"ожидали "+expected+", получен "+game.page+" "+game.pending)

func _key(k: Key,shift := false) -> void:
	for down in [true,false]:
		var key := InputEventKey.new()
		key.keycode=k
		key.pressed=down
		key.shift_pressed=shift
		root.push_input(key,true)

func _mouse(pt: Vector2,down: bool,canceled := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=down
	event.canceled=canceled
	event.position=pt
	root.push_input(event,true)

func _click(b: Button) -> bool:
	if not _check(b!=null and b.is_visible_in_tree() and not b.disabled,"кнопка недоступна"): return false
	var p := b.get_global_rect().get_center()
	_mouse(p,true)
	_mouse(p,false)
	return true

func _press(id: String) -> bool:
	var parent: Control=screen.modal.sheet if screen.modal.visible else screen.labels
	return _click(parent.get_node_or_null(NodePath(id)))

func _box() -> bool:
	for node in screen.labels.get_children():
		if node is Button:
			if not _check(screen.get_global_rect().encloses(node.get_global_rect()),"граница "+node.name): return false
			var width: float=node.get_theme_font("font").get_string_size(node.text,HORIZONTAL_ALIGNMENT_LEFT,-1,node.get_theme_font_size("font_size")).x
			if not _check(width<=node.size.x-1,"текст "+node.name): return false
	for i in 10:
		var b: Button=screen.field.layer.get_child(i)
		if not _check(screen.field.get_global_rect().grow(15).encloses(b.get_global_rect()),"граница этапа"): return false
	return true

func _dialogs() -> bool:
	if not _press("Lessons"): return false
	var dialog=screen.modal
	if not _check(dialog.visible,"открытие окна"): return false
	var inside: Vector2=dialog.sheet.position+Vector2(12,10)
	var outside := Vector2(18,9)
	_mouse(inside,true)
	_mouse(outside,false)
	if not _check(dialog.visible,"изнутри наружу"): return false
	_mouse(outside,true)
	_mouse(inside,false)
	if not _check(dialog.visible,"снаружи внутрь"): return false
	_mouse(outside,true)
	_mouse(outside,false,true)
	if not _check(dialog.visible,"отмена"): return false
	for index in [3,5]:
		var touch := InputEventScreenTouch.new()
		touch.position=outside
		touch.pressed=index==3
		touch.index=index
		root.push_input(touch,true)
	if not _check(dialog.visible,"другой указатель"): return false
	_mouse(outside,true)
	var drag := InputEventMouseMotion.new()
	drag.button_mask=MOUSE_BUTTON_MASK_LEFT
	drag.position=inside
	root.push_input(drag,true)
	_mouse(outside,false)
	if not _check(dialog.visible,"перетаскивание"): return false
	dialog.x_button.grab_focus()
	_key(KEY_TAB,true)
	if not _check(root.gui_get_focus_owner()==dialog.focusables[-1],"граница Shift+Tab"): return false
	_key(KEY_TAB)
	if not _check(root.gui_get_focus_owner()==dialog.x_button,"граница Tab"): return false
	_key(KEY_ESCAPE)
	if not _check(not dialog.visible and root.gui_get_focus_owner()==screen.labels.get_node("Lessons"),"Esc и фокус"): return false
	if not _press("Lessons") or not _press("Close"): return false
	if not _check(not dialog.visible,"закрытие"): return false
	if not _press("Lessons"): return false
	_mouse(outside,true)
	_mouse(outside,false)
	return _check(not dialog.visible and root.gui_get_focus_owner()==screen.labels.get_node("Lessons"),"подложка и фокус")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size() in [1,2],"аргументы"): return
	var dir := args[0].simplify_path()
	if not _check(dir.is_absolute_path() and dir.get_file().begins_with("gl-studio-") and FileAccess.file_exists(dir.path_join(".gl-test")) and not DirAccess.dir_exists_absolute(dir.path_join("r02-studio-v4")),"изоляция"): return
	var scene=load("res://studio/main.tscn")
	if not _check(scene!=null,"загрузка"): return
	game=scene.instantiate()
	game.studio_root=dir.path_join("r02-studio-v4")
	game.muted=true
	root.add_child(game)
	if not await _page("home"): return
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"create","guild":"Гильдия","founder":"Основатель"})
	if not await _page("home"): return
	if not _click(game.get_node("Home")._buttons.chapters): return
	if not await _page("chapters"): return
	screen=game.get_node("Chapters")
	if screen.view.copy:
		if not _press("Action") or not await _page("saves"): return
		if not _click(game.get_node("Saves")._confirm) or not await _page("chapters"): return
	if not _check(not screen.view.copy and screen.view.goal==1,"начало"): return
	screen.field.land.draw.connect(func(): drawn[screen.field.land.place]=true)
	for width in [1280,740,1280]:
		screen.size=Vector2(width,720)
		await process_frame
		if not _box() or not _dialogs(): return
		for i in 5:
			if not _press("Chapter%d"%(i+1)): return
			for j in 4:
				if not _press("Section%d"%j): return
				await process_frame
				if not _check(screen.field.land.place==i*4+j and screen.selected>=i*40+1,"участок"): return
		if not _press("Target") or not _check(screen.selected==1 and screen.view.cleared==0,"возврат"): return
	if not _check(drawn.size()==20,"показаны все участки"): return
	if not _click(screen.field.layer.get_child(3)) or not _check(screen.selected==4,"нажатие этапа"): return
	_key(KEY_RIGHT)
	if not _check(screen.selected==5,"следующий этап клавишей"): return
	if not _press("Target") or not _press("Action") or not await _page("chapters"): return
	if not _check(screen.view.goal==10 and screen.receipt.wins==9,"первая остановка"): return
	if not _press("Action") or not await _page("chapters"): return
	if not _check(screen._watching and screen.receipt.last.status=="timeout","время"): return
	if not _press("Pause"): return
	if not _check(screen.field.paused,"пауза"): return
	if not _press("Speed") or not _check(screen.field.speed==4.0,"скорость"): return
	for t in [4,16,19,64,200,600]:
		screen.field.frame=t
		screen.field._simulate()
		if t==4 and not _check(screen.field.actors[0].pose=="windup","замах"): return
		if t==16 and not _check(screen.field.actors[1].flash>0,"контакт"): return
		if t==600 and not _check(screen.field.actors[1].hp==screen.receipt.last.rest,"остаток здоровья"): return
		await process_frame
	var balance=screen.view.gold
	if not _press("Done") or not _press("Replay"): return
	if not _check(screen.view.gold==balance and game.pending=="","запись не начисляет деньги"): return
	if not _press("Done") or not _press("Lessons"): return
	if not _press("Train0") or not await _page("chapters"): return
	if not _check(screen.modal.visible and screen.view.lessons[0]==1,"обучение"): return
	if not _press("Earn") or not await _page("chapters"): return
	if not _check(screen.view.goal==10 and screen.receipt.wins==5,"повтор"): return
	if not _press("Target") or not _press("Action") or not await _page("chapters"): return
	if not _check(screen.view.goal==11 and screen._watching,"продолжение"): return
	if not _press("Done"): return
	for branch in ["Gear","Skills"]:
		if not _press(branch) or not await _page("gear" if branch=="Gear" else "progress"): return
		game._leave()
		if not await _page("chapters"): return
	if args.size()==2 and args[1]=="all":
		if not await _journey(): return
	if not _press("Back") or not await _page("home"): return
	if not _check(true,"конец"): return
	print("GL_CHAPTERS_OK")
	quit()

func _train(index: int, level: int) -> bool:
	for attempt in 8:
		if int(screen.view.lessons[index])>=level: return true
		if not screen.modal.visible and not _press("Lessons"): return false
		if int(screen.view.gold)<int(screen.view.prices[index]):
			if not _press("Earn"): return false
		elif not _press("Train%d"%index): return false
		if not await _page("chapters"): return false
	return _check(false,"нет оплаты обучения")

func _fight() -> bool:
	if screen.modal.visible and not _press("Close"): return false
	if not _press("Target") or not _press("Action") or not await _page("chapters"): return false
	if not _check(screen._watching,"открытие записи"): return false
	screen.field.frame=92.0
	screen.field._simulate()
	await process_frame
	if not _press("Done"): return false
	return true

func _journey() -> bool:
	for n in range(20,201,10):
		if not _check(screen.view.goal==n-9,"доступ в десятку"): return false
		if n in [130,170]:
			screen.size=Vector2(740,720)
			await process_frame
			if not _box() or not _press("Party"): return false
			if not _press("Pick2" if n==130 else "Pick3") or not await _page("chapters"): return false
			if not _check(screen.modal.visible and screen.view.line.size()==screen.view.capacity,"набор"): return false
			if n==130:
				if not _press("Front2") or not await _page("chapters"): return false
				if not _check(screen.view.line[0]==2,"порядок"): return false
			if not _press("Close"): return false
			if not _press("Chapter1") or not _press("Action"): return false
			if not _check(screen.modal.visible,"предупреждение о составе"): return false
			if not _press("Go") or not await _page("chapters"): return false
			if not _check(screen.receipt.last.heroes.size()==1 and screen.view.line.size()==screen.view.capacity,"возврат состава"): return false
			if not _press("Target"): return false
		if not _press("Action") or not await _page("chapters"): return false
		if not _check(screen.view.goal==n and screen.receipt.wins==9,"граница автопохода"): return false
		if not await _train(0,n/10): return false
		if n==20:
			if not await _fight(): return false
			if not _check(screen.receipt.last.status=="fallen" and screen.view.goal==20,"выживаемость"): return false
		if not await _train(1,n/10): return false
		if not await _fight(): return false
		if not _check(screen.view.cleared==n,"победа %d"%n): return false
		if n%40==0:
			if not _check(screen.view.goal==0,"конец главы"): return false
			if n!=200:
				if not _press("Action") or not await _page("chapters"): return false
				if not _check(screen.view.goal==n+1,"смена главы"): return false
	return _check(screen.view.cleared==200 and screen.view.chapter==5,"последний этап")
