extends "res://verification/loot_route.gd"

const WINDOWS := [Vector2i(740,720),Vector2i(925,720),Vector2i(1280,720),Vector2i(1808,1028)]
var screen


func _stops(place: int) -> bool:
	var field=screen.field
	var land=field.land
	var trail=land.trail
	var area := Rect2(Vector2(0,46),field.size-Vector2(0,99))
	var where := "%d · %s × %s"%[place,root.size,root.content_scale_factor]
	if not _check(trail.stops.size()==10 and field.layer.get_child_count()==10,"десять знаков · "+where): return false
	for i in 10:
		var b: Button=field.layer.get_child(i)
		var box := b.get_rect()
		var flag: Rect2=field._flag_box(b) if place!=0 else box
		var number := str((place%4)*10+i+1)
		if not _check(b.name=="Stop%d"%i and b.tooltip_text.get_slice(" · ",0)=="Этап "+number
				and _visible(b) and b.size.x>=43.99 and b.size.y>=43.99,"кнопка этапа · "+where): return false
		if not _check(area.encloses(box) and area.encloses(flag),"знак между подписями · "+where): return false
		for other in field.layer.get_children():
			if other==b: continue
			if not _check(not box.intersects(other.get_rect()) and not flag.intersects(other.get_rect()),
					"знаки и флажок не перекрывают кнопки · %s/%s · %s"%[b.name,other.name,where]): return false
		var stop: Vector2=trail.curve.sample_baked(trail.distances[i])
		if place==0 and field.size.x<548:
			if not _check(box.has_point(stop*land.stretch()),"узкая карта · тропа под своим знаком · "+where): return false
		elif not _check(box.get_center().distance_to(stop*land.stretch())<0.1,"знак на тропе · "+where): return false
		if i>0 and not _check(trail.distances[i]>trail.distances[i-1],"порядок этапов · "+where): return false
	return true


func _crossings(place: int) -> bool:
	var land=screen.field.land
	if place==0:
		# Независимые точки с исходного рисунка в пикселях. Знаки 5 и 6
		# находятся на разных берегах. Прямая между ними обошла бы настил.
		var curve: Curve2D=land.trail.curve
		var art := preload("res://studio/chapters/ford.png")
		if not _check(art.get_size()==Vector2(1672,941),"размер Лисьего брода"): return false
		var frame := preload("res://studio/chapters/ford.gd").frame(land.size)
		var prev: float=land.trail.distances[4]
		for pixel: Vector2 in [Vector2(712,524),Vector2(815,503),Vector2(907,515)]:
			var point := frame.position+pixel*frame.size/art.get_size()
			var at := curve.get_closest_offset(point)
			if not _check(at>prev and at<land.trail.distances[5]
					and curve.sample_baked(at).distance_to(point)<3,"переправа у этапов 5 и 6"): return false
			prev=at
		var gate := frame.position+Vector2(1493,356)*frame.size/art.get_size()
		return _check(land.trail.stops[9].distance_to(gate)<1,"этап 10 у ворот")
	var expected := 2 if place==11 else 1 if place in [1,9,10,16] else 0
	if not _check(land.crossings.size()==expected,"переправы участка %d"%place): return false
	for segment in land.crossings:
		var crossing: Dictionary=land.crossings[segment]
		var middle: float=land.trail.middle(segment)
		var curve: Curve2D=land.trail.curve
		if not _check(Geometry2D.is_point_in_polygon(curve.sample_baked(middle),crossing.water),
				"мост над руслом · %d"%place): return false
		for distance in ceili(curve.get_baked_length()):
			if absf(distance-middle)<=crossing.half_span: continue
			if not _check(not Geometry2D.is_point_in_polygon(curve.sample_baked(distance),crossing.water),
					"тропа пересекает воду только по мосту · %d/%d"%[place,distance]): return false
	return true


func _march(place: int) -> bool:
	var field=screen.field
	var first := place*10+1
	field.chart(place,first+8,first+9,first+9,first,[1,2,3])
	var curve: Curve2D=field.land.trail.curve
	for tick in range(1,18):
		field.elapsed=0.5*tick/5.2
		field._process(0.0)
		var lead: Vector2=field.map_hero.position/field.land.stretch()
		if not _check(field.marching and lead.distance_to(curve.sample_baked(curve.get_baked_length()*tick/18.0))<0.1,
				"ведущий должен идти вперёд по длине пути · %d/%d"%[place,tick]): return false
		for member in field.pieces.get_children():
			var at: Vector2=member.position/field.land.stretch()
			if not _check(at.distance_to(curve.get_closest_point(at))<0.1,
					"отряд идёт по общей тропе · %d/%d"%[place,tick]): return false
	field.elapsed=2.0
	field._process(0.0)
	var goal: Vector2=field.layer.get_child(9).get_rect().get_center()
	return _check(not field.marching and absf(field.map_hero.position.x-goal.x)<0.1
			and field.map_hero.position.y<goal.y,"остановка у рубежа · %d"%place)


func _run() -> void:
	if not await _start() or not await _prepare(): return
	screen=game.get_node("Chapters")
	var before: Dictionary=game.snapshot.duplicate(true)
	for dims in WINDOWS:
		for zoom in [1.0,1.25]:
			root.size=dims
			root.content_scale_factor=zoom
			for frame in 4: await process_frame
			for place in 20:
				screen._pick(place*10+1)
				await process_frame
				await process_frame
				if not _stops(place) or not _crossings(place): return
				for i in (range(10) if place==0 else [0,9]):
					var b: Button=screen.field.layer.get_child(i)
					if not _tap(b) or not _check(screen.selected==place*10+i+1 and b.has_focus(),
							"нажатие должно выбрать свой этап · %d/%d"%[place,i]): return
				if not _march(place): return
	if not _check(game.snapshot==before and game.pending=="","просмотр карты без отправки"): return
	print("CHAPTER_TRAILS_OK")
	quit(0)
