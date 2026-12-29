extends SceneTree

# Только свежая тестовая папка с собственной меткой.
const WINDOWS := [Vector2i(740,720),Vector2i(1280,720),Vector2i(1440,900),Vector2i(1920,1080)]
var original: Vector2i
var aspect: int
var mode: int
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
	# Ввод в физических координатах окна с обратным преобразованием в Godot.
	event.position=root.get_final_transform()*pt
	root.push_input(event,false)

func _click(b: Button) -> bool:
	if not _check(b!=null and b.is_visible_in_tree() and not b.disabled,"кнопка недоступна"): return false
	var p := b.get_global_rect().get_center()
	_mouse(p,true)
	_mouse(p,false)
	return true

func _press(id: String) -> bool:
	var parent: Control=screen.modal.sheet if screen.modal.visible else screen.labels
	return _click(parent.get_node_or_null(NodePath(id)))

func _fits(parent: Control) -> bool:
	for item in parent.get_children():
		if not item is Control or not item.is_visible_in_tree(): continue
		var place := "%s %s %s"%[parent.name,item.name,root.size]
		if item is Label:
			if not _check(item.get_visible_line_count()==item.get_line_count(),"не все строки %s · %s %s · %d/%d"%[place,item.position,item.size,item.get_visible_line_count(),item.get_line_count()]): return false
			if item.autowrap_mode!=TextServer.AUTOWRAP_OFF: continue
		elif not item is Button: continue
		var width: float=item.get_theme_font("font").get_string_size(item.text,HORIZONTAL_ALIGNMENT_LEFT,-1,item.get_theme_font_size("font_size")).x
		if not _check(width<=item.size.x,"ширина "+place): return false
	return true

func _box() -> bool:
	var transform := root.get_final_transform()
	var used: Array[Rect2]=[]
	for button: Button in screen._controls:
		if not button.is_visible_in_tree(): continue
		var box: Rect2=button.get_global_rect()
		if not _check(screen.get_global_rect().encloses(box),"граница "+button.name): return false
		if button.get_parent()==screen.field.layer:
			if not _check(screen.field.get_global_rect().encloses(box),"граница карты"): return false
		if not _check((transform*box).size.x>=39.9 and (transform*box).size.y>=39.9,"размер "+button.name): return false
		for other in used:
			if not _check(not box.intersects(other),"пересечение "+button.name): return false
		used.append(box)
	return _fits(screen.labels)

func _resize_window(dims: Vector2i,zoom := 1.0) -> bool:
	root.size=dims
	root.content_scale_factor=zoom
	await process_frame
	await process_frame
	var physical: Rect2=root.get_final_transform()*screen.get_global_rect()
	if not _check(root.size==dims and physical.size.distance_to(Vector2(dims))<3.0,"размер окна "+str(dims)): return false
	if not _check(screen.size.x>=739.9 and screen.size.y>=575.9,"размер полотна"): return false
	if dims.x==740:
		if not _check(screen._compact and screen.size.is_equal_approx(Vector2(740,720)),"узкое окно"): return false
	if not _check(is_equal_approx(root.content_scale_factor,zoom),"настройка масштаба"): return false
	return _box()

func _restored() -> bool:
	return _check(root.content_scale_size==original and root.content_scale_aspect==aspect and root.content_scale_mode==mode,"масштаб соседнего экрана")

func _gear_geometry(dims: Vector2i,zoom: float) -> bool:
	# В обоих окнах высотой 720 снаряжение занимает весь экран на своём холсте.
	var gear=game.get_node("Gear")
	var narrow := dims.x==740
	var window := Rect2(Vector2.ZERO,Vector2(dims))
	var transform := root.get_final_transform()
	if not _check(root.size==dims and root.content_scale_size==dims and root.content_scale_factor==zoom
			and root.content_scale_aspect==aspect and root.content_scale_mode==mode
			and gear._layout.saved==original,"режим и исходный холст снаряжения"): return false
	var area: Rect2=transform*gear.get_global_rect()
	var board: Rect2=transform*gear._board.get_global_rect()
	var design := Vector2(820,770) if narrow else Vector2(1280,720)
	if not _check(gear._board.is_visible_in_tree() and gear._board.narrow==narrow
			and gear._board.text_scale==zoom and area.is_equal_approx(window)
			and board.get_center().distance_to(window.get_center())<1.0
			and board.size.distance_to(design*(dims.x/design.x))<1.0,"раскладка снаряжения в окне"): return false
	if not _check(gear._slots.size()==16 and gear._slots.all(func(slot): return not slot.disabled)
			and not gear._back.disabled,"доступны 16 мест и выход"): return false
	var common: Array=gear._slots+[gear._back,gear._fit_menu]
	if narrow:
		common.append_array([gear._inventory_tab,gear._compare_tab])
		if not _gear_controls(board,common+[gear._equip]): return false
		if not _check(not gear._filter.visible and not gear._sort.visible,"сравнение открыто без фильтров"): return false
		if not _click(gear._inventory_tab) or not _gear_controls(board,common+[gear._filter,gear._sort]): return false
		if not _check(not gear._equip.visible,"инвентарь без кнопки надевания"): return false
		if not _click(gear._compare_tab): return false
		return _check(gear._equip.is_visible_in_tree() and not gear._filter.visible and not gear._sort.visible,
				"возврат к сравнению")
	return _gear_controls(board,common+[gear._equip,gear._filter,gear._sort])

func _gear_controls(board: Rect2,controls: Array) -> bool:
	var transform := root.get_final_transform()
	var used: Array[Rect2]=[]
	for control in controls:
		var rect: Rect2=transform*control.get_global_rect()
		if not _check(control.is_visible_in_tree() and rect.has_area() and board.encloses(rect),"границы снаряжения "+control.name): return false
		for other in used:
			if not _check(not rect.intersects(other),"перекрытие в снаряжении "+control.name): return false
		used.append(rect)
	return true

func _progress_geometry(panel: Control,dims: Vector2i,zoom: float) -> bool:
	var progress=game.get_node("Progress")
	var window := Rect2(Vector2.ZERO,Vector2(dims))
	var transform := root.get_final_transform()
	if not _check(root.size==dims and root.content_scale_size==dims and root.content_scale_factor==zoom
			and root.content_scale_aspect==aspect and root.content_scale_mode==mode
			and progress._saved_canvas==original,"режим и исходный холст развития"): return false
	if not _check(panel.is_visible_in_tree() and (transform*panel.get_global_rect()).is_equal_approx(window)
			and (transform*progress.get_global_rect()).is_equal_approx(window),"развитие должно заполнять окно"): return false
	var focus := root.gui_get_focus_owner()
	if not _check(focus!=null and panel.is_ancestor_of(focus),"фокус внутри развития"): return false
	var used: Array[Rect2]=[]
	for button in panel.get_children():
		if not button is Button or not button.is_visible_in_tree(): continue
		var rect: Rect2=transform*button.get_global_rect()
		if not _check(window.encloses(rect.grow(4)) and rect.size.x>=39.9 and rect.size.y>=39.9,
				"границы кнопки и фокуса развития "+button.name): return false
		for other in used:
			if not _check(not rect.grow(7.9).intersects(other),"перекрытие в развитии "+button.name): return false
		used.append(rect)
	return true

func _development(dims: Vector2i,zoom: float) -> bool:
	var progress=game.get_node("Progress")
	var lesson=progress._lesson
	if not _progress_geometry(lesson,dims,zoom) or not _click(lesson._other): return false
	await process_frame
	if not _progress_geometry(progress.get_node("Page"),dims,zoom): return false
	var hero=progress.get_node("%HeroName")
	if not _check(hero.text=="Ш".repeat(36) and hero.tooltip_text==hero.text
			and hero.mouse_filter!=Control.MOUSE_FILTER_IGNORE,"имя в личном листе"): return false
	_key(KEY_ESCAPE)
	await process_frame
	if not _check(lesson._other.has_focus(),"возврат к кнопке героя"): return false
	# Обзор и тренировка подстраивают холст. Полный список по-прежнему использует исходный.
	if not _click(lesson._all): return false
	await process_frame
	if not _restored() or not _check(progress._skills.is_visible_in_tree() and root.content_scale_factor==zoom
			and root.size==dims and progress._window==null,"исходный холст списка умений"): return false
	_key(KEY_ESCAPE)
	await process_frame
	if not _progress_geometry(lesson,dims,zoom) or not _check(lesson._all.has_focus(),"возврат ко всем умениям"): return false
	if dims.x!=740: return _click(lesson._back)
	_key(KEY_ESCAPE)
	return true

func _preparation(branch: String) -> bool:
	var dims := root.size
	var canvas := root.content_scale_size
	var zoom := root.content_scale_factor
	var transform := root.get_final_transform()
	var area: Rect2=screen.get_global_rect()
	var compact: bool=screen._compact
	var state: Dictionary=game.snapshot.duplicate(true)
	var receipt: Dictionary=screen.receipt.duplicate(true)
	var stage := [screen.chapter,screen.selected,screen.target,screen.view.line.duplicate()]
	if not _press(branch) or not await _page("gear" if branch=="Gear" else "progress"): return false
	if branch=="Gear":
		if not _gear_geometry(dims,zoom) or not _click(game.get_node("Gear")._back): return false
	elif not await _development(dims,zoom):
		return false
	if not await _page("chapters"): return false
	if branch=="Skills" and not _check(game.get_node("Progress")._window==null,"развитие должно отпустить холст"): return false
	if not _check(root.size==dims and root.content_scale_size==canvas and root.content_scale_factor==zoom
			and root.content_scale_aspect==aspect and root.content_scale_mode==mode
			and root.get_final_transform()==transform and screen.get_global_rect()==area
			and screen._previous_size==original and screen._compact==compact,"восстановление размеров главы после "+branch): return false
	return _check(not game._return_chapters and game.snapshot==state and screen.receipt==receipt and not screen._watching
			and stage==[screen.chapter,screen.selected,screen.target,screen.view.line]
			and screen.labels.get_node("Action").has_focus(),"возврат к этапу и строю после "+branch)

func _name_fits(sheet: Control,id: int) -> bool:
	var label := sheet.get_node("Person%d/FullName"%id) as Label
	var hero: Dictionary=screen.home.heroes.filter(func(h): return int(h.id)==id).front()
	if not _check(label.text==hero.name and not label.clip_text,"полное имя"): return false
	return _check(label.get_line_count()==label.get_visible_line_count() and
			label.get_parent().get_global_rect().grow(1).encloses(label.get_global_rect()),"перенос длинного имени")

func _windows() -> bool:
	for dims: Vector2i in WINDOWS:
		for zoom: float in [1.0,1.10,1.25]:
			if not await _resize_window(dims,zoom): return false
			if not _press("Lessons"): return false
			await process_frame
			await process_frame
			var dialog=screen.modal
			if not _check(dialog.visible and dialog.get_global_rect().encloses(dialog.sheet.get_global_rect()),"целое окно обучения"): return false
			if not _check((root.get_final_transform()*dialog.x_button.get_global_rect()).size.x>=40,"размер крестика"): return false
			if not _name_fits(dialog.sheet,1) or not _fits(dialog.sheet): return false
			if not _press("Close") or not _check(not dialog.visible,"закрытие после изменения масштаба"): return false
		if not await _resize_window(dims) or not _dialogs(): return false
		if not await _sections(): return false
		if dims==WINDOWS[1]:
			if not await _resize_window(dims,1.25) or not await _sections(): return false
	if not _press("Lessons"): return false
	var focused := root.gui_get_focus_owner()
	if not await _resize_window(WINDOWS[0]): return false
	if not _check(screen.modal.visible and root.gui_get_focus_owner()==focused,"окно и фокус при изменении размера"): return false
	_key(KEY_ESCAPE)
	return _check(root.gui_get_focus_owner()==screen.labels.get_node("Lessons"),"возврат фокуса после изменения размера")

func _enter_stage() -> bool:
	if not _check(screen.world.is_visible_in_tree() and not screen.board.visible,"перед входом в главу нужна карта мира"): return false
	if not _click(screen.world.get_node("Go")): return false
	return _check(screen.board.is_visible_in_tree() and not screen.world.visible,"переход с карты на этап")


func _yard_from_stage() -> bool:
	if not _press("Back") or not _check(screen.world.is_visible_in_tree(),"возврат к карте"): return false
	return _click(screen.world.get_node("Back")) and await _page("home")


func _chapter_first(number: int) -> bool:
	if not _press("Back") or not _check(screen.world.visible,"выбор главы через карту"): return false
	_key(KEY_HOME)
	for i in int(screen.view.chapter)-number: _key(KEY_LEFT)
	if not _enter_stage() or not _check(screen.chapter==number,"открыта нужная глава"): return false
	return _press("Section0") and _click(screen.field.layer.get_child(0))


func _advance() -> bool:
	if not _press("NextChapter") or not _check(screen.world.is_visible_in_tree() and game.pending=="","смена главы только с карты"): return false
	return _click(screen.world.get_node("Go")) and await _page("chapters") and _check(screen.board.visible,"путь новой главы")


func _sections() -> bool:
	if not _check(not screen.labels.has_node("NextChapter"),"у этапа нет перехода к закрытой главе"): return false
	# Обмеряем все панорамы только на копии с пройденной главой.
	var original_view: Dictionary=screen.view
	var completed := original_view.duplicate()
	completed.cleared=40
	completed.goal=0
	screen.present(completed,screen.home)
	for j in 4:
		if not _press("Section%d"%j): return false
		await process_frame
		if not _check(screen.field.land.place==j and screen.chapter==1,"участок первой главы"): return false
		if not _box(): return false
		if not _click(screen.field.layer.get_child(9)): return false
		await process_frame
		if not _check(screen.selected==j*10+10 and screen.labels.has_node("NextChapter")==(j==3),
				"переход к следующей главе только на последнем этапе") or not _box(): return false
	screen.present(original_view,screen.home)
	return _check(screen.selected==1 and screen.view.cleared==0,"возврат к данным кампании")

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

# Отдельная запись для одновременных событий. Используем размеры поля,
# шрифт и актёров настоящего просмотра, не меняя сохранённый результат.
func _sample(large: bool) -> Dictionary:
	var hp := 4000000000 if large else 100
	var shield := 1200000000 if large else 0
	var row := {"stage":161,"ticks":200,"heroes":[],"targets":[],"events":[]}
	for i in 3:
		row.heroes.append({"hero_id":str(i+1),"actor_id":[0,101,102][i],"hp":hp,"max_hp":hp,"shield":shield,
			"equipment":{"wide":false,"chest":false,"gloves":false,"boots":false,"shapes":{}}})
	for id in [1,2]:
		row.targets.append({"id":id,"hp":hp,"max_hp":hp,"shield":shield})
	for id in ([0,101,102,1,2] if large else [102]):
		row.events.append({"kind":"contact","tick":150,"actor_id":1 if id>2 or id==0 else 0,
			"victim_id":id,"hp":hp-(1234567890 if large else 17)})
	if large:
		row.events.append({"kind":"contact","tick":160,"actor_id":0,"victim_id":101,"hp":hp})
	return row

func _clearance(field,labels: Array) -> bool:
	var font: Font=field.get_theme_font("font","Button")
	var safe := Rect2(2,44,field.size.x-4,field.size.y-46)
	var used: Array[Rect2]=[]
	for actor in field.actors.values(): used.append(field._bar(actor).grow(2))
	var where := "%s, кадр %d"%[root.size,field.frame]
	for label in labels:
		# Восстанавливаем границы глифов от базовой линии вывода, независимо от раскладки.
		var width := font.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.points).x
		var top: Vector2=label.at-Vector2(0,font.get_ascent(label.points))
		var ink := Rect2(top,Vector2(width,font.get_height(label.points))).grow(label.outline)
		if not _check(safe.encloses(ink),"граница текста %s %s %s"%[where,label.id,ink]): return false
		for rect in used:
			if not _check(not ink.intersects(rect),"перекрытие %s %s %s %s"%[where,label.id,ink,rect]): return false
		used.append(ink)
	return true

func _continuous(previous: Vector2,current: Vector2,where: String) -> bool:
	var step := current-previous
	return _check(step.x==0 and step.y>=-1 and step.y<=0,"скачок %s %s → %s"%[where,previous,current])

func _fits_numbers(field,large: bool,previous: Dictionary) -> bool:
	var labels: Array=field._captions(field.get_theme_font("font","Button"))
	if not _clearance(field,labels): return false
	var where := "%s, кадр %d"%[root.size,field.frame]
	for label in labels:
		if not label.text.begins_with("-") and not label.text.begins_with("+"): continue
		var key := "%d %s"%[label.id,label.text]
		if previous.has(key) and not _continuous(previous[key],label.at,where): return false
		previous[key]=label.at
	if large:
		var healing: bool=field.frame>=160 and field.frame<185
		var damage := 0 if field.frame>=175 else (4 if healing else 5)
		return _check(labels.size()==5+damage+int(healing) and
			labels.filter(func(l): return l.text=="-1234567890").size()==damage and
			labels.any(func(l): return l.id==101 and l.text=="+1234567890")==healing,"соседние события "+where)
	return _check(labels.size()==6 and labels.any(func(l): return l.id==101 and l.text=="100") and
		labels.any(func(l): return l.id==102 and l.text=="-17"),"здоровье второго и удар по третьему "+where)

func _trajectories(field) -> bool:
	var row := _sample(false)
	for actor in row.heroes:
		actor.hp=1250
		actor.max_hp=1250
	row.events[0].hp=1233
	row.events.append({"kind":"contact","tick":162,"actor_id":1,"victim_id":0,"hp":1232})
	var item: Dictionary=screen.view.entries[160]
	for dims in [Vector2i(925,720),WINDOWS[0],Vector2i(1024,720),WINDOWS[1]]:
		if not await _resize_window(dims,1.25 if dims.x==925 else 1.0): return false
		field.play(row,item)
		field.paused=true
		var history := {}
		for tick in range(149,188):
			var points := _hit_points(field,tick)
			history[tick]=points
			for value in ["-17","-18"]:
				var age: int=tick-(150 if value=="-17" else 162)
				if not _check(points.has(value)==(age>=0 and age<25),"срок показа "+value): return false
				if age<=0 or age>=25: continue
				if not _continuous(history[tick-1][value],points[value],"%s %s"%[dims,tick]): return false
		for tick in [173,150,180,161,162,149,187]:
			if not _check(_hit_points(field,tick)==history[tick],"перемотка на кадр %d"%tick): return false
		field.play(row,item)
		field.paused=true
		if not _check(_hit_points(field,162)==history[162],"повтор записи с пропуском кадров"): return false
	return true

func _hit_points(field,tick: int) -> Dictionary:
	field.frame=tick
	field._simulate()
	var result := {}
	var labels: Array=field._captions(field.get_theme_font("font","Button"))
	if not _clearance(field,labels): return result
	for label in labels:
		if label.text.begins_with("-"): result[label.text]=label.at
	return result

func _numbers() -> bool:
	var field=screen.field
	var original_row: Dictionary=field.replay
	if not await _trajectories(field): return false
	for large in [false,true]:
		field.play(_sample(large),screen.view.entries[160])
		field.paused=true
		for dims in [Vector2i(1024,720),WINDOWS[0],WINDOWS[1],Vector2i(925,720),WINDOWS[2],WINDOWS[3]]:
			# 925 при 125% даёт самое тесное полотно 740 × 576.
			if not await _resize_window(dims,1.25 if dims.x==925 else 1.0): return false
			var previous := {}
			for tick in range(150,186 if large else 175):
				field.frame=tick
				field._simulate()
				if not _fits_numbers(field,large,previous): return false
				if dims.x==1024: await process_frame
			await process_frame
	field.play(original_row,screen.view.entries[int(original_row.stage)-1])
	field.paused=true
	return true

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size() in [1,2],"аргументы"): return
	var dir := args[0].simplify_path()
	if not _check(dir.is_absolute_path() and dir.get_file().begins_with("gl-studio-") and FileAccess.file_exists(dir.path_join(".gl-test")) and not DirAccess.dir_exists_absolute(dir.path_join("r02-studio-v4")),"изоляция"): return
	root.size=WINDOWS[1]
	original=root.content_scale_size
	aspect=root.content_scale_aspect
	mode=root.content_scale_mode
	var scene=load("res://studio/main.tscn")
	if not _check(scene!=null,"загрузка"): return
	game=scene.instantiate()
	game.studio_root=dir.path_join("r02-studio-v4")
	game.muted=true
	root.add_child(game)
	if not await _page("home"): return
	game._send({"op":"saves"})
	if not await _page("saves"): return
	game._send({"op":"create","guild":"Гильдия","founder":"Ш".repeat(36)})
	if not await _page("home"): return
	if not _click(game.get_node("Home")._buttons.chapters): return
	if not await _page("chapters"): return
	screen=game.get_node("Chapters")
	if not _enter_stage(): return
	if screen.view.copy:
		if not _press("Action") or not await _page("saves"): return
		var saves=game.get_node("Saves")
		if not _check(root.content_scale_size==original and saves._aspect==aspect and root.content_scale_mode==mode
				and root.content_scale_aspect==Window.CONTENT_SCALE_ASPECT_EXPAND,
				"предпросмотр получает исходный холст и расширяет его до размеров окна"): return
		if not _click(saves._confirm) or not await _page("chapters"): return
		if not _check(root.content_scale_aspect==aspect,"предпросмотр возвращает прежний режим окна"): return
	if screen.world.visible and not _enter_stage(): return
	if not _check(not screen.view.copy and screen.view.goal==1,"начало"): return
	screen.field.land.draw.connect(func(): drawn[screen.field.land.place]=true)
	if not await _windows(): return
	if not _check(drawn.size()==4 and drawn.keys().all(func(i): return i in range(4)),"четыре панорамы на подготовленных данных"): return
	if not await _first_fights(): return
	if not await _to_gate(10): return
	if not _click(screen.field.layer.get_child(0)) or not _check(screen.selected==1,"нажатие этапа"): return
	for i in 6: _key(KEY_TAB)
	if not await _resize_window(WINDOWS[1]): return
	if not _check(root.gui_get_focus_owner()==screen.field.layer.get_child(6) and screen.selected==1,"фокус этапа"): return
	_key(KEY_RIGHT)
	if not _check(screen.selected==8,"следующий этап от фокуса"): return
	if not _press("Target") or not _check(screen.view.goal==10 and screen.selected==10,"первая остановка"): return
	if not _deploy() or not await _page("chapters"): return
	if not _check(screen._watching and screen.receipt.last.status=="timeout","время"): return
	if not _press("Pause"): return
	if not _check(screen.field.paused,"пауза"): return
	if not _check(screen.field.speed==1.0,"обычная скорость при входе"): return
	if not _press("Speed") or not _check(screen.field.speed==2.0,"двойная скорость"): return
	if not _press("Speed") or not _check(screen.field.speed==4.0,"четырёхкратная скорость"): return
	if not await _numbers(): return
	screen.field.frame=97
	screen.field._simulate()
	var unit=screen.field.actors[0].unit
	for dims in WINDOWS:
		if not await _resize_window(dims,1.25): return
		if not _check(screen.field.paused and screen.field.frame==97 and screen.field.speed==4 and screen.field.actors[0].unit==unit,"сохранение кадра и паузы"): return
	if not await _resize_window(WINDOWS[0]): return
	for t in [4,16,19,64,200,600]:
		screen.field.frame=t
		screen.field._simulate()
		if t==4 and not _check(screen.field.actors[0].pose=="windup","замах"): return
		if t==16 and not _check(screen.field.actors[1].flash>0,"контакт"): return
		if t==600 and not _check(screen.field.actors[1].hp==screen.receipt.last.rest,"остаток здоровья"): return
		await process_frame
	if not _finish_view() or not _return_without_fight(): return
	if not _press("Lessons") or not _press("Train0") or not await _page("chapters"): return
	if not _check(screen.modal.visible and screen.view.lessons[0]==1,"обучение"): return
	if not _press("Close") or not await _earn(5): return
	if not _press("Target") or not _deploy() or not await _page("chapters"): return
	if not _check(screen.view.goal==11 and screen._watching,"продолжение"): return
	if not _finish_view(): return
	for dims in [WINDOWS[1],WINDOWS[0]]:
		for zoom in [1.25,1.0]:
			if not await _resize_window(dims,zoom) or not await _preparation("Gear"): return
			if not await _preparation("Skills"): return
	if args.size()==2 and args[1]=="all":
		if not await _journey(): return
	if not await _yard_from_stage(): return
	var frame := original.max(Vector2i((Vector2(1280,720)*root.content_scale_factor).round()))
	if not _check(root.content_scale_size==frame and root.content_scale_mode==mode and
			root.content_scale_aspect==Window.CONTENT_SCALE_ASPECT_EXPAND,"двор восстановил свой кадр"): return
	if not _click(game.get_node("Home")._buttons.chapters) or not await _page("chapters") or not _enter_stage(): return
	if not _press("Lessons"): return
	root.remove_child(game)
	game.free()
	if not _restored() or not _check(true,"конец"): return
	print("GL_CHAPTERS_OK")
	quit()

# Два стенда используют разные способы ввода координат одного и того же окна.
static func deploy(test,click: Callable) -> bool:
	var page=test.screen
	var stage: int=page.selected
	var key: String=page.view.key
	if not test._press("Action"): return false
	if not test._check(page.lineup.is_visible_in_tree() and not page.lineup._farm
			and page.lineup._first==(stage>page.cleared) and page.selected==stage
			and page.view.key==key and not page._watching and test.game.pending.is_empty(),
			"подготовка выбранного боя без приказа"): return false
	return click.call(page.lineup.start) and test._check(not page.lineup.visible,"подтверждение боя")

func _deploy() -> bool:
	return deploy(self,_click)

static func finish_view(test) -> bool:
	var page=test.screen
	if not test._check(page._watching,"ожидается показ боя"): return false
	page.field.frame=page.receipt.last.ticks+25
	page.field._simulate()
	return test._press("Done") and test._check(not page._watching and page.board.visible,"возврат на путь")

func _finish_view() -> bool:
	return finish_view(self)

func _return_without_fight() -> bool:
	var state: Dictionary=game.snapshot.duplicate(true)
	var result: Dictionary=screen.receipt.duplicate(true)
	var stage: int=screen.selected
	if not _press("Back") or not _enter_stage(): return false
	return _check(not screen._watching and not screen.lineup.visible and screen.selected==stage
			and game.pending.is_empty() and game.snapshot==state and screen.receipt==result,
			"смена экрана не должна запускать бой или повторять выдачу")

func _first_fights() -> bool:
	var orders := []
	var track := func(command): orders.append(command.order)
	screen.requested.connect(track)
	for n in [1,2]:
		if not _check(screen.selected==n and screen.labels.get_node("Action").text=="В бой"
				and not screen.labels.has_node("Farm"),"один вход в подготовку первого боя"): return false
		if not _deploy() or not await _page("chapters"): return false
		var expected := {"kind":"deploy","stage":n,"slots":[1,0,0,0,0],"confirmed":false}
		if not _check(screen._watching and screen.receipt.wins==1 and screen.cleared==n and screen.target==n+1
				and orders.size()==n and orders.back()==expected,"один приказ и одна победа"): return false
		if not _press("Pause"): return false
		_key(KEY_ESCAPE)
		screen._pick(n+1)
		if not _check(screen._watching and screen.field.paused and screen.labels.get_node("Done").disabled
				and screen.labels.get_node("Back").disabled,"первый показ победы нельзя пропустить"): return false
		if not _press("Pause") or not _press("Speed"): return false
		if not _check(not screen.field.paused,"показ продолжается"): return false
		if not _press("Speed") or not _press("Speed"): return false
		var state: Dictionary=game.snapshot.duplicate(true)
		if not _finish_view(): return false
		for i in 2: _key(KEY_ENTER)
		if not _check(not screen._watching and not screen.lineup.visible and screen.selected==n+1 and orders.size()==n
				and game.pending=="" and game.snapshot==state,"возврат и повторный Enter не начинают следующий бой"): return false
		if not _return_without_fight() or not _check(orders.size()==n,"возврат без приказа"): return false
	screen.requested.disconnect(track)
	return true

static func to_gate(test,n: int) -> bool:
	var page=test.screen
	for stage in range(int(page.view.goal),n):
		if not test._check(page.selected==stage and page.view.goal==stage,"по одному открытому этапу"): return false
		if not test._deploy() or not await test._page("chapters"): return false
		if not test._check(page.receipt.first and page.receipt.wins==1 and page.receipt.last.stage==stage
				and page.view.goal==stage+1,"один бой до рубежа"): return false
		if not test._finish_view(): return false
	return test._check(page.selected==n and page.view.goal==n,"доступен рубеж %d"%n)

func _to_gate(n: int) -> bool:
	return await to_gate(self,n)

func _earn(count: int) -> bool:
	var goal: int=screen.view.goal
	var stage: int=screen.cleared
	screen._pick(stage)
	if not _check(screen.selected==stage and screen.labels.get_node("Action").text=="В бой","выбор для повтора"): return false
	for i in count:
		if not _deploy() or not await _page("chapters"): return false
		if not _check(screen._watching and not screen.receipt.first and screen.receipt.wins==1
				and screen.receipt.last.stage==stage and screen.view.goal==goal,"одиночный повтор без продвижения"): return false
		if not _finish_view(): return false
	return true

func _train(index: int, level: int) -> bool:
	for attempt in 8:
		if int(screen.view.lessons[index])>=level: return true
		if not screen.modal.visible and not _press("Lessons"): return false
		if int(screen.view.gold)<int(screen.view.prices[index]):
			if not _press("Close") or not await _earn(5): return false
		elif not _press("Train%d"%index) or not await _page("chapters"): return false
	return _check(false,"нет оплаты обучения")

func _fight() -> bool:
	if screen.modal.visible and not _press("Close"): return false
	if not _press("Target") or not _deploy() or not await _page("chapters"): return false
	if not _check(screen._watching,"показ боя"): return false
	screen.field.frame=92.0
	screen.field._simulate()
	await process_frame
	return _finish_view()

func _short_lineup(ids: Array) -> bool:
	if not _press("Action"): return false
	await process_frame
	await process_frame
	var lineup=screen.lineup
	if not _check(lineup.visible and lineup._limit==ids.size() and game.pending.is_empty(),
			"подготовка сокращённого состава"): return false
	var slots := [ids[0],0,ids[1] if ids.size()>1 else 0,0,0]
	for i in slots.size():
		var place=lineup._places[i]
		if not _check(place.is_visible_in_tree() and place.identity==slots[i]
				and place.accessibility_name.begins_with("Передний ряд" if i<2 else "Задний ряд"),
				"показан порядок мест в строю"): return false
	for id in ids:
		var card=lineup._cards[id]
		if not _check(card.is_visible_in_tree() and card.heading.text==lineup._heroes[id].name
				and card.heading.get_line_count()==card.heading.get_visible_line_count(),"полное имя в списке"): return false
	return _click(lineup.start) and await _page("chapters") and _check(screen._watching,"показ боя сокращённого состава")

func _shorter_party() -> bool:
	for front in [2,3]:
		if screen.view.line[0]!=front:
			if not _press("Party") or not _press("Front%d"%front) or not await _page("chapters"): return false
			if not _press("Close"): return false
		if not _chapter_first(4) or not await _short_lineup([front,1]): return false
		var heroes: Array=screen.receipt.last.heroes.map(func(h): return int(h.hero_id))
		if not _check(heroes==[front,1] and screen.view.line.size()==3,"исполнен показанный состав"): return false
		if not _check(screen.chapter==4 and screen.field.land.place==12 and screen.labels.get_node("Region").text.begins_with("IV "),"глава боя"): return false
		if not _finish_view() or not _press("Target") or not _enter_stage(): return false
		if not _check(screen.chapter==5 and screen.selected==161 and not screen._watching,"возврат через карту без показа другой главы"): return false
	return true

func _journey() -> bool:
	for n in range(20,201,10):
		if not _check(screen.view.goal==n-9,"доступ в десятку"): return false
		if n in [130,170]:
			if not await _resize_window(WINDOWS[0]): return false
			if not _box() or not _press("Party"): return false
			if not _press("Pick2" if n==130 else "Pick3") or not await _page("chapters"): return false
			if not _check(screen.modal.visible and screen.view.line.size()==screen.view.capacity,"набор"): return false
			for dims in WINDOWS.slice(0,2):
				if not await _resize_window(dims) or not _name_fits(screen.modal.sheet,1) or not _fits(screen.modal.sheet): return false
			if not await _resize_window(WINDOWS[0]): return false
			for member in screen.field.pieces.get_children():
				if not _check(member.position.x>=23.9,"край карты"): return false
			if n==130:
				if not _press("Front2") or not await _page("chapters"): return false
				if not _check(screen.view.line[0]==2,"порядок"): return false
			if not _press("Close"): return false
			if not _chapter_first(1) or not await _short_lineup([1]): return false
			if not _check(screen.receipt.last.heroes.size()==1 and screen.view.line.size()==screen.view.capacity,"возврат состава"): return false
			if not _finish_view() or not _press("Target") or not _enter_stage(): return false
			if n==170 and not await _shorter_party(): return false
		if not await _to_gate(n): return false
		if not await _train(0,n/10): return false
		# На 20 хватает двух уроков атаки. На 80 сравниваем одного героя до и после защиты.
		var attack: int=screen.view.attack
		var health: int=screen.view.health
		if n==80:
			if not await _fight(): return false
			if not _check(screen.receipt.last.status=="fallen" and screen.receipt.last.hit.hp==0 and screen.view.goal==80,"поражение без усиления защиты"): return false
		if n not in [20,60,70] and not await _train(1,n/10): return false
		if n==80 and not _check(screen.view.attack==attack and screen.view.health>health,"защита без усиления атаки"): return false
		if not await _fight(): return false
		if not _check(screen.receipt.last.status=="win" and screen.view.cleared==n,"победа %d"%n): return false
		if n==160:
			var gain := "+%d зол."%screen.receipt.gold
			if not _check(gain in screen._notice.text and not "%s" in screen._notice.text,"первый приз в конце IV главы"): return false
		if n%40==0:
			if not _check(screen.view.goal==0,"конец главы"): return false
			if n!=200:
				if not await _advance(): return false
				if not _check(screen.view.goal==n+1,"смена главы"): return false
	return _check(screen.view.cleared==200 and screen.view.chapter==5,"последний этап")
