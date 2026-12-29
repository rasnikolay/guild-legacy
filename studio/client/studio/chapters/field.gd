extends Control
# Воспроизведение полученной последовательности событий. Время камеры
# можно менять, пропускать и перематывать без новых команд в хранилище.
const Landscape := preload("land.gd")
const UI := preload("skin.gd")
const Beast := preload("beast.gd")
const Company := preload("res://actors/company.gd")
const GOLD := Color("ffda8e")
const GREEN := Color("98e3cc")
const DARK := Color("0a1a25")
const HIT_RISE := 23
const HIT_TICKS := 25
const INTERRUPT_TICKS := 16
const INTERRUPT_TEXT := "Срыв"
var land := Landscape.new()
var relief := preload("relief.gd").new()
var pieces := Node2D.new()
var actors := {}
var replay := {}
var _paths: Dictionary[int,Rect2]={}
var _health_zones: Dictionary[int,Rect2]={}
var elapsed := 0.0
var frame := 0.0
var speed := 1.0
var paused := false
var marching := false
var _first_stop := 0
var _last_stop := 0
var _departure := PackedVector2Array()
var _arrival := PackedVector2Array()
var map_hero: Node2D
var goal := -1
var target := -1
var layer := Control.new()
var overlay := Control.new()
var glow := 0.0
var last_time := 0.0
signal node_picked(index: int)
signal playback_finished

func _ready() -> void:
	clip_contents=true
	mouse_filter=MOUSE_FILTER_IGNORE
	# Вывески стоят на переднем плане. Ни идущий отряд, ни погода не закрывают цифры.
	for child in [land,relief,pieces,overlay,layer]:
		add_child(child)
		if child is Control:
			child.mouse_filter=MOUSE_FILTER_IGNORE
			child.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.draw.connect(_effects)
	for i in 10:
		var b := Button.new()
		b.name="Stop%d"%i
		b.flat=true
		for style in ["normal","disabled","focus","pressed","hover"]:
			b.add_theme_stylebox_override(style,StyleBoxEmpty.new())
		b.draw.connect(_stamp.bind(b,i))
		b.pressed.connect(_pick.bind(b,i))
		b.focus_entered.connect(b.queue_redraw)
		b.focus_exited.connect(b.queue_redraw)
		layer.add_child(b)

func _pick(b: Button,i: int) -> void:
	if not b.disabled and b.is_visible_in_tree(): node_picked.emit(i)

func _clear() -> void:
	relief.hide()
	for a in pieces.get_children():
		pieces.remove_child(a)
		a.queue_free()
	actors.clear()
	_paths.clear()
	replay={}
	map_hero=null
	marching=false
	frame=0
	paused=false
	last_time=0

# Каменный щиток с гранёной кромкой, на рубеже — зубцы над воротами.
func _plate(b: Button, center: Vector2, r: float, gate: bool, top: Color, bottom: Color) -> void:
	var shape := PackedVector2Array([
		Vector2(-1,-0.43),Vector2(-0.67,-0.79),Vector2(0,-0.94),Vector2(0.67,-0.79),Vector2(1,-0.43)])
	if gate:
		shape=PackedVector2Array([
			Vector2(-1,-0.98),Vector2(-0.62,-0.98),Vector2(-0.62,-0.68),Vector2(-0.23,-0.68),
			Vector2(-0.23,-1.1),Vector2(0.23,-1.1),Vector2(0.23,-0.68),Vector2(0.62,-0.68),
			Vector2(0.62,-0.98),Vector2(1,-0.98)])
	shape.append_array(PackedVector2Array([Vector2(0.95,0.44),Vector2(0.66,0.76),Vector2(0,0.98),
			Vector2(-0.66,0.76),Vector2(-0.95,0.44)]))
	var colors := PackedColorArray()
	for i in shape.size():
		colors.append(top.lerp(bottom,clampf(0.5+shape[i].y*0.46+shape[i].x*0.16,0,1)))
		shape[i]=center+shape[i]*r
	b.draw_polygon(shape,colors)
	shape.append(shape[0])
	b.draw_polyline(shape,Color(bottom,0.6),1,true)

# На крутом повороте разворачиваем полотнище от соседнего знака.
func _flag_box(b: Button) -> Rect2:
	var box := Rect2(b.position+Vector2(b.size.x/2+7,-14),Vector2(15,20))
	for neighbor in layer.get_children():
		if neighbor!=b and box.intersects(neighbor.get_rect()):
			box.position.x=b.get_rect().get_center().x-22
			break
	return box

func _flag(b: Button) -> void:
	var box := _flag_box(b)
	var side := 1 if box.position.x>b.get_rect().get_center().x else -1
	b.draw_set_transform(b.size*0.5,0,Vector2(side,1))
	var foot := Vector2(9,6-b.size.y/2)
	var tip := foot+Vector2(0,-16)
	b.draw_line(foot,tip,Color("3b2519"),3.5,true)
	b.draw_line(foot,tip,GOLD,1.5,true)
	var cloth := PackedVector2Array([tip,tip+Vector2(6,-1),tip+Vector2(11,2),tip+Vector2(8,6),
			tip+Vector2(11,11),tip+Vector2(6,8),tip+Vector2(0,9),tip])
	b.draw_polyline(cloth,Color("522719"),2.7,true)
	b.draw_colored_polygon(cloth.slice(0,7),Color("ffb735"))
	b.draw_line(tip,tip+Vector2(6,-1),Color("fff1a7"),2,true)
	b.draw_line(tip+Vector2(6,0),tip+Vector2(6,8),Color("cb6b25"),1.6,true)
	b.draw_set_transform(Vector2.ZERO)

# На панорамах дорога видна и без разметки. Пройденное отмечено
# галочкой, текущий этап — двойным ободом, рубеж — щитом у ворот.
func _marker(b: Button, p: Vector2, r: float, done: bool, gate: bool, next: bool, chosen: bool) -> void:
	var rim := Color("9bd8c0") if done else Color("85939d")
	var face := Color("14493f") if done else Color("283138")
	if next:
		rim=Color("ffdc82")
		face=Color("88491b")
	elif chosen: rim=Color("d4ffef")
	if gate:
		_plate(b,p,r+2,true,DARK,DARK)
		_plate(b,p,r,true,rim,rim.darkened(0.25))
		_plate(b,p,r-2.2,true,face.lightened(0.16),face.darkened(0.46))
	else:
		b.draw_circle(p,r+2,DARK,true,-1,true)
		b.draw_circle(p,r-1,face,true,-1,true)
		b.draw_circle(p,r-1,rim,false,1.8,true)
	if next or chosen:
		b.draw_circle(p,r+2,rim,false,2,true)
	if b.disabled:
		var foot := p+Vector2(0,r-3)
		b.draw_circle(foot,7,DARK,true,-1,true)
		UI.lock_icon(b,foot)
	elif done:
		var foot := p+Vector2(0,r-3)
		b.draw_circle(foot,6,DARK,true,-1,true)
		b.draw_polyline(PackedVector2Array([foot+Vector2(-3,0),foot+Vector2(-1,2.5),foot+Vector2(3.5,-3)]),
				Color("abf7d6"),2,true)


func _stamp(b: Button,i: int) -> void:
	if land.ink.is_empty(): return
	var p := b.size*0.5
	var r := p.x-4
	var gate := i==9
	var done := i<land.complete
	var next := i==goal
	var chosen := not b.disabled and (i==target or b.is_hovered())
	if land.painting!=null or b.disabled or done:
		_marker(b,p,r,done,gate,next,chosen)
	else:
		var face := Color("244441") if done else Color("532e33") if gate else Color("263340")
		var rim := Color("aa9566") if done else Color("d4ae70")
		if chosen: rim=Color("ffe39d")
		if next:
			face=Color("975326")
			rim=Color("ffcc55")
			_flag(b)
		_plate(b,p+Vector2(0,2),r+1.5,gate,Color("303131"),Color("08131b"))
		_plate(b,p,r,gate,rim.lightened(0.36),rim.darkened(0.45))
		_plate(b,p,r-(3.4 if next or chosen else 2.2),gate,face.lightened(0.12),face.darkened(0.44))
		if chosen:
			b.draw_line(p+Vector2(-6,r-5),p+Vector2(6,r-5),GOLD,1.6,true)
	var font := get_theme_font("font","Button")
	var number := str((land.place%4)*10+i+1)
	var base := p+Vector2(-r,4 if done or b.disabled else 6)
	var tone := UI.LOCKED if b.disabled else Color("d7f5e8") if done else Color("fff5d5")
	b.draw_string_outline(font,base,number,HORIZONTAL_ALIGNMENT_CENTER,2*r,17,3,DARK)
	b.draw_string(font,base,number,HORIZONTAL_ALIGNMENT_CENTER,2*r,17,tone)
	if b.has_focus():
		for x in [-1,1]:
			for y in [-1,1]:
				var corner := p+Vector2(x,y)*(p.x-2)
				var mark := PackedVector2Array([corner-Vector2(7*x,0),corner,corner-Vector2(0,7*y)])
				b.draw_polyline(mark,DARK,3.8,true)
				b.draw_polyline(mark,Color.WHITE,2,true)

func chart(index: int, cleared: int, current: int, selected: int, start: int, team: Array, still := false) -> void:
	_clear()
	layer.show()
	goal=current-1-10*index if current>0 else -1
	target=selected-1-10*index
	land.setup(index,clampi(cleared-index*10,0,10))
	var stretch := land.stretch()
	var diameter := clampf(minf(64*stretch.x,land.size.y*52.0/410),44,52)
	var marks := PackedVector2Array()
	if land.painting:
		marks=Landscape.Panorama.markers(index,land.trail,land.size,diameter)
	for i in 10:
		var b := layer.get_child(i) as Button
		var d := clampf(76*stretch.x,44,58 if i==9 else 52)
		var center: Vector2=land.trail.stops[i]*stretch
		if land.painting:
			d=diameter
			center=marks[i]
		b.size=Vector2.ONE*d
		b.position=center-b.size*0.5
		UI.path_access(b,i<land.complete or i==goal)
		var state := "закрыт" if b.disabled else "пройден" if i<land.complete else "цель"
		b.accessibility_name="Этап %d · %s"%[(index%4)*10+i+1,state]
		b.tooltip_text="" if b.disabled else b.accessibility_name
		b.queue_redraw()
	# После последнего боя главы у отряда есть стоянка, но нет новой цели.
	var stop := goal if current>0 else cleared-1-10*index
	if stop in range(10) or (stop==10 and land.complete==10):
		_last_stop=mini(stop,9)
		_first_stop=clampi(start-index*10-1,0,_last_stop) if start>0 else _last_stop
		marching=_first_stop<_last_stop
		elapsed=0.0
		var scale_on_map := clampf(minf(stretch.x,stretch.y)*0.85,0.52,0.94)
		_arrival=_formation(_last_stop,team,scale_on_map)
		_departure=_formation(_first_stop,team,scale_on_map) if marching else _arrival
		for j in team.size():
			var actor := Company.make(int(team[j]))
			pieces.add_child(actor)
			actor.scale=Vector2.ONE*scale_on_map
			_place_member(actor,0,j)
			if j==0: map_hero=actor
	if land.painting:
		var rect := Landscape.Panorama.frame(land.size,index)
		relief.frame(index,land.size,Rect2(rect.position*stretch,rect.size*stretch),land.material as ShaderMaterial,still)
		relief.mark(land.trail,land.complete,goal,pieces)
	overlay.queue_redraw()

# Неподвижная полоса включает и изгибы между остановками, и кнопки
# после раздвижения. Отряд может стоять в стороне от самой дороги.
func parallax_band() -> Vector2:
	var bounds := Rect2(land.trail.stops[0],Vector2.ZERO)
	for point in land.trail.curve.get_baked_points():
		bounds=bounds.expand(point)
	var stretch := land.stretch()
	var top := bounds.position.y*stretch.y-18.0
	var bottom := bounds.end.y*stretch.y+18.0
	for mark: Button in layer.get_children():
		top=minf(top,mark.position.y-3.0)
		bottom=maxf(bottom,mark.position.y+mark.size.y+3.0)
	if map_hero:
		for foot in _arrival:
			top=minf(top,foot.y-12.0)
			bottom=maxf(bottom,foot.y+12.0)
	return Vector2(top,bottom)/land.size.y

# Границы покоя относительно ступней в масштабе модели, с запасом на
# дыхание и тень. Меч наклонён относительно взгляда. На крутом повороте
# кончик может выступать с противоположной стороны.
func _silhouette(id: int,facing: Vector2,factor: float) -> Rect2:
	var blade := facing.rotated(PI/6)
	var left := 71 if id==1 and blade.x < -0.15 else 37
	var right := 71 if id==1 and blade.x > 0.15 else 37
	var bottom := 38 if id==1 and facing.y>0.25 else 19
	return Rect2(Vector2(-left,-82)*factor,Vector2(left+right,82+bottom)*factor)


# Ближайшее свободное место либо напротив цели, либо у одной из граней
# препятствий. Перебираем только эти координаты и только при раскладке.
func _rest_position(aim: Vector2,shape: Rect2,blocked: Array[Rect2],leader: bool) -> Vector2:
	var field := size.max(Landscape.Panorama.MIN_FIELD)
	var low := Vector2(maxf(24,2-shape.position.x),48-shape.position.y)
	var high := Vector2(minf(field.x-24,field.x-2-shape.end.x),field.y-55-shape.end.y)
	# Ведущий предпочитает встать над знаком, спутники — в ряд с ним.
	var weight := Vector2(1.0 if leader else 0.6,1)
	var best := aim.clamp(low,high)
	var xs := PackedFloat32Array([best.x,low.x,high.x])
	var ys := PackedFloat32Array([best.y,low.y,high.y])
	for box in blocked:
		xs.append(box.position.x-shape.end.x-1)
		xs.append(box.end.x-shape.position.x+1)
		ys.append(box.position.y-shape.end.y-1)
		ys.append(box.end.y-shape.position.y+1)
	var score := INF
	for x in xs:
		if x<low.x or x>high.x: continue
		for y in ys:
			if y<low.y or y>high.y: continue
			var foot := Vector2(x,y)
			var cost := ((foot-aim)*weight).length_squared()
			if cost>=score: continue
			var area := Rect2(foot+shape.position,shape.size)
			var free := true
			for box in blocked:
				if area.intersects(box):
					free=false
					break
			if free:
				best=foot
				score=cost
	assert(score<INF,"Нет свободной позиции рядом со знаком")
	return best


func _formation(stop: int,team: Array,factor: float) -> PackedVector2Array:
	var blocked: Array[Rect2]=[]
	for button: Button in layer.get_children():
		blocked.append(button.get_rect().grow(1))
	var mark: Button=layer.get_child(stop)
	if not land.painting: blocked.append(_flag_box(mark).grow(1))
	var facing := _tangent(land.trail.distances[stop])
	var aim := mark.get_rect().get_center()+Vector2(0,22*factor)
	var group := PackedVector2Array()
	for id in team:
		var shape := _silhouette(int(id),facing,factor)
		var foot := _rest_position(aim,shape,blocked,group.is_empty())
		group.append(foot)
		blocked.append(Rect2(foot+shape.position,shape.size).grow(1))
		# Ведущий остаётся на месте, спутники ищут свободную сторону.
		aim=group[0]+Vector2(-signf(facing.x)*20,3)
	return group


func _tangent(at: float) -> Vector2:
	return (-land.trail.normal(at).orthogonal()*land.stretch()).normalized()


# Между остановками каждый смотрит вдоль своей части пути. У знака
# плавно выводим его из колонны на заранее выбранное свободное место.
func _place_member(actor: Node2D,step: float,index: int) -> void:
	var trail := land.trail
	var length := _last_stop-_first_stop
	var from := trail.distances[_first_stop]
	var to := trail.distances[_last_stop]
	var at := maxf(from,lerpf(from,to,step/maxi(1,length))-32*index)
	var point := trail.curve.sample_baked(at)*land.stretch()
	var near := minf(step,length-step)
	if near<0.5:
		var leaving := step<length*0.5
		var rest := _departure[index] if leaving else _arrival[index]
		var blend := smoothstep(0.0,0.5,near)
		point=rest.lerp(point,blend)
		at=lerpf(from if leaving else to,at,blend)
	actor.position=point
	actor.pose("walk" if marching else "idle",fmod(elapsed*(3.3 if marching else 0.6),1.0),_tangent(at))


func play(row: Dictionary, enemy: Dictionary) -> void:
	_clear()
	layer.hide()
	replay=row
	var stage := int(replay.stage)
	land.setup((stage-1)/10,0,true)
	for j in replay.heroes.size():
		var h: Dictionary=replay.heroes[j]
		var unit := Company.make(int(h.hero_id))
		Company.dress(unit,h.equipment)
		# В арене остаются пропуски. Индекс участника в списке не равен
		# его месту в строю, например, одиночка может стоять в заднем ряду.
		var slot:=int(h.get("slot",[0,2,3,1,4][j]))
		var position_on_field: Vector2=[Vector2(304,275),Vector2(304,400),
				Vector2(144,196),Vector2(132,305),Vector2(144,404)][slot]
		_piece(int(h.actor_id),unit,h,position_on_field,true)
	for j in replay.targets.size():
		var e: Dictionary=replay.targets[j]
		var foe := Beast.new()
		foe.dress(stage,int(enemy.art),int(e.shield)>0)
		var anchor := Vector2(554,340) if replay.targets.size()==1 else Vector2(574+79*j,273+119*j)
		_piece(int(e.id),foe,e,anchor,false)
	fit_replay()

func _piece(id: int, sprite: Node2D, row: Dictionary, anchor: Vector2, friend: bool) -> void:
	pieces.add_child(sprite)
	actors[id]={"unit":sprite,"at":anchor,"max_hp":row.max_hp,"hp":row.hp,
		"shield":row.get("shield",0),"start_shield":row.get("shield",0),"friend":friend}

func fit_replay() -> void:
	if replay.is_empty(): return
	var ratio := land.stretch()
	for a: Dictionary in actors.values():
		a.anchor=a.at*ratio
		a.unit.scale=Vector2.ONE*minf(ratio.x,ratio.y)*(1.55 if a.friend else 1.26)
	_plan_hits()
	_simulate()

func _simulate() -> void:
	for id in actors:
		var a: Dictionary=actors[id]
		a.pose="idle"
		a.phase=fmod(frame/102.0,1.0)
		a.move=Vector2.ZERO
		a.advance=0.0
		a.towards=-1
		a.hp=a.max_hp
		a.shield=a.start_shield
		a.flash=0.0
		a.winding=false
		a.action=0
		a.hit=""
		a.special=false
	for i in replay.events.size():
		var e: Dictionary=replay.events[i]
		var age := frame-float(e.tick)
		if age<0: break
		if not e.has("victim_id"): continue
		var source: Dictionary=actors[int(e.actor_id)]
		var victim: Dictionary=actors[int(e.victim_id)]
		if e.kind=="started" and frame<e.contact_tick:
			var progress := age/maxf(1.0,e.contact_tick-e.tick)
			source.pose="windup"
			source.phase=progress
			source.action=e.action_id
			source.winding=true
			source.special=e.get("threat","")=="heavy" or e.attack=="power_strike"
			source.advance=smoothstep(0.18,1.0,progress)
			source.towards=int(e.victim_id)
		elif e.kind=="interrupted" and e.action_id==source.action:
			source.move=Vector2.ZERO
			source.advance=0.0
			source.winding=false
			source.pose="idle"
			if e.reason=="stagger":
				source.hit=INTERRUPT_TEXT
				source.hit_index=i
				source.flash=maxf(0,1-age/INTERRUPT_TICKS)
		elif e.kind in ["contact","heal"]:
			if e.kind=="contact" and age<17 and source.hp>0:
				source.pose="strike"
				source.phase=age/17.0
				source.advance=1-smoothstep(0.08,0.97,source.phase)
				source.towards=int(e.victim_id)
			var change := _health_change(e,victim.hp,victim.shield)
			if change.is_empty(): continue
			var diff: int=change.delta
			victim.hp=change.hp
			victim.shield=change.shield
			if diff!=0:
				victim.hit="%+d"%diff
				victim.hit_index=i
				victim.flash=maxf(0,1.0-age/HIT_TICKS)
				if e.hp<=0:
					victim.pose="fall"
					victim.phase=minf(age/19,1)
					victim.move=Vector2.ZERO
				elif diff<0 and age<11:
					victim.pose="hit"
					victim.phase=age/11.0
					victim.move=Vector2(-9 if victim.friend else 9,0)*sin(PI*victim.phase)
	for id in actors:
		var a: Dictionary=actors[id]
		a.unit.position=a.anchor+_approach(int(id),a)+a.move
		if not a.friend: a.unit.shield=a.shield>0
		a.unit.pose(a.pose,a.phase,Vector2.RIGHT if a.friend else Vector2.LEFT)
		a.unit.modulate=Color.WHITE.lerp(Color("ffb890"),a.flash*0.61)
	overlay.queue_redraw()
	if frame>=replay.ticks+HIT_TICKS: playback_finished.emit()

# При встречном выпаде оба бойца делят расстояние до точки удара.
# Доли p/(1+pq) и q/(1+pq) в сумме не превышают 1. В момент контакта
# одна из фаз равна 1 и между бойцами остаётся длина удара.
func _approach(id: int, a: Dictionary) -> Vector2:
	if a.advance<=0 or not actors.has(a.towards): return Vector2.ZERO
	var other: Dictionary=actors[a.towards]
	if a.friend==other.friend: return Vector2.ZERO
	var counter: float=other.advance if other.towards==id else 0.0
	var share: float=a.advance/(1.0+a.advance*counter)
	var ratio := land.stretch()
	var reach := minf(ratio.x,ratio.y)*(122.0 if land.place<4 and int((other if a.friend else a).unit.art)==1 else 104.0)
	var distance: Vector2=other.anchor-a.anchor
	distance.x=signf(distance.x)*maxf(0.0,absf(distance.x)-reach)
	distance.y*=0.86
	return distance*share


func _process(delta: float) -> void:
	if not is_visible_in_tree() or land.ink.is_empty(): return
	glow+=delta
	if not replay.is_empty():
		if not paused and frame<replay.ticks+HIT_TICKS:
			frame=minf(replay.ticks+HIT_TICKS,frame+delta*60*speed)
			_simulate()
	elif map_hero!=null:
		elapsed+=delta
		var step := minf(elapsed*5.2,_last_stop-_first_stop)
		if marching and relief.visible: relief.walk()
		marching=step<_last_stop-_first_stop
		for j in pieces.get_child_count():
			_place_member(pieces.get_child(j),step,j)
	if replay.is_empty() and not land.painting and glow-last_time>0.033:
		overlay.queue_redraw()
		last_time=glow

func _effects() -> void:
	if land.ink.is_empty(): return
	if replay.is_empty():
		if land.painting!=null: return
		for i in 34:
			var drift := Vector2(fposmod(i*187.0+glow*14,size.x),fposmod(i*91.0+(glow*20 if land.place>=16 else -glow*8),size.y))
			var color := Color(land.ink[2],0.44+0.28*sin(glow*2+i))
			match land.place/4:
				1:
					if drift.y>size.y*0.42: overlay.draw_line(drift,drift+Vector2(10,0),color,1.2,true)
				2: overlay.draw_line(drift,drift+Vector2(-1,4),color,1.3,true)
				3: overlay.draw_arc(drift,7,0.06,2.1,8,color,1.2,true)
				_: overlay.draw_circle(drift,1.2+0.6*sin(i+glow),color)
		return
	for a: Dictionary in actors.values():
		var r := _bar(a)
		overlay.draw_rect(r.grow(2),DARK)
		overlay.draw_rect(r,Color("492d32"))
		overlay.draw_rect(Rect2(r.position,Vector2(r.size.x*a.hp/a.max_hp,8)),GREEN if a.friend else Color("fa8c73"))
		if a.flash>0.5:
			var hit_at: Vector2=a.unit.position+Vector2(0,-49*a.unit.scale.x)
			for i in 9:
				var v := Vector2.RIGHT.rotated(i*TAU/9)
				overlay.draw_line(hit_at+v*3,hit_at+v*(8+29*(1-a.flash)),Color(GOLD,a.flash),2,true)
		if a.winding:
			overlay.draw_arc(a.unit.position,26,-PI,-PI+PI*a.phase,30,GOLD if a.special else GREEN,3,true)
	var font := get_theme_font("font","Button")
	for label in _captions(font):
		overlay.draw_string_outline(font,label.at,label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.points,label.outline,DARK)
		overlay.draw_string(font,label.at,label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.points,label.color)

func _bar(a: Dictionary) -> Rect2:
	var w := minf(96,size.x*0.137)
	# В дуэли обе полоски стоят под линией выпада. У отряда каждая
	# остаётся у своего места в строю, в том числе у заднего ряда.
	var foot: float=a.anchor.y
	if actors.size()==2: foot=size.y*(404.0/480.0)
	return Rect2(a.anchor.x-w*0.5,foot+9,w,8)

# Рядом с желаемой позицией свободная рамка может упереться в край
# поля или занятого прямоугольника. Проверяем эти границы без шага по пикселям.
func _free_box(wanted: Rect2,area: Rect2,used: Array[Rect2]) -> Rect2:
	var lo := area.position
	var hi := area.end-wanted.size
	var preferred := wanted.position.round().clamp(lo,hi)
	var xs := PackedFloat32Array([preferred.x])
	var ys := PackedFloat32Array([preferred.y])
	for box in used:
		if not area.intersects(box): continue
		xs.append(floorf(box.position.x-wanted.size.x))
		xs.append(ceilf(box.end.x))
		ys.append(floorf(box.position.y-wanted.size.y))
		ys.append(ceilf(box.end.y))
	var nearest := Rect2()
	var best := INF
	for x in xs:
		if x<lo.x or x>hi.x: continue
		for y in ys:
			if y<lo.y or y>hi.y: continue
			var rect := Rect2(Vector2(x,y),wanted.size)
			# Сдвиг вбок предпочтительнее перехода на высоту другого бойца.
			var cost := ((rect.position-preferred)*Vector2(1,2.5)).length_squared()
			if cost>=best: continue
			var free := true
			for other in used:
				if rect.intersects(other):
					free=false
					break
			if free:
				if cost==0: return rect
				nearest=rect
				best=cost
	return nearest

# Координаты относятся ко всей надписи с обводкой. В draw_string
# передаём начало базовой линии. Один пиксель оставляем на округление.
class Caption:
	var id: int
	var text: String
	var points: int
	var outline: int
	var color: Color
	var area: Rect2
	var box: Rect2
	var offset: Vector2
	var tick: int
	var duration: int
	var path: Rect2
	var at: Vector2:
		get: return box.position+offset

func _caption(font: Font,id: int,value: String,hit: bool) -> Caption:
	var a: Dictionary=actors[id]
	var half := floorf(size.x*0.5)
	var label := Caption.new()
	label.id=id
	label.text=value
	label.points=21 if hit else 15
	label.outline=5 if hit else 4
	label.color=GOLD if hit else Color.WHITE
	# Над полем идут часы записи, на противоположной стороне — другая группа.
	label.area=Rect2(4 if a.friend else half+2,46,half-6,size.y-50)
	var pad := label.outline+1
	while true:
		var extent := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,label.points)
		label.box.size=extent.ceil()+Vector2.ONE*pad*2
		if label.box.size.x<=label.area.size.x or label.points<=12: break
		label.points-=1
	label.offset=Vector2(pad,pad+font.get_ascent(label.points))
	label.box.position.x=clampf(roundf(a.anchor.x-label.box.size.x/2),label.area.position.x,label.area.end.x-label.box.size.x)
	return label

static func _health_change(e: Dictionary,previous: int,shield: int) -> Dictionary:
	if e.kind not in ["contact","heal"] or not e.has("hp"): return {}
	var hp := int(e.hp)
	var loss := int(e.get("shield_loss",0)) if e.kind=="contact" else 0
	return {"hp":hp,"shield":int(e.get("shield",shield)),"delta":hp-previous-loss}

func _health(font: Font,id: int,hp: int,shield: int) -> Caption:
	var text := str(hp)
	if shield>0: text+=" +%d"%shield
	var label := _caption(font,id,text,false)
	label.box.position.y=roundf(_bar(actors[id]).end.y+3)
	if _health_zones.has(id):
		var zone := _health_zones[id]
		label.box.position=label.box.position.clamp(zone.position,zone.end-label.box.size)
	return label

# Обходим запись в порядке событий один раз на размер поля. Ключ — индекс
# события, поэтому совпадающие числа, пропуск кадров и перемотка однозначны.
func _plan_hits() -> void:
	_paths.clear()
	_health_zones.clear()
	var font := get_theme_font("font","Button")
	var hits: Dictionary[int,Caption]={}
	var hp := {}
	var shield := {}
	var bounds := {}
	var blocked: Array[Rect2]=[]
	var ceiling := size.y
	for id in actors:
		var a: Dictionary=actors[id]
		var bar := _bar(a).grow(2)
		blocked.append(bar)
		ceiling=minf(ceiling,bar.position.y)
		hp[id]=int(a.max_hp)
		shield[id]=int(a.start_shield)
		bounds[id]=_health(font,id,hp[id],shield[id]).box
	for i in replay.events.size():
		var e: Dictionary=replay.events[i]
		if not e.has("victim_id"): continue
		var label: Caption
		var id := int(e.victim_id)
		var change := _health_change(e,hp[id],shield[id])
		if not change.is_empty():
			var delta: int=change.delta
			hp[id]=change.hp
			shield[id]=change.shield
			# Восстановление здоровья или щита не должно вытеснить летящее число.
			bounds[id]=bounds[id].merge(_health(font,id,hp[id],shield[id]).box)
			if delta==0: continue
			label=_caption(font,id,"%+d"%delta,true)
			label.duration=HIT_TICKS
		elif e.kind=="interrupted" and e.get("reason")=="stagger":
			label=_caption(font,int(e.actor_id),INTERRUPT_TEXT,true)
			label.duration=INTERRUPT_TICKS
		else: continue
		label.tick=int(e.tick)
		hits[i]=label
	# Числа рядом со шкалами сохраняют место при любом здоровье. В тесном
	# строю длинная подпись со щитом может заходить на соседнюю шкалу.
	for id in bounds:
		var area := _health(font,id,hp[id],shield[id]).area
		var zone := _free_box(bounds[id],area,blocked)
		if not zone.has_area(): zone=bounds[id]
		_health_zones[id]=zone
		blocked.append(zone)
		ceiling=minf(ceiling,zone.position.y)
	# Независимые серии не влияют друг на друга даже при тесной раскладке.
	for friend in [true,false]:
		var group: Array[Caption]=[]
		var end := 0
		for label: Caption in hits.values():
			if actors[label.id].friend!=friend: continue
			if label.tick>=end:
				_place_hits(group,blocked,ceiling)
				group.clear()
			group.append(label)
			end=maxi(end,label.tick+label.duration)
		_place_hits(group,blocked,ceiling)
	for i in hits: _paths[i]=hits[i].path

func _place_hits(group: Array[Caption],blocked: Array[Rect2],ceiling: float,rise := HIT_RISE) -> void:
	var active := {}
	for label in group:
		var a: Dictionary=actors[label.id]
		var used := blocked.duplicate()
		# Новая подпись заменяет предыдущую только у того же бойца.
		for prev: Caption in active.values():
			if prev.id!=label.id and label.tick<prev.tick+prev.duration:
				used.append(prev.path.grow(1))
		var wanted := label.box
		wanted.position.y=a.anchor.y-49*a.unit.scale.x-52-label.offset.y
		wanted.size.y+=rise
		label.path=_free_box(wanted,label.area,used)
		if not label.path.has_area():
			# Сначала сократим путь всех одновременно летящих чисел.
			if rise>0: _place_hits(group,blocked,ceiling,8 if rise>8 else 0)
			else: _stack(group,ceiling)
			return
		active[label.id]=label

# В тесноте назначаем ряды по месту бойца. Они не зависят от того,
# какие из соседних чисел уже появились или успели исчезнуть.
func _stack(group: Array[Caption],ceiling: float) -> void:
	for label in group:
		var a: Dictionary=actors[label.id]
		var row := 0
		for other in actors.values():
			if other.friend==a.friend and other.anchor.y<a.anchor.y: row+=1
		var top := label.area.position.y
		var band := floorf((ceiling-top)/3)
		label.path=label.box
		label.path.position.y=top+band*row
		label.path.size.y=minf(band-1,label.box.size.y+HIT_RISE)

func _captions(font: Font) -> Array[Caption]:
	var result: Array[Caption]=[]
	for id in actors:
		var a: Dictionary=actors[id]
		result.append(_health(font,id,a.hp,a.shield))
		if a.flash<=0: continue
		var label := _caption(font,id,a.hit,true)
		var route := _paths[a.hit_index]
		var rise := maxf(0.0,route.size.y-label.box.size.y)
		label.box.position=route.position+Vector2(0,roundf(rise*a.flash))
		result.append(label)
	return result
