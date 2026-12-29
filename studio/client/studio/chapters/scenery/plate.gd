extends RefCounted

# Дальний план и вырезанные силуэты учебной панорамы. Кисти используют
# одни координаты для статичных опор и для закреплённых на них деталей.
const Air := preload("air.gd")
const Trail := preload("../trail.gd")
const PALETTE := [
	["254e73","ecc496","708c9b","285463","102e3c","258e8b","99e5cb","ffe7b0"],
	["554763","ffbd83","ad7570","694853","312639","34606e","abb9b0","ffce80"],
	["317b9c","ffe3ae","bc8f83","b46f4c","5c4052","44b7b2","ffebc1","fff4d9"],
	["1a355a","e3d6c6","7a91b2","4f6689","1b2944","486b88","b4d9ec","f7fdff"],
	["100f32","b17a9d","67538a","353067","12142c","3d5892","74cfd6","ffd293"],
]
const INK := Color("10192b")
const METAL := Color("b77940")
const LAMP := Color("ffcf74")
const SILK := Color("b54a33")
var c: Node2D
var theme: int
var part: int
var zenith: Color
var mist: Color
var ridge: Color
var stone: Color
var shade: Color
var water: Color
var light: Color
var pale: Color
var rng := RandomNumberGenerator.new()


func _init(canvas: Node2D, index: int) -> void:
	c = canvas
	theme = index/4-5
	part = index%4
	rng.seed = 6727 + index * 821
	var colors: Array = PALETTE[theme]
	zenith = Color(colors[0]).darkened(part*0.065)
	mist = Color(colors[1]).lerp(Color(colors[2]),0.08*part)
	ridge = Color(colors[2])
	stone = Color(colors[3])
	shade = Color(colors[4])
	water = Color(colors[5])
	light = Color(colors[6])
	pale = Color(colors[7])


func _box(x: float, y: float, w: float, h: float, top: Color, bottom: Color) -> void:
	c.draw_polygon(PackedVector2Array([Vector2(x,y),Vector2(x+w,y),Vector2(x+w,y+h),Vector2(x,y+h)]),
			PackedColorArray([top,top,bottom,bottom]))


func _cut(coords: Array, top: Color, bottom: Color) -> void:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var a := INF
	var b := -INF
	for i in range(0,coords.size(),2):
		var p := Vector2(coords[i],coords[i+1])
		a = minf(a,p.y)
		b = maxf(b,p.y)
		points.append(p)
	for p in points: colors.append(top.lerp(bottom,(p.y-a)/maxf(0.01,b-a)))
	c.draw_polygon(points,colors)


func _line(a: Vector2, b: Vector2, tint: Color, width := 1.0) -> void:
	c.draw_line(a,b,tint,width,true)


func _beam(a: Vector2, b: Vector2, width: float, tint: Color) -> void:
	_line(a,b,shade,width+1.6)
	_line(a,b,tint,width)
	var n := (b-a).normalized().orthogonal()*width*0.34
	_line(a+n,b+n,tint.lightened(0.36),1.0)


func _span(a: Vector2, b: Vector2, sag: float, tint: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i in 17:
		var u := i/16.0
		points.append(a.lerp(b,u)+Vector2(0,4*u*(1-u)*sag))
	c.draw_polyline(points,tint,width,true)


func _peak(x: float, floor_y: float, w: float, h: float, tone: Color, snow: bool) -> void:
	var y := floor_y-h
	var left := x-w*0.63
	var right := x+w*0.44
	var crease := x-w*0.20
	_cut([x-w,floor_y,left,y+h*0.48,x-w*0.32,y+h*0.35,x,y,
			right,y+h*0.44,x+w*0.67,y+h*0.51,x+w,floor_y],tone,tone.lerp(mist,0.36))
	_cut([x,y,right,y+h*0.44,x+w*0.67,y+h*0.51,x+w,floor_y,x+w*0.23,floor_y,
			x+w*0.13,y+h*0.48,x+w*0.03,y+h*0.37],tone.darkened(0.34),tone)
	_cut([x,y,crease,y+h*0.54,left,floor_y,x-w*0.35,y+h*0.42],
			tone.lerp(pale,0.67),Color(mist,0.05))
	if snow:
		_cut([x-w*0.39,y+h*0.38,x,y,right,y+h*0.44,x+w*0.12,y+h*0.24,
				x+w*0.06,y+h*0.43,x-w*0.07,y+h*0.21,crease,y+h*0.39,x-w*0.24,y+h*0.31],
				pale,light)


func sky() -> void:
	_box(-26,-15,892,510,zenith,mist)
	var sun := Vector2(618-part*120,77+part*6)
	if theme == 4:
		for i in 95:
			var p := Vector2(rng.randf_range(-10,850),rng.randf_range(0,176))
			c.draw_circle(p,rng.randf_range(0.45,1.3),Color(pale,rng.randf_range(0.22,0.8)),true,-1,true)
	Air.pool(c,sun,Vector2(210,160),Color(pale,0.36))
	Air.pool(c,sun,Vector2(74,76),Color(pale,0.47))
	c.draw_circle(sun,21 if theme==4 else 26,pale,true,-1,true)
	if theme==4: c.draw_circle(sun+Vector2(9,-3),19,zenith.lightened(0.13),true,-1,true)
	for i in 14:
		var p := Vector2(rng.randf_range(-45,875),rng.randf_range(32,144))
		Air.pool(c,p,Vector2(110+36*cos(i*2.7),6+4*sin(i)),Color(mist,0.37))
	for row in 2:
		for i in 8:
			var x := i*143-65+rng.randf_range(-41,41)
			var h := rng.randf_range(49,114)
			if theme==3: h *= 1.55
			if theme==1 or theme==2: h *= 0.62
			_peak(x,205+row*23,128+rng.randf_range(0,75),h,
					ridge.lerp(mist,0.50 if row==0 else 0.11),theme in [0,3])
	_box(-26,165,892,60,Color(mist,0),Color(mist,0.51))
	_box(-26,225,892,260,mist.lerp(water,0.58),water)


func _pines(center: Vector2, h: float, tone: Color) -> void:
	_line(center,center-Vector2(0,h),shade,1.7)
	for i in 4:
		var y := center.y-h+i*0.18*h
		var x := center.x
		var w := h*(0.095+0.035*i)
		_cut([x-w,y+0.39*h,x,y,x+w,y+0.39*h,x,y+0.32*h],tone,tone.darkened(0.3))
		_cut([x-w,y+0.39*h,x,y,x-0.18*w,y+0.23*h],light if theme==3 else tone.lightened(0.27),tone)


func _cliff(x: float, y: float, w: float, h: float, tone: Color) -> void:
	c.draw_set_transform(Vector2(x,y))
	_cut([-w*0.55,0,-w*0.48,-h*0.61,-w*0.26,-h,w*0.05,-h*0.98,w*0.4,-h*0.69,
			w*0.5,-h*0.22,w*0.62,0],tone,shade)
	_cut([-w*0.47,-h*0.6,-w*0.26,-h,w*0.05,-h*0.98,-w*0.12,-h*0.75,-w*0.20,-h*0.21],
			tone.lerp(pale,0.54),tone)
	for i in 7:
		var at := w*(-0.39+0.13*i)
		var high := h*rng.randf_range(0.22,0.56)
		var d := rng.randf_range(-8,8)
		_cut([at-0.055*w,0,at+d,-high,at+0.044*w+d,-high-6,at+0.06*w,0],
				tone.lightened(0.06*i),shade)
	if theme==3:
		_cut([-w*0.48,-h*0.61,-w*0.26,-h,w*0.05,-h*0.98,w*0.4,-h*0.69,
				w*0.09,-h*0.79,w*0.01,-h*0.69,-w*0.18,-h*0.83],pale,light)
	c.draw_set_transform(Vector2.ZERO)


func _portico(x: float, y: float, size: float, round_top: bool) -> void:
	c.draw_set_transform(Vector2(x,y),0,Vector2.ONE*size)
	_box(-26,-56,52,56,stone,shade)
	_box(-29,-59,58,7,pale,METAL)
	_box(-28,-53,56,5,shade,stone)
	if round_top:
		c.draw_circle(Vector2(0,-60),25,shade,true,-1,true)
		_box(-26,-60,52,29,stone,shade)
		c.draw_arc(Vector2(0,-60),25,PI,TAU,32,LAMP,2.0,true)
		for i in range(-2,3):
			var pts := PackedVector2Array()
			for j in 10:
				var a := j*PI/18
				pts.append(Vector2(11*i*sin(a),-60-25*cos(a)))
			c.draw_polyline(pts,METAL,1.3,true)
		_line(Vector2(0,-85),Vector2(0,-104),pale,1.8)
		c.draw_circle(Vector2(0,-99),3.2,LAMP,true,-1,true)
	else:
		_cut([-34,-59,-6,-93,0,-103,6,-93,34,-59],stone,shade)
		_cut([-34,-59,0,-103,-6,-59],pale,light)
		_line(Vector2(-32,-58),Vector2(32,-58),pale,2.3)
	for side in [-1,1]:
		_box(side*22-3,-48,6,47,pale,stone)
		_box(side*22-5,-8,10,8,stone,shade)
		_box(side*13-2,-44,4,10,LAMP,METAL)
	c.draw_circle(Vector2(0,-24),9,shade)
	_box(-9,-24,18,24,shade,INK)
	c.draw_arc(Vector2(0,-24),10,PI,TAU,16,LAMP,1.8,true)
	Air.pool(c,Vector2(-13,-40),Vector2(18,15),Color("ffb94066"))
	c.draw_set_transform(Vector2.ZERO)


func _dock(x: float, y: float, k: float) -> void:
	c.draw_set_transform(Vector2(x,y),0,Vector2.ONE*k)
	for i in 5:
		var p := Vector2(i*27-54,0)
		_beam(p,p+Vector2(0,33),5.0,stone)
		_line(p,p+Vector2(27,27),shade,3.0)
	_beam(Vector2(-61,0),Vector2(62,0),8,stone)
	_beam(Vector2(-31,-84),Vector2(-31,0),8,stone)
	_beam(Vector2(-31,-18),Vector2(31,-75),6,stone)
	_beam(Vector2(-53,-61),Vector2(59,-82),6,stone)
	_span(Vector2(-32,-86),Vector2(59,-82),8,INK,1.6)
	c.draw_circle(Vector2(-30,-36),11,shade,true,-1,true)
	c.draw_arc(Vector2(-30,-36),10,0,TAU,24,METAL,3,true)
	for i in 4:
		var spoke := Vector2.from_angle(PI*i/4)*9
		_line(Vector2(-30,-36)-spoke,Vector2(-30,-36)+spoke,LAMP,1.1)
	c.draw_set_transform(Vector2.ZERO)


func _terraces() -> void:
	for level in 6:
		var x := 113.0+25.0*sin(part+level*1.6)
		var y := 153+level*14
		var w := 180+level*24
		for side in 2:
			var px := x if side==0 else 840.0-x
			_cut([px-w,y,px+w,y,px+w-17,y+14,px-w+9,y+19],pale,ridge)
			_cut([px-w+10,y-4,px+w-26,y-6,px+w,y,px-w,y+5],light,pale)
			_cut([px-0.8*w,y-2,px+0.77*w,y-4,px+0.89*w,y,px-0.6*w,y+2],water,light)
	for i in 6:
		var p := Vector2(323+i*37,183+16*sin(i*1.3))
		_line(p,p+Vector2(0,51),stone,6.0)
		_line(p-Vector2(5,0),p+Vector2(6,0),pale,5.0)


func _bridge() -> void:
	var a := Vector2(183,167)
	var b := Vector2(671,142)
	for p in [a,b]:
		_beam(p-Vector2(0,36),p+Vector2(0,37),9.0,stone)
		Air.pool(c,p-Vector2(0,32),Vector2(20,23),Color("ffc86d94"))
		c.draw_circle(p-Vector2(0,32),3.4,LAMP)
	_span(a,b,54,shade,9.0)
	_span(a-Vector2(0,27),b-Vector2(0,27),54,INK,2.2)
	_span(a-Vector2(0,4),b-Vector2(0,4),54,light,2.0)
	for j in 25:
		var u := j/24.0
		var p := a.lerp(b,u)+Vector2(0,216*u*(1-u))
		_line(p-Vector2(0,27),p,shade,1.4)


func horizon() -> void:
	var center := 195.0+part*144
	match theme:
		0:
			for i in 3:
				_cliff(44+114*i,239-13*i,165,156-29*i+part*9,stone)
				_cliff(823-98*i,231-5*i,151,192-48*i-part*8,stone)
			for i in 17:
				_pines(Vector2(91+i*11,151+i*3),17+5*sin(i),shade)
			_portico(760-part*51,188,0.78,false)
		1:
			for i in 8:
				var x := 42+101*i
				var h := rng.randf_range(42,105)
				_box(x,211-h,67,h,stone,shade)
				_cut([x-9,213-h,x+34,189-h,x+75,213-h],SILK,shade)
				for k in 4: _box(x+8+13*k,222-h,5,9,LAMP,METAL)
			_dock(center,204,1.5)
			_dock(720 if part<2 else 120,218,0.86)
		2:
			_terraces()
			for i in 4: _portico(87+i*223,146+8*sin(i),0.52 if i!=part else 1.05,true)
		3:
			_cliff(40,276,360,196,stone)
			_cliff(795,266,342,216,stone)
			_bridge()
			_portico(138,147,0.66 if part<2 else 1.08,false)
			_portico(732,131,0.78,false)
		4:
			for i in 12:
				var x := 26.0+73*i
				var h := rng.randf_range(0.62,1.62)
				_portico(x,229,h,true)
			_portico(center,228,1.94,true)
	Air.pool(c,Vector2(421,218),Vector2(551,34),Color(mist,0.37))


func _flag(p: Vector2, t: float) -> void:
	_line(p,p-Vector2(0,37),shade,2.1)
	var lean := 3.3*sin(1.43*t+p.x)
	var a := p-Vector2(0,36)
	c.draw_set_transform(a)
	_cut([0,0,14,-3,36,lean,29,6+lean,35,13+lean,12,10,0,14],Color("f79859"),SILK)
	_line(Vector2(0,1),Vector2(14,-2),LAMP,1.7)
	c.draw_set_transform(Vector2.ZERO)


func motion(t: float, still: bool) -> void:
	if still: t = 0.0
	var center := 195.0+part*144
	match theme:
		0:
			for i in 2:
				var x := 276+part*15+i*19
				var y := 144+21*i
				_box(x,y,10,215-y,Color(light,0.81),Color(pale,0.26))
				for j in 3:
					var v := fposmod(t*28+18*j,205-y)
					_line(Vector2(x+2+j*3,y+v),Vector2(x+3+j*3,y+v+8),Color(pale,0.82),1.3)
				Air.pool(c,Vector2(x,217),Vector2(39,14),Color("d4f7eab9"))
		1:
			var tip := Vector2(center+88.5,81)
			var box := tip+Vector2(5*sin(t*0.84),56+6*sin(0.62*t))
			_line(tip,box,INK,2.4)
			_line(box,box+Vector2(-15,12),INK,1.5)
			_line(box,box+Vector2(15,12),INK,1.5)
			_box(box.x-17,box.y+11,34,25,METAL,shade)
			_beam(box+Vector2(-16,12),box+Vector2(16,35),2.3,METAL)
		2:
			for i in 6: _flag(Vector2(323+i*37,183+16*sin(i*1.3)),t+i*0.14)
		3:
			_flag(Vector2(183,136),t)
			_flag(Vector2(671,111),t+0.36)
		4:
			var pivot := Vector2(center,79)
			Air.pool(c,pivot,Vector2(67,66),Color("ffb06352"))
			for i in 3:
				c.draw_set_transform(pivot,0.31*t+i*PI/3,Vector2(1,0.49))
				c.draw_arc(Vector2.ZERO,60+i*6,0,TAU,64,LAMP if i==0 else METAL,2.1,true)
				var p := Vector2.from_angle(0.43*t+i)*(60+i*6)
				c.draw_circle(p,4,pale,true,-1,true)
			c.draw_set_transform(Vector2.ZERO)
			c.draw_circle(pivot,10,LAMP,true,-1,true)


func route(path: Trail) -> void:
	var points := path.curve.get_baked_points()
	var bank := PackedVector2Array([Vector2(-26,246)])
	for i in range(0,points.size(),3): bank.append(points[i]-Vector2(0,39+7*cos(i*0.53)))
	if path.stops[0].x>path.stops[-1].x:
		bank.remove_at(0)
		bank.reverse()
		bank.insert(0,Vector2(-26,246))
	bank.append_array(PackedVector2Array([Vector2(862,251),Vector2(862,378),Vector2(-26,378)]))
	c.draw_colored_polygon(bank,stone)
	_box(-26,306,894,76,Color(shade,0.0),shade)
	_box(-26,378,894,118,water,shade)
	var trail := stone.lerp(pale,0.52)
	c.draw_polyline(points,shade,54,true)
	c.draw_polyline(points,trail.darkened(0.34),46,true)
	c.draw_polyline(points,trail,36,true)
	for j in range(0,points.size()-2,7):
		var at := points[j]
		var normal := (points[j+2]-at).normalized().orthogonal()
		_line(at-normal*17,at+normal*17,Color(shade,0.36),1.5)
		var offset := at+normal*(26+6*cos(j))
		c.draw_circle(offset,2.0+(j%4),Color(shade,0.46),true,-1,true)
	for i in path.stops.size():
		var p := path.stops[i]
		c.draw_circle(p,14,shade,true,-1,true)
		c.draw_circle(p,11,stone,true,-1,true)
		c.draw_arc(p,11,0,TAU,28,LAMP if i==4 else light,1.8,true)
		c.draw_circle(p,5,LAMP if i==4 else shade,true,-1,true)


func edge() -> void:
	for i in 12:
		var x := i*81.0-16
		var h := 39+26*sin(i*0.87+part)
		_cliff(x,508,118,h+52 if i<2 or i>8 else h,shade)
	if theme in [0,3]:
		for i in 9:
			_pines(Vector2(4+i*17,456+12*sin(i)),rng.randf_range(54,133),shade)
			_pines(Vector2(844-i*14,466),rng.randf_range(42,114),shade)
	elif theme==1:
		_span(Vector2(-12,378),Vector2(172,431),41,shade,5.3)
		for x in [24,168,751,801]: _beam(Vector2(x,478),Vector2(x,395+36*sin(x)),16,stone)
	elif theme==2:
		for x in [41,123,705,799]:
			_box(x-13,385,26,104,ridge,shade)
			_box(x-19,374,38,12,pale,stone)
	elif theme==4:
		for x in [28,98,746,812]:
			_portico(x,502,1.0,true)
	_box(-25,417,890,81,Color(INK,0),Color(INK,0.82))
