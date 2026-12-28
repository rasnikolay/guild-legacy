extends Control

# Панорама остаётся в списке команд CanvasItem между сменами участка.
# Единицы художника — поле 840 × 480. Та же геометрия задаёт путь и кнопки.
const PALETTES := [
	["284964","ffd69b","fdd77f","667e76","416558","254438","d7b76a","548e99","142e2c"],
	["183954","f2bca8","fff3c8","527d92","3a675f","214657","e0bd88","258497","0c2537"],
	["3a253c","ee925a","ffcf77","935355","653c45","492c39","d78042","e35a26","23192b"],
	["3c467b","fccabc","fff0be","877baa","4c7f87","2c505c","efd389","96cbd3","1c2847"],
	["152951","92dce3","e2fffc","718fbc","47689b","294669","b6e4ff","3c8cb7","142743"]
]
const RIVER := [
	[56,78,78,57,79,63,38,33,59,45], [73,55,50,73,71,41,38,63,56,35],
	[57,76,68,39,51,74,60,44,65,58], [76,54,49,71,55,38,61,73,52,36],
	[68,79,63,48,69,76,57,36,49,66], [77,58,66,79,55,40,67,61,41,34],
	[51,68,76,54,38,56,72,48,34,52], [74,56,67,78,54,40,61,66,45,33],
	[60,44,63,74,51,38,55,77,64,40], [76,62,38,51,72,76,54,43,61,48],
	[63,77,62,44,61,75,58,38,50,70], [76,51,42,70,72,55,34,55,68,49],
	[72,50,57,75,57,40,63,71,54,38], [55,71,60,40,56,74,58,37,48,68],
	[77,52,37,60,74,50,42,67,59,36], [76,64,45,64,78,56,34,55,61,35],
	[56,77,67,43,58,72,52,40,63,47], [71,49,64,76,51,34,51,73,57,38],
	[58,43,62,76,56,39,62,77,62,42], [74,62,44,59,72,55,37,62,52,35]
]
const FAR := [670,148,340,715,632,162,700,683,164,338,694,440,146,682,308,703,652,174,334,705]
var place := 0
var complete := 0
var battle := false
var route := PackedVector2Array()
var ink: Array[Color] = []
var rng := RandomNumberGenerator.new()

func setup(index: int, victories: int, fighting := false) -> void:
	place = index
	complete = victories
	battle = fighting
	ink.clear()
	for html: String in PALETTES[index / 4]:
		ink.append(Color(html))
	route.clear()
	for i in 10:
		var y := 4.65 * float(RIVER[index][i])
		var x := 51.0 + 81.5 * i
		if size.x<520:
			# В узкой панораме соседние этапы расходятся по высоте.
			# Дорога, фигуры и области нажатия следуют одной линии.
			x=69.0+78.0*i
			y=clampf(y,152.0,352.0)
			if i>0:
				var previous := route[i-1].y
				if absf(y-previous)<72:
					var direction := 1 if y>=previous else -1
					if previous+direction*72>352 or previous+direction*72<152:
						direction=-direction
					y=previous+direction*72
		route.append(Vector2(x,y))
	queue_redraw()

func _poly(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)

func _grad(box: Rect2, top: Color, bottom: Color) -> void:
	var a := box.position
	var b := box.end
	draw_polygon(PackedVector2Array([a, Vector2(b.x,a.y), b, Vector2(a.x,b.y)]),
			PackedColorArray([top,top,bottom,bottom]))

func _line(a: Vector2, b: Vector2, color: Color, width := 1.0) -> void:
	draw_line(a,b,color,width,true)

func _oval(p: Vector2, w: float, h: float, color: Color) -> void:
	# Форма строится в местных координатах, без смены матрицы холста.
	var points := PackedVector2Array()
	for i in 18:
		points.append(p + Vector2(cos(i*TAU/18.0)*w, sin(i*TAU/18.0)*h))
	draw_colored_polygon(points,color)

func _sky() -> void:
	_grad(Rect2(0,0,840,235),ink[0],ink[1])
	var sun := Vector2(193 + (place * 181) % 481,78 + place%3*13)
	if place >= 16:
		for i in 64:
			var x := 80 + 10*i
			var y := 55 + 23*sin(i*0.14)
			_grad(Rect2(x,y-63,10,82),Color("70ffdf00"),Color("70ffdf25"))
	for radius in [158,112,81,62,46,36,30]:
		draw_circle(sun,radius,Color(ink[2],0.07),true,-1,true)
	draw_circle(sun,24,ink[2],true,-1,true)
	for i in 21:
		var p := Vector2(rng.randf_range(0,840),rng.randf_range(40,132))
		_oval(p,rng.randf_range(20,104),rng.randf_range(1,7),Color(ink[1],0.17))
	for i in 5:
		var a := sun+Vector2(70+i*11,12+sin(i)*10)
		draw_polyline(PackedVector2Array([a+Vector2(-6,-3),a,a+Vector2(4,-4)]),Color(ink[8],0.76),1.6,true)

func _crag(x: float, y: float, w: float, h: float, tone: Color, snowy: bool) -> void:
	var a := Vector2(x-w,y)
	var b := Vector2(x,y-h)
	var c := Vector2(x+w,y)
	var d := Vector2(x-w*0.17,y-h*0.42)
	_poly([a,b,d,c],tone)
	_poly([b,c,d],tone.lerp(ink[8],0.32))
	_poly([b,d,Vector2(x-w*0.81,y)],tone.lightened(0.06))
	if snowy:
		_poly([b,a.lerp(b,0.64),b+Vector2(0,h*0.23),d.lerp(b,0.38),b+Vector2(w*0.12,h*0.16),b.lerp(c,0.37)],ink[2].lerp(tone,0.33))

func _ridge(level: float, phase: float, high: float, tone: Color) -> void:
	var points := PackedVector2Array([Vector2(-8,490)])
	for j in 87:
		var x := float(j*10-8)
		var y := level+high*(sin(phase+x/118.0)+0.4*cos(x/54.0+2.7*phase))+rng.randf_range(-4,4)
		points.append(Vector2(x,y))
	points.append(Vector2(852,490))
	draw_colored_polygon(points,tone)

func _river(path: Array, width: float) -> void:
	var points := PackedVector2Array(path)
	for edge in [[ink[8],width+14],[ink[6],width+4],[ink[7].darkened(0.22),width],[ink[7],width*0.85]]:
		draw_polyline(points,edge[0],edge[1],true)
	for i in 100:
		var j := rng.randi_range(0,path.size()-2)
		var p := points[j].lerp(points[j+1],rng.randf())+Vector2(rng.randf_range(-width,width)*0.28,0)
		_line(p,p+Vector2(rng.randf_range(2,18),0),Color(ink[2],rng.randf_range(0.12,0.53)))

func _pine(p: Vector2, s: float, dark := false) -> void:
	var tone := ink[8] if dark else ink[5].lerp(ink[8],rng.randf())
	_line(p,p-Vector2(0,24)*s,tone,maxf(1,2*s))
	for j in 3:
		var w := (11-j*2)*s
		var b := p-Vector2(0,6+j*8)*s
		var peak := b-Vector2(0,19)*s
		_poly([b-Vector2(w,0),peak,b+Vector2(w,0)],tone)
		_poly([b-Vector2(w,0),peak,b-Vector2(s,2*s)],tone.lerp(ink[6],0.25 if place<16 else 0.62))

func _tower(p: Vector2, s: float, lit: bool) -> void:
	var m := ink[5].lerp(ink[6],0.35)
	_poly([p+Vector2(-16,0)*s,p+Vector2(-10,-54)*s,p+Vector2(10,-54)*s,p+Vector2(16,0)*s],m)
	_poly([p,p+Vector2(2,-54)*s,p+Vector2(10,-54)*s,p+Vector2(16,0)*s],ink[8])
	for j in 3:
		_line(p+Vector2(-5,-41+j*14)*s,p+Vector2(-5,-35+j*14)*s,ink[2] if lit else ink[8],3*s)
	_line(p+Vector2(-14,-52)*s,p+Vector2(14,-52)*s,ink[6],4*s)
	_poly([p+Vector2(-17,-54)*s,p+Vector2(0,-83)*s,p+Vector2(17,-54)*s],ink[8])
	_poly([p+Vector2(-17,-54)*s,p+Vector2(0,-83)*s,p+Vector2(0,-54)*s],ink[6].darkened(0.19))
	if lit:
		_line(p+Vector2(0,-81)*s,p+Vector2(0,-103)*s,ink[2],1.7)
		_poly([p+Vector2(0,-103)*s,p+Vector2(24,-99)*s,p+Vector2(0,-92)*s],Color("f7ce75"))

func _spire(p: Vector2,s: float,lit: bool) -> void:
	match place/4:
		0,4:
			for i in [-2,2,-1,1,0]:
				_tower(p+Vector2(i*22,-4*abs(i))*s,(1.6-abs(i)*0.42)*s,lit)
		1:
			_tower(p,1.42*s,lit)
			var lens := p-Vector2(0,76)*s
			if lit:
				_poly([lens,lens+Vector2(-370,-60)*s,lens+Vector2(-370,28)*s],Color(ink[2],0.25))
			for j in [31,23,17,11,7]:
				draw_circle(lens,j*s,Color(ink[2],0.16 if j>8 else 1.0))
		2:
			_poly([p+Vector2(-109,0)*s,p+Vector2(-26,-98)*s,p+Vector2(16,-98)*s,p+Vector2(88,0)*s],ink[5])
			for i in 7:
				var c := p+Vector2(-8,-98)*s
				draw_polyline(PackedVector2Array([c,c+Vector2((i-3)*7,25)*s,c+Vector2((i-3)*16,78)*s]),ink[7],s*2,true)
				_oval(c+Vector2(sin(i)*12,-i*9)*s,(16+i*3)*s,11*s,Color(ink[8],0.41))
		3:
			for i in [-2,-1,0,1,2]:
				_line(p+Vector2(i*20,0)*s,p+Vector2(i*20,-70)*s,ink[6],6*s)
			_poly([p+Vector2(-64,-66)*s,p+Vector2(0,-107)*s,p+Vector2(64,-66)*s],ink[2])
			draw_arc(p-Vector2(0,84)*s,s*46,0,TAU,48,ink[2],s*2,true)

func _bridge(a: Vector2,b: Vector2,stones: int) -> void:
	for i in stones:
		var t := float(i)/(stones-1)
		var p := a.lerp(b,t)
		var board := p+Vector2(0,sin(PI*t)*19)
		_line(board-Vector2(0,9),board+Vector2(0,9),ink[8],(b-a).length()/stones+1)
		_line(board-Vector2(0,8),board+Vector2(0,7),ink[6],(b-a).length()/stones-2)
		if i%4==0:
			_line(board+Vector2(0,9),board-Vector2(0,24),ink[8],3)
	for j in [-17,8]:
		_line(a+Vector2(0,j),a.lerp(b,0.5)+Vector2(0,j+18),ink[8],2)
		_line(a.lerp(b,0.5)+Vector2(0,j+18),b+Vector2(0,j),ink[8],2)

func _ship(p: Vector2,s: float,broken: bool) -> void:
	_poly([p+Vector2(-48,-24)*s,p+Vector2(45,-25)*s,p+Vector2(23,0)*s,p+Vector2(-29,0)*s],ink[8])
	_line(p+Vector2(-44,-19)*s,p+Vector2(37,-19)*s,ink[6],2*s)
	for i in 2:
		var mast := p+Vector2(i*28-16,-22)*s
		var tip := mast+Vector2(23 if broken else 0,-70+i*14)*s
		_line(mast,tip,ink[8],3*s)
		_poly([tip,mast+Vector2(-23,-4)*s,mast+Vector2(5,-9)*s],ink[2].lerp(ink[4],i*0.43))

func _island(p: Vector2,w: float,drop: float) -> void:
	_poly([p-Vector2(w,0),p+Vector2(w,0),p+Vector2(w*0.3,drop*0.57),p+Vector2(-w*0.14,drop)],ink[8])
	_poly([p-Vector2(w,0),p-Vector2(4,0),p+Vector2(-w*0.14,drop)],ink[5])
	_oval(p,w,w*0.22,ink[4])
	_oval(p-Vector2(4,4),w*0.94,w*0.18,ink[6].lerp(ink[4],0.65))

func _scene() -> void:
	var p := Vector2(FAR[place],192)
	if place%4!=3:
		_spire(Vector2(536+place%3*70,150),0.38,complete==10)
	_ridge(205,place*2.7,30,ink[4])
	if place in [4,5,6,7,17,18]:
		_grad(Rect2(0,177,840,315),ink[7].lightened(0.24),ink[7].darkened(0.48))
		for i in 156:
			var start := Vector2(rng.randf_range(0,840),rng.randf_range(181,430))
			_line(start,start+Vector2(rng.randf_range(3,36),0),Color(ink[2],rng.randf_range(0.12,0.43)),1.6)
		_ridge(358,place*0.91,61,ink[5])
	elif place in [12,13,14,15]:
		_grad(Rect2(0,180,840,320),ink[1],ink[0])
		for j in 8:
			_island(Vector2(j*123,190+63*sin(j+place)),rng.randf_range(35,83),rng.randf_range(80,165))
		for j in [1,4,7,9]:
			_island(route[j]+Vector2(0,24),96,150)
	else:
		_ridge(278,1.3*place,57,ink[5])
		for i in 114:
			var t := Vector2(rng.randf_range(-10,860),rng.randf_range(238,457))
			_oval(t,rng.randf_range(4,49),rng.randf_range(1,10),Color(ink[6],rng.randf_range(0.02,0.12)))
	match place:
		0:
			_river([Vector2(515,192),Vector2(390,260),Vector2(450,334),Vector2(170,518)],68)
			for i in 7:
				_oval(Vector2(396+i*14,289+5*cos(i)),8,5,ink[2].lerp(ink[4],0.5))
			for j in 8:
				_pine(p+Vector2(10*j,j*4),1.2+j%3*0.6)
		1:
			_river([Vector2(222,168),Vector2(479,300),Vector2(490,510)],62)
			_bridge(Vector2(310,215),Vector2(475,250),14)
			_tower(p,1.4,false)
			var hub := p-Vector2(0,76)
			for i in 4:
				var a := Vector2(0,-68).rotated(i*PI*0.5-0.7)
				_line(hub,hub+a,ink[8],5)
				_poly([hub+a,hub+a*0.25,hub+a*0.4+a.orthogonal()*0.16,hub+a+a.orthogonal()*0.23],ink[2])
			draw_circle(hub,7,ink[8])
		2:
			for i in 21:
				_oval(Vector2(i*46,270+sin(i)*51),51,21,Color("94618099"))
			for i in 12:
				var stone := p+Vector2(136*cos(i*TAU/12),39*sin(i*TAU/12))
				_line(stone,stone-Vector2(0,45+i%3*9),ink[8],17)
				_line(stone-Vector2(7,0),stone-Vector2(7,45+i%3*9),ink[6],4)
			draw_arc(p,66,0,TAU,48,Color(ink[2],0.6),2,true)
		3:
			for i in 15:
				_line(Vector2(360+i*34,255-i*2),Vector2(360+i*34,179-i*2),ink[5],38)
				_line(Vector2(360+i*34,182-i*2),Vector2(360+i*34,172-i*2),ink[6],22)
			_spire(p,1.14,complete==10)
		4:
			_ship(Vector2(247,223),0.78,false)
			_ship(p+Vector2(6,84),1.74,true)
			_ship(Vector2(501,323),0.66,true)
		5:
			for j in 6:
				var hut := Vector2(70+j*87,267+34*sin(j))
				for i in [-1,1]:
					_line(hut+Vector2(i*14,0),hut+Vector2(i*14,-57),ink[8],5)
				_tower(hut-Vector2(0,46),0.7,complete==10)
			_bridge(Vector2(374,212),Vector2(775,311),31)
		6:
			for i in 15:
				var a := Vector2(420,285)+Vector2(415*cos(PI*i/14),-226*sin(PI*i/14))
				_oval(a,88,49+i%3*12,ink[8])
				_crag(a.x,a.y,22,-91,ink[5],false)
			for i in 9:
				_crag(i*104,360,51,60+71*cos(i*0.8),ink[5],false)
		7:
			_island(p+Vector2(0,21),128,186)
			_spire(p,1.31,complete==10)
			_ship(Vector2(175,256),1.06,false)
		8:
			for i in 7:
				_oval(Vector2(388,249+i*14),339-i*41,91-i*10,ink[4].lerp(ink[8],i/7.0))
				draw_arc(Vector2(388,249+i*14),89-i*10,0.0,PI,28,ink[6],1.3,true)
			_tower(p,1.15,false)
			_bridge(Vector2(116,214),Vector2(451,333),22)
		9:
			_river([Vector2(414,180),Vector2(355,301),Vector2(535,510)],105)
			for x in [188,613]:
				_crag(x,296,145,206,ink[5],false)
			_bridge(Vector2(185,154),Vector2(618,158),36)
		10:
			for i in 6:
				var tip := Vector2(421+i*62,148-57*sin(i*1.6))
				_line(tip,tip+Vector2(0,174),ink[8],32)
				_line(tip,tip+Vector2(0,144),ink[5],16)
				_oval(tip,19,6,ink[7])
				_oval(tip-Vector2(0,26),24,23,Color(ink[8],0.58))
			_river([Vector2(645,264),Vector2(360,337),Vector2(259,513)],37)
		11:
			_spire(Vector2(424,260),1.78,complete==10)
			for i in [-1,1]:
				_river([Vector2(421+i*68,216),Vector2(411+i*107,307),Vector2(415+i*261,516)],39)
		12:
			for i in 9:
				var q := Vector2(54+90*i,195+sin(i)*34)
				_island(q,62,107)
				_pine(q,1.6)
				_grad(Rect2(q.x,q.y+8,12,123),Color(ink[2],0.8),Color(ink[7],0.0))
		13:
			for i in 4:
				var bowl := Vector2(106+i*164,183-64*sin(i))
				_island(bowl,86,66)
				_oval(bowl,72,18,ink[7])
				_grad(Rect2(bowl.x-18,bowl.y+12,32,220),ink[7],Color(ink[7],0.03))
		14:
			_island(p,148,165)
			_spire(p,1.0,complete==10)
			for side in [-1,1]:
				for i in 6:
					_line(p+Vector2(side*42,-9-i*5),p+Vector2(side*(113+14*i),-34-i*18),ink[2],9)
		15:
			for i in 13:
				var stair := Vector2(67+i*53,342-i*16)
				_line(stair,stair+Vector2(55,0),ink[6],14)
			_spire(p-Vector2(0,36),1.03,complete==10)
		16:
			_river([Vector2(175,192),Vector2(392,225),Vector2(277,282),Vector2(628,393),Vector2(557,500)],71)
			for i in 11:
				_crag(480+i*35,233,38,108+62*sin(i),ink[7],true)
		17:
			_ship(p+Vector2(133,75),1.25,false)
			_bridge(Vector2(448,205),Vector2(762,211),27)
			for j in 5:
				_tower(Vector2(523+49*j,190),0.82+j*0.11,complete==10)
		18:
			for i in 6:
				_crag(115+i*124,182,89,87+35*sin(i),ink[4],true)
				_crag(115+i*124,183,89,-72-29*sin(i),Color(ink[4],0.4),false)
			for i in 8:
				_oval(Vector2(i*117,287+18*sin(i)),73,13,ink[2])
		19:
			for x in [410,542,765,814]:
				_crag(x,244,102,197+42*cos(x),ink[5],true)
			_spire(p,1.31,complete==10)
	# На новом участке за плечом остаётся знакомый силуэт предыдущего.
	if place%4!=0:
		_memory()
	if place<4 or place>=16:
		for i in 38:
			_pine(Vector2(i*24,364+sin(i*0.56+place)*34),rng.randf_range(0.35,1.04))
	for j in 18:
		var x := j*54
		if place<4 or place>=16:
			_pine(Vector2(x,473),rng.randf_range(1.0,2.4),true)
		else:
			_crag(x,480,63,rng.randf_range(47,103),ink[8],false)

func _memory() -> void:
	var p := Vector2(89,191)
	_island(p,70,69)
	match place-1:
		0,12:
			for i in 4:
				_pine(p+Vector2(-32+i*21,2),1.2+i%2*0.4)
		1:
			_tower(p,0.83,false)
			for i in 4:
				var center := p-Vector2(0,44)
				_line(center,center+Vector2.UP.rotated(0.65+PI*i/2)*41,ink[2],4)
		2:
			for i in 7:
				var base := p+Vector2(45*cos(i),7*sin(i))
				_line(base,base-Vector2(0,22),ink[8],7)
		4,17:
			_ship(p,0.89,place==5)
		5,10:
			for i in [-1,0,1]:
				_tower(p+Vector2(i*28,-11),0.54,false)
		6,16:
			for i in 4: _crag(42+i*27,192,24,33+i*7,ink[5],place>16)
		8,13,18:
			for i in 3:
				_oval(p-Vector2(0,8*i),45-i*6,10,ink[7])
				_oval(p-Vector2(0,8*i+2),37-i*6,8,ink[4])
		9:
			_bridge(p-Vector2(82,30),p+Vector2(63,-18),15)
		14:
			_spire(p,0.56,true)
	_line(p+Vector2(53,0),p+Vector2(53,-42),ink[8],2)
	_poly([p+Vector2(53,-41),p+Vector2(72,-36),p+Vector2(53,-28)],Color("ffd57e"))

func stretch() -> Vector2:
	return size/Vector2(840,480)

func _road() -> void:
	var curve := Curve2D.new()
	for i in route.size():
		var tangent := Vector2(38,0)
		curve.add_point(route[i],-tangent,tangent)
	if place>0:
		var start := route[0]-Vector2(68,26)
		_line(start,route[0],ink[8],12)
		_line(start,route[0],ink[6],7)
	var way := curve.get_baked_points()
	for edge in [[Color("0a141987"),22],[Color("201c1a"),13],[Color("917357"),9]]:
		draw_polyline(way,edge[0],edge[1],true)
	for i in range(0,way.size(),3):
		var done := complete>0 and way[i].x<=route[complete-1].x
		draw_circle(way[i],3.1 if done else 2.2,Color("ffdc87") if done else Color("f6e1bb"))
	if complete==10:
		_line(route[9],Vector2(856,route[9].y-26),Color("ffda86"),6)
		for j in [0,4,8]:
			var p := route[j]+Vector2(27,-28)
			_line(p+Vector2(0,32),p-Vector2(0,18),ink[8],4)
			_poly([p-Vector2(0,18),p+Vector2(19,-13),p+Vector2(0,-4)],Color("ffd57e"))

func _draw() -> void:
	if ink.is_empty() or size.x<=0: return
	rng.seed=912751+place*783
	draw_set_transform(Vector2.ZERO,0,stretch())
	_sky()
	for i in 13:
		var h := rng.randf_range(42,105) if place<16 else rng.randf_range(87,152)
		_crag(i*71,187,115,h,ink[3],place>=16)
	_scene()
	if battle:
		_grad(Rect2(0,188,840,292),Color(ink[8],0.27),ink[8])
		_oval(Vector2(417,334),376,74,Color(ink[6],0.24))
	else:
		_road()
	_grad(Rect2(0,0,840,100),Color("061422eb"),Color("06142200"))
	_grad(Rect2(0,374,840,106),Color("06142200"),Color("061422ef"))
