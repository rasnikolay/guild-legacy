extends "res://verification/loot_route.gd"

const WINDOWS := [Vector2i(740,720),Vector2i(925,720),Vector2i(1280,720),Vector2i(1808,1028)]
# Ориентиры первого, пятого и последнего этапов на исходных PNG.
const ANCHORS := {
	0: ["ford",Vector2(88,457),Vector2(692,527),Vector2(1493,356)],
	1: ["mill",Vector2(90,394),Vector2(708,384),Vector2(1549,363)],
	2: ["heather",Vector2(78,551),Vector2(666,549),Vector2(1387,461)],
	3: ["gate",Vector2(89,464),Vector2(692,545),Vector2(1509,351)],
	4: ["strand",Vector2(151,410),Vector2(739,433),Vector2(1503,498)],
	5: ["pier",Vector2(251,716),Vector2(906,605),Vector2(1554,339)],
	6: ["cove",Vector2(116,389),Vector2(776,778),Vector2(1540,346)],
	7: ["beacon",Vector2(1547,681),Vector2(795,676),Vector2(305,394)],
	8: ["cliff",Vector2(96,588),Vector2(732,619),Vector2(1540,390)],
	9: ["span",Vector2(192,727),Vector2(819,456),Vector2(1322,247)],
	10: ["smelter",Vector2(1340,779),Vector2(622,667),Vector2(200,290)],
	11: ["crater",Vector2(208,713),Vector2(955,670),Vector2(1392,331)],
	12: ["garden",Vector2(89,404),Vector2(674,519),Vector2(1508,343)],
	13: ["bowls",Vector2(1470,692),Vector2(791,668),Vector2(190,322)],
	14: ["wings",Vector2(136,554),Vector2(888,528),Vector2(1316,287)],
	15: ["steps",Vector2(1494,615),Vector2(766,591),Vector2(213,254)],
	16: ["rift",Vector2(105,488),Vector2(716,535),Vector2(1492,343)],
	17: ["frost",Vector2(1542,440),Vector2(900,696),Vector2(183,605)],
	18: ["mirror",Vector2(147,440),Vector2(679,534),Vector2(1413,297)],
	19: ["crown",Vector2(1429,707),Vector2(368,773),Vector2(265,358)],
}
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
		var flag: Rect2=box if land.painting else field._flag_box(b)
		var number := str((place%4)*10+i+1)
		if not _check(b.name=="Stop%d"%i and b.tooltip_text.get_slice(" · ",0)=="Этап "+number
				and _visible(b) and b.size.x>=43.99 and b.size.y>=43.99,"кнопка этапа · "+where): return false
		if not _check(area.encloses(box) and area.encloses(flag),"знак между подписями · "+where): return false
		for other in field.layer.get_children():
			if other==b: continue
			if not _check(not box.intersects(other.get_rect()) and not flag.intersects(other.get_rect()),
					"знаки и флажок не перекрывают кнопки · %s/%s · %s"%[b.name,other.name,where]): return false
		var stop: Vector2=trail.curve.sample_baked(trail.distances[i])
		if land.painting:
			if not _check(box.grow(-1.0).has_point((stop*land.stretch()).round()),
					"округлённая точка тропы внутри своего знака · %s · %s"%[where,b.name]): return false
		elif not _check(box.get_center().distance_to(stop*land.stretch())<0.1,"знак на тропе · "+where): return false
		if i>0 and not _check(trail.distances[i]>trail.distances[i-1],"порядок этапов · "+where): return false
	return true


func _crossings(place: int) -> bool:
	var land=screen.field.land
	if place in ANCHORS:
		var ref: Array=ANCHORS[place]
		var pixels := Vector2(1671 if place==9 else 1672,941)
		if not _check(land.painting!=null and land.painting.resource_path.get_file()==ref[0]+".png"
				and land.painting.get_size()==pixels
				and land.painting.get_image().has_mipmaps(),"загружена панорама с уменьшенными копиями · %d"%place): return false
		var frame := preload("res://studio/chapters/panorama.gd").frame(land.size,place)
		var stops: PackedVector2Array=land.trail.stops
		for i in 3:
			var point: Vector2=(stops[[0,4,9][i]]-frame.position)*pixels/frame.size
			if not _check(point.distance_to(ref[i+1])<0.01,"остановка на рисунке · %d/%d"%[place,i]): return false
		if place!=0: return true
		# Независимые точки с исходного рисунка в пикселях. Знаки 5 и 6
		# находятся на разных берегах. Прямая между ними обошла бы настил.
		var curve: Curve2D=land.trail.curve
		var art: Texture2D=land.painting
		var prev: float=land.trail.distances[4]
		for pixel: Vector2 in [Vector2(712,524),Vector2(815,503),Vector2(907,515)]:
			var point := frame.position+pixel*frame.size/art.get_size()
			var at := curve.get_closest_offset(point)
			if not _check(at>prev and at<land.trail.distances[5]
					and curve.sample_baked(at).distance_to(point)<3,"переправа у этапов 5 и 6"): return false
			prev=at
		return true
	if not _check(land.painting==null,"векторный участок · %d"%place): return false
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


# Физические пиксели окна. Обходим край каждого круга с шагом в один
# пиксель по дуге, нажимаем у обода и проверяем фактический выбор.
func _rim(place: int,i: int) -> bool:
	var b: Button=screen.field.layer.get_child(i)
	var box := _bounds(b)
	var radius := box.size.x*0.5-1.0
	var steps := ceili(TAU*radius)
	var move := InputEventMouseMotion.new()
	for n in steps:
		var pixel := (box.get_center()+Vector2.from_angle(n*TAU/steps)*radius).round()
		move.position=pixel
		move.global_position=pixel
		root.push_input(move,false)
		if root.gui_get_hovered_control()!=b:
			return _check(false,"край знака · %d/%d · %s · %s × %s"%[place,i,pixel,root.size,root.content_scale_factor])
	_mouse(move.position)
	return _check(screen.selected==place*10+i+1 and b.has_focus(),"выбор у обода · %d/%d"%[place,i])


func _clearance(n: int,team: Array) -> bool:
	var field=screen.field
	var area := Rect2(Vector2(0,46),field.size-Vector2(0,99))
	var taken: Array[Rect2]=[]
	for b in field.layer.get_children():
		taken.append(b.get_rect())
	if not field.land.painting: taken.append(field._flag_box(field.layer.get_child((n-1)%10)))
	for k in team.size():
		var member=field.pieces.get_child(k)
		var scale_on_map: float=member.scale.x
		# Независимый от поиска места контроль головы, корпуса и острия
		# на правом краю (III–10, III–19).
		var body := Rect2(Vector2(-20,-65),Vector2(40,72))
		if team[k]==1 and member._forward.x>0.75:
			body=body.expand(Vector2(56,-15))
		var box := Rect2(member.position+body.position*scale_on_map,body.size*scale_on_map)
		var where := "%d/%d · %s × %s"%[n,k,root.size,root.content_scale_factor]
		if not _check(area.encloses(box),"фигура между подписями и краями · "+where): return false
		for obstacle in taken:
			if not _check(not box.intersects(obstacle),"на остановке фигура открыта · "+where): return false
		taken.append(box)
	return true


func _formation(place: int) -> bool:
	var field=screen.field
	var first := place*10+1
	for i in 10:
		var n := first+i
		field.chart(place,n-1,n,n,n,[1])
		var anchor: Vector2=field.map_hero.position
		if not _clearance(n,[1]): return false
		field.chart(place,n-1,n,n,n,[1,2,3])
		if not _check(field.map_hero.position.distance_to(anchor)<0.001,"строй не сдвигает ведущего · %d"%n): return false
		if not _clearance(n,[1,2,3]): return false
		for member in field.pieces.get_children():
			if not _check(member.position.x>=23.9 and member.position.x<=field.size.x-23.9,
					"место в строю у края · %d"%n): return false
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
		var offset := curve.get_baked_length()*tick/18.0
		var forward: Vector2=(curve.sample_baked(offset+3)-curve.sample_baked(offset-3))*field.land.stretch()
		if not _check(field.map_hero._forward.dot(forward.normalized())>0.999,
				"взгляд по касательной · %d/%d"%[place,tick]): return false
		for member in field.pieces.get_children():
			var at: Vector2=member.position/field.land.stretch()
			if not _check(at.distance_to(curve.get_closest_point(at))<0.1,
					"отряд идёт по общей тропе · %d/%d"%[place,tick]): return false
	field.elapsed=2.0
	field._process(0.0)
	var goal: Vector2=field.layer.get_child(9).get_rect().get_center()
	var end := curve.get_baked_length()
	var facing: Vector2=(curve.sample_baked(end)-curve.sample_baked(end-3))*field.land.stretch()
	for member in field.pieces.get_children():
		if not _check(member._forward.dot(facing.normalized())>0.999,
				"взгляд у рубежа · %d"%place): return false
	# У края или соседнего знака место может быть сбоку или ниже рубежа.
	# Конец движения должен совпадать с осмотром той же точки в покое.
	var arrival := PackedVector2Array()
	for actor in field.pieces.get_children(): arrival.append(actor.position)
	if not _check(not field.marching and field.goal==9 and field.target==9 and arrival.size()==3,
			"остановка у рубежа · %d"%place): return false
	if not _clearance(first+9,[1,2,3]): return false
	if place==0 and not _check(absf(arrival[0].x-goal.x)<0.1,"ведущий у ворот I–10"): return false
	if not _check(arrival[0].distance_to(goal)<3*field.layer.get_child(9).size.x,
			"ведущий рядом с рубежом · %d"%place): return false
	field.chart(place,first+8,first+9,first+8,0,[1,2,3])
	for i in arrival.size():
		if not _check(field.pieces.get_child(i).position.distance_to(arrival[i])<0.01,
				"осмотр не сдвигает отряд от рубежа · %d/%d"%[place,i]): return false
	return true


func _run() -> void:
	if not await _start(): return
	game._send({"op":"chapters"})
	if not await _page("chapters"): return
	if not _check(ANCHORS.size()==20,"пять глав по четыре панорамы"): return
	# Обходим окружности в физических пикселях и проверяем два состава
	# на всех 200 остановках при восьми сочетаниях окна и масштаба.
	deadline=Time.get_ticks_msec()+60000
	screen=game.get_node("Chapters")
	# Номера и нажатия всех путей проверяются только на открытой копии.
	var sent := []
	screen.requested.connect(func(command): sent.append(command))
	_all_sections(screen)
	var before: Dictionary=game.snapshot.duplicate(true)
	for dims in WINDOWS:
		for zoom in [1.0,1.25]:
			root.size=dims
			root.content_scale_factor=zoom
			for frame in 4: await process_frame
			for place in 20:
				if not _select_stage(screen,place*10+1): return
				await process_frame
				await process_frame
				if not _stops(place) or not _crossings(place): return
				for i in (range(10) if place==0 else [0,9]):
					var b: Button=screen.field.layer.get_child(i)
					if not _tap(b) or not _check(screen.selected==place*10+i+1 and b.has_focus(),
							"нажатие должно выбрать свой этап · %d/%d"%[place,i]): return
				if place in ANCHORS:
					for i in 10:
						if not _rim(place,i): return
				if not _formation(place) or not _march(place): return
				if not _check(not screen.lineup.visible and not screen._watching,"осмотр пути без подготовки боя"): return
	if not _check(sent.is_empty() and game.snapshot==before and game.pending=="","просмотр карты без отправки"): return
	print("CHAPTER_TRAILS_OK")
	quit(0)
