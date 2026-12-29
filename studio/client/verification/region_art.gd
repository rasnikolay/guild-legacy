extends "res://verification/desktop_entry.gd"

# Автономный просмотр. Без запуска Studio, адаптера и файлов профиля.
const Field := preload("res://studio/chapters/field.gd")
const Study := preload("res://studio/chapters/scenery/study.gd")
const Motion := preload("res://studio/desktop/scenery_parallax.gd")
const Relief := preload("res://studio/chapters/relief.gd")
var _sample: Sample
var _preview := false
var _live := false


class Sample extends Control:
	var field := Field.new()
	var study := Study.new()
	var motion := Motion.new()
	var paused := false
	var current: Relief

	func _ready() -> void:
		add_child(field)
		add_child(study)
		# В позах QA фаза персонажей не должна зависеть от времени снимка.
		field.set_process(false)
		mouse_filter = MOUSE_FILTER_IGNORE
		visibility_changed.connect(_reset)

	func _reset() -> void:
		motion.reset()
		if current: current.look(Vector2.ZERO)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color("091722"))

	func select(chapter: int, section: int, still := false) -> void:
		_reset()
		var gutter := 12 if size.x<1030 else 24
		var panel := 282 if size.x<1030 else 356
		var extent := size-Vector2(3*gutter+panel+36,gutter+209)
		for node: Control in [field,study]:
			node.size = extent
			node.position = ((size-extent)*0.5).floor()
		field.visible = chapter<=5
		study.visible = not field.visible
		if study.visible:
			study.configure(chapter,section,still)
			current = study.relief
		else:
			var index := (chapter-1)*4+section
			var n := index*10+5
			field.chart(index,n-1,n,n,0,[1],still)
			current = field.relief
			var surface := field.land.material as ShaderMaterial
			surface.set_shader_parameter(&"still_band",field.parallax_band())
			motion.fit(field.land,surface,field.land.size,Vector2(8,3))
		paused = false
		seek(0.0)

	func look(unit: Vector2) -> void:
		if not current or current.reduced or not is_visible_in_tree() or paused: return
		if study.visible:
			study.look(unit)
		else:
			motion.point(unit*0.5+Vector2.ONE*0.5)
			motion.advance(1.0)
			current.look(motion.shift)

	func seek(time: float) -> void:
		if study.visible: study.seek(time)
		else: current.seek(time)

	func advance(delta: float) -> void:
		if not current or paused or not is_visible_in_tree(): return
		if study.visible: study.advance(delta)
		else: current.advance(delta)


func _process(delta: float) -> bool:
	if not _preview: return super._process(delta)
	if errors.failed: quit(1)
	if _live and _sample: _sample.advance(delta)
	return false


func _window(height: int, ratio: float) -> void:
	root.size = Vector2i(1710,height)
	root.content_scale_size = Vector2i(roundi(720.0*1710/height),720)
	root.content_scale_factor = ratio
	await process_frame
	await process_frame


func _run() -> void:
	_sample = Sample.new()
	root.add_child(_sample)
	_sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if DisplayServer.get_name()!="headless":
		_preview = true
		await _show_pose()
		return
	for height in [1040,1107]:
		for ratio in [1.0,1.25]:
			await _window(height,ratio)
			var full: bool = height==1040 and ratio==1.0
			for chapter in range(1,11):
				var sections := 4 if full else 1
				for section in sections:
					_sample.select(chapter,section)
					if not _geometry(chapter,section): return
					if not _timing(): return
					await process_frame
					if errors.failed: return
			for chapter in [1,6]:
				if not _silence(chapter): return
	await process_frame
	if not _check(not errors.failed,"Слои должны отрисоваться без ошибок"): return
	print("GL_REGION_ART_OK")
	quit(0)


func _show_pose() -> void:
	var args := OS.get_cmdline_user_args()
	if not _check(args.size()==5,"Нужны номер вида, ракурс 0–3, секунды или live/still, высота и масштаб"): return
	var chapter := args[0].to_int()
	var section := args[1].to_int()
	var h := args[3].to_int()
	var ratio := args[4].to_int()
	if not _check(chapter in range(1,11) and section in range(4) and h in [1040,1107]
			and ratio in [100,125] and (args[2] in ["live","still"] or args[2].is_valid_float()),
			"Проверьте параметры учебного кадра"): return
	await _window(h,ratio*0.01)
	_sample.select(chapter,section,args[2]=="still")
	_live = args[2]=="live"
	if args[2].is_valid_float(): _sample.seek(args[2].to_float())


func _geometry(chapter: int, section: int) -> bool:
	var current := _sample.current
	if not _check(current.place == (chapter-1)*4+section and current.is_visible_in_tree()
			and _sample.field.visible == (chapter<=5) and _sample.study.visible == (chapter>5),
			"Для каждого ракурса нужен ровно один рисунок"): return false
	var marks: Array[Rect2] = []
	var feet := Vector2.ZERO
	if _sample.field.visible:
		feet = _sample.field.map_hero.global_position
		for b: Button in _sample.field.layer.get_children(): marks.append(b.get_global_rect())
	var road := current._road.global_transform
	var back := current._sky.position
	var front := current._edge.position
	_sample.look(Vector2.ONE)
	if not _check(current._sky.position.x > back.x and current._edge.position.x < front.x
			and road == current._road.global_transform, "Разные планы должны расходиться вокруг неподвижной дороги"): return false
	_sample.look(-Vector2.ONE)
	if _sample.field.visible:
		if not _check(feet == _sample.field.map_hero.global_position,"Основание персонажа не должно смещаться"): return false
		for b: Button in _sample.field.layer.get_children():
			if not _check(marks[b.get_index()]==b.get_global_rect(),"Положение кнопок должно сохраняться"): return false
	else:
		if not _check(current._trail.stops.size()==10 and current._company==null,
				"Учебная дорога должна оставаться независимой от кампании"): return false
	_sample.look(Vector2.ZERO)
	return _check(current._sky.position==back and current._edge.position==front,"Планы должны возвращаться точно")


func _timing() -> bool:
	_sample.seek(2.4)
	var current := _sample.current
	var saved := current.seconds
	_sample.advance(0.06)
	if not _check(current.seconds>saved,"Видимый слой должен менять фазу"): return false
	_sample.seek(2.4)
	_sample.paused = true
	_sample.advance(0.1)
	if not _check(current.seconds==saved,"Пауза должна удерживать выбранный кадр"): return false
	_sample.paused = false
	_sample.hide()
	current.advance(0.1)
	_sample.show()
	return _check(current.seconds==saved and not current.is_processing(),
			"У скрытого слоя не должно быть собственных часов или фоновой перерисовки")


func _silence(chapter: int) -> bool:
	_sample.select(chapter,0,true)
	_sample.advance(0.1)
	_sample.look(Vector2.ONE)
	_sample.seek(4.0)
	return _check(_sample.current.seconds==0.0 and _sample.current._look==Vector2.ZERO,
			"При снижении движения должен остаться неподвижный рисунок")
