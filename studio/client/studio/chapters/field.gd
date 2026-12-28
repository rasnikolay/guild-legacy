extends Control
# Воспроизведение полученной последовательности событий. Время камеры
# можно менять, пропускать и перематывать без новых команд в хранилище.
const Landscape := preload("land.gd")
const Beast := preload("beast.gd")
const Knight := preload("res://actors/a/actor.tscn")
const Ally := preload("res://actors/b/actor.tscn")
const GOLD := Color("ffda8e")
const GREEN := Color("98e3cc")
const DARK := Color("0a1a25")
const HIT_RISE := 23
const HIT_TICKS := 25
const INTERRUPT_TICKS := 16
const INTERRUPT_TEXT := "Срыв"
var land := Landscape.new()
var pieces := Node2D.new()
var actors := {}
var replay := {}
var _paths: Dictionary[int,Rect2]={}
var elapsed := 0.0
var frame := 0.0
var speed := 2.0
var paused := false
var marching := false
var path := PackedVector2Array()
var map_hero: Node2D
var goal := -1
var target := -1
var layer := Control.new()
var overlay := Control.new()
var glow := 0.0
var last_time := 0.0
signal node_picked(index: int)

func _ready() -> void:
	clip_contents=true
	mouse_filter=MOUSE_FILTER_IGNORE
	for child in [land,layer,pieces,overlay]:
		add_child(child)
		if child is Control:
			child.mouse_filter=MOUSE_FILTER_IGNORE
			child.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.draw.connect(_effects)
	for i in 10:
		var b := Button.new()
		b.name="Stop%d"%i
		b.flat=true
		b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
		b.focus_mode=FOCUS_ALL
		for style in ["normal","disabled","focus","pressed","hover"]:
			b.add_theme_stylebox_override(style,StyleBoxEmpty.new())
		b.draw.connect(_stamp.bind(b,i))
		b.pressed.connect(node_picked.emit.bind(i))
		b.focus_entered.connect(b.queue_redraw)
		b.focus_exited.connect(b.queue_redraw)
		layer.add_child(b)

func _clear() -> void:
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

func _stamp(b: Button,i: int) -> void:
	if land.ink.is_empty(): return
	var p := b.size*0.5
	var final := i==9
	var stage := land.place*10+i+1
	var done := i<land.complete
	var tone := GREEN if done else GOLD if i==goal else Color("f5b09c") if final else Color("c2d0d5")
	var radius := p.x-6
	var fill := Color("17433d") if done else Color("542433") if final else DARK
	if i==goal:
		fill=Color("80552b")
	if final:
		for j in [-1,0,1]:
			b.draw_colored_polygon(PackedVector2Array([p+Vector2(j*11-6,-radius+3),p+Vector2(j*15,-radius-10+(5 if j!=0 else 0)),p+Vector2(j*11+6,-radius+3)]),tone)
	b.draw_circle(p,radius+4,Color("07141ede"),true,-1,true)
	b.draw_circle(p,radius+1,fill,true,-1,true)
	b.draw_arc(p,radius,0,TAU,40,tone,2,true)
	if b.has_focus() or i==target or b.is_hovered():
		b.draw_arc(p,radius+5,0,TAU,48,Color.WHITE if b.has_focus() else GOLD,2,true)
	var font := get_theme_font("font","Button")
	b.draw_string(font,p+Vector2(-radius,6),str((stage-1)%40+1),HORIZONTAL_ALIGNMENT_CENTER,2*radius,17,tone)

func chart(index: int, cleared: int, current: int, selected: int, start: int, team: Array) -> void:
	_clear()
	layer.show()
	goal=current-1-10*index
	target=selected-1-10*index
	land.setup(index,clampi(cleared-index*10,0,10))
	var stretch := land.stretch()
	for i in 10:
		var b := layer.get_child(i) as Button
		var d := clampf(76*stretch.x,44,58 if i==9 else 52)
		b.size=Vector2.ONE*d
		b.position=land.route[i]*stretch-b.size*0.5
		b.tooltip_text="Этап %d%s"%[(index%4)*10+i+1," · пройден" if i<land.complete else " · цель" if goal==i else ""]
		b.queue_redraw()
	if goal in range(10) or (goal==10 and land.complete==10):
		var last := mini(goal,9)
		var first := clampi(start-index*10-1,0,last) if start>0 else last
		path=PackedVector2Array()
		for j in range(first,last+1):
			path.append(land.route[j]*stretch+Vector2(0,-29))
		marching=path.size()>1
		elapsed=0.0
		for j in team.size():
			var actor: Node2D=(Knight if int(team[j])==1 else Ally).instantiate()
			pieces.add_child(actor)
			actor.scale=Vector2.ONE*clampf(stretch.x*0.85,0.52,0.94)
			actor.position=_map_position(path[0],j,team.size())
			if j==0: map_hero=actor
	overlay.queue_redraw()

# В начале дороги оставляем край карты свободным под задний ряд.
func _map_position(point: Vector2,index: int,count: int) -> Vector2:
	var front := maxf(point.x,24.0*count)
	return Vector2(front-index*24,point.y+index*4)

func play(row: Dictionary, enemy: Dictionary) -> void:
	_clear()
	layer.hide()
	replay=row
	var stage := int(replay.stage)
	land.setup((stage-1)/10,0,true)
	for j in replay.heroes.size():
		var h: Dictionary=replay.heroes[j]
		var unit: Node2D=(Knight if int(h.hero_id)==1 else Ally).instantiate()
		unit.set_blade(h.equipment.wide)
		unit.set_gear(h.equipment.chest,h.equipment.gloves,h.equipment.boots)
		unit.set_shapes(h.equipment.shapes)
		var position_on_field: Vector2=[Vector2(304,340),Vector2(154,265),Vector2(146,396)][j]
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
			source.move=(victim.anchor-source.anchor)*smoothstep(0.28,1.0,progress)*0.58
		elif e.kind=="interrupted" and e.action_id==source.action:
			source.move=Vector2.ZERO
			source.winding=false
			source.pose="idle"
			if e.reason=="stagger":
				source.hit=INTERRUPT_TEXT
				source.hit_index=i
				source.flash=maxf(0,1-age/INTERRUPT_TICKS)
		elif e.kind=="contact":
			if age<17 and source.hp>0:
				source.pose="strike"
				source.phase=age/17.0
				source.move=(victim.anchor-source.anchor)*0.59*(1-smoothstep(0.07,0.91,source.phase))
			if not e.has("hp"): continue
			var diff := _hit_delta(e,victim.hp)
			victim.hp=e.hp
			victim.shield=e.get("shield",victim.shield)
			if diff!=0 or e.hp<=0:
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
	for a: Dictionary in actors.values():
		a.unit.position=a.anchor+a.move
		if not a.friend: a.unit.shield=a.shield>0
		a.unit.pose(a.pose,a.phase,Vector2.RIGHT if a.friend else Vector2.LEFT)
		a.unit.modulate=Color.WHITE.lerp(Color("ffb890"),a.flash*0.61)
	overlay.queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree() or land.ink.is_empty(): return
	glow+=delta
	if not replay.is_empty():
		if not paused and frame<replay.ticks+25:
			frame=minf(replay.ticks+25,frame+delta*60*speed)
			_simulate()
	elif map_hero!=null:
		elapsed+=delta
		var step := minf(elapsed*5.2,path.size()-1)
		var k := floori(step)
		var next := path[mini(k+1,path.size()-1)]
		var tangent := Vector2(38*land.stretch().x,0.0)
		var point := path[k].bezier_interpolate(path[k]+tangent,next-tangent,next,step-k)
		marching=step<path.size()-1
		for j in pieces.get_child_count():
			var sprite=pieces.get_child(j)
			sprite.position=_map_position(point,j,pieces.get_child_count())
			sprite.pose("walk" if marching else "idle",fmod(elapsed*(3.3 if marching else 0.6),1.0),Vector2.RIGHT)
	if replay.is_empty() and glow-last_time>0.033:
		overlay.queue_redraw()
		last_time=glow

func _effects() -> void:
	if land.ink.is_empty(): return
	if replay.is_empty():
		if land.complete==10:
			var p := land.route[9]*land.stretch()+Vector2(0,-29)
			for j in 3:
				var phase := fmod(glow+j*0.45,1.35)/1.35
				overlay.draw_arc(p,7+phase*39,0,TAU,36,Color(GOLD,0.54*(1-phase)),1.6,true)
		for i in 34:
			var drift := Vector2(fposmod(i*187.0+glow*14,size.x),fposmod(i*91.0+(glow*20 if land.place>=16 else -glow*8),size.y))
			var color := Color(land.ink[2],0.44+0.28*sin(glow*2+i))
			match land.place/4:
				1:
					if drift.y>size.y*0.42: overlay.draw_line(drift,drift+Vector2(10,0),color,1.2,true)
				2: overlay.draw_line(drift,drift+Vector2(-1,4),color,1.3,true)
				3: overlay.draw_arc(drift,7,0.06,2.1,8,color,1.2,true)
				_: overlay.draw_circle(drift,1.2+0.6*sin(i+glow),color)
		if goal in range(10):
			var b := layer.get_child(goal) as Button
			overlay.draw_arc(b.position+b.size*0.5,b.size.x*0.5+4+3*sin(glow*3),0,TAU,48,Color(GOLD,0.8),2.2,true)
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
	return Rect2(a.anchor.x-w*0.5,a.anchor.y+9,w,8)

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

func _hit_delta(e: Dictionary,hp: int) -> int:
	return int(e.hp)-hp-int(e.get("shield_loss",0))

func _health(font: Font,id: int,hp: int,shield: int) -> Caption:
	var text := str(hp)
	if shield>0: text+=" +%d"%shield
	var label := _caption(font,id,text,false)
	label.box.position.y=roundf(_bar(actors[id]).end.y+3)
	return label

# Обходим запись в порядке событий один раз на размер поля. Ключ — индекс
# события, поэтому совпадающие числа, пропуск кадров и перемотка однозначны.
func _plan_hits() -> void:
	_paths.clear()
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
		if e.kind=="contact" and e.has("hp"):
			var id := int(e.victim_id)
			var delta := _hit_delta(e,hp[id])
			hp[id]=int(e.hp)
			shield[id]=int(e.get("shield",shield[id]))
			# Восстановление здоровья или щита не должно вытеснить летящее число.
			bounds[id]=bounds[id].merge(_health(font,id,hp[id],shield[id]).box)
			if delta==0 and e.hp>0: continue
			label=_caption(font,id,"%+d"%delta,true)
			label.duration=HIT_TICKS
		elif e.kind=="interrupted" and e.get("reason")=="stagger":
			label=_caption(font,int(e.actor_id),INTERRUPT_TEXT,true)
			label.duration=INTERRUPT_TICKS
		else: continue
		label.tick=int(e.tick)
		hits[i]=label
	for box in bounds.values(): blocked.append(box)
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

func _place_hits(group: Array[Caption],blocked: Array[Rect2],ceiling: float) -> void:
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
		wanted.size.y+=HIT_RISE
		label.path=_free_box(wanted,label.area,used)
		if not label.path.has_area():
			_stack(group,ceiling)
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
		var rise := route.size.y-label.box.size.y
		label.box.position=route.position+Vector2(0,roundf(rise*a.flash))
		result.append(label)
	return result
