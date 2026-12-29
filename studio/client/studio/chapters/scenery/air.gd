extends RefCounted

# Привязка света и нижнего отражения к рисункам в координатах 840 × 480.
# Четыре ракурса каждой среды сохраняют свои точки даже при смене масштаба.
const SOURCES := [
	Vector2(441,129),Vector2(483,55),Vector2(147,55),Vector2(273,55),
	Vector2(231,55),Vector2(525,55),Vector2(525,129),Vector2(273,55),
	Vector2(483,92),Vector2(567,55),Vector2(189,55),Vector2(105,129),
	Vector2(147,129),Vector2(231,55),Vector2(147,92),Vector2(735,129),
	Vector2(483,55),Vector2(105,55),Vector2(315,129),Vector2(735,92),
]
const LOW := [
	Vector2(441,351),Vector2(525,388),Vector2(315,388),Vector2(525,388),
	Vector2(189,351),Vector2(693,388),Vector2(525,314),Vector2(651,314),
	Vector2(189,314),Vector2(315,314),Vector2(567,388),Vector2(651,388),
	Vector2(483,351),Vector2(105,351),Vector2(189,277),Vector2(609,314),
	Vector2(357,277),Vector2(483,351),Vector2(567,388),Vector2(735,388),
]
const LEFT := [false,false,true,true,true,true,true,true,false,false,true,false,
		false,true,false,true,false,false,true,true]
static var _light: GradientTexture2D


static func pool(c: CanvasItem, at: Vector2, radius: Vector2, tint: Color) -> void:
	if not _light:
		_light = GradientTexture2D.new()
		_light.width = 128
		_light.height = 128
		_light.fill = GradientTexture2D.FILL_RADIAL
		_light.fill_from = Vector2(0.5,0.5)
		_light.fill_to = Vector2(1.0,0.5)
		_light.gradient = Gradient.new()
		_light.gradient.offsets = PackedFloat32Array([0.0,0.38,1.0])
		_light.gradient.colors = PackedColorArray([Color.WHITE,Color("ffffff9c"),Color("ffffff00")])
	c.draw_texture_rect(_light,Rect2(at-radius,radius*2.0),false,tint)


static func _wing(c: CanvasItem, p: Vector2, span: float, flap: float, bank: float, ink: Color) -> void:
	for side in [-1,1]:
		var elbow := Vector2(side*0.52,flap*0.31-0.18+bank*side)*span
		var tip := Vector2(side,flap*0.74+0.08+bank*side)*span
		var tail := Vector2(-0.05,0.15)*span
		c.draw_colored_polygon(PackedVector2Array([p,p+elbow,p+tip,p+elbow+Vector2.DOWN*span*0.14,p+tail]),ink)
	c.draw_line(p-Vector2(span*0.18,0),p+Vector2(span*0.25,0),ink,span*0.16,true)


static func _flight(c: CanvasItem, part: int, t: float, white: bool, back: bool) -> void:
	var center := fposmod(t*28.0+part*167+135,1090.0)-115.0
	for i in 3:
		var wave := sin(0.65*t+1.4*i)
		var x := center-i*36.0
		var y := 87.0+10.0*part+wave*7.0+(14.0 if i==1 else -6.0)
		var size := 12.0-i*2.25
		var tone := Color("fff4dbdc") if white else Color("20232ad6")
		_wing(c,Vector2(840-x if back else x,y),size,sin(t*4.1-i)*0.65,0.14*wave,tone)


static func _fog(c: CanvasItem, p: Vector2, time: float, tone: Color, lift: float) -> void:
	# Непрерывный шлейф расширяется и теряет плотность по мере подъёма.
	for i in 7:
		var u := fposmod(i/7.0+time*0.105,1.0)
		var x := u*(28+19*sin(time*0.7-u*4.3))
		var opacity := sin(PI*u)
		pool(c,p+Vector2(x,-u*lift),Vector2(13+57*u,16+18*u),Color(tone,tone.a*opacity))


static func _surf(c: CanvasItem, p: Vector2, t: float, tone: Color, spread: float) -> void:
	for i in 9:
		var u := fposmod(t*0.18+i*0.37,1.0)
		var center := p+Vector2(sin(29.0*i+t*0.34)*spread, (i%3)*13.0+u*13.0-19.0)
		var length := (9.0+8.0*sin(21.3*i)+12.0*u)*sin(PI*u)
		var end := Vector2(length,-1.2*sin(17.0*i))
		var ink := Color(tone,tone.a*sin(PI*u))
		c.draw_line(center-end,center-Vector2.RIGHT*1.5,ink,1.3,true)
		c.draw_line(center+Vector2.RIGHT,center+end*0.44,ink,0.9,true)


static func _veil(c: CanvasItem, t: float, part: int) -> void:
	for layer in 2:
		var previous := Vector2.ZERO
		var bottom := Vector2.ZERO
		var old := Color.TRANSPARENT
		for i in 41:
			var u := i/40.0
			var wave := sin(u*11+part+t*0.21+layer*0.33)
			var base := Vector2(u*868-14,84+part*6+wave*21+12*sin(u*19-t*0.27))
			# Параллельные боковые рёбра не перекрещиваются даже там,
			# где верхняя кромка движется быстрее нижней.
			var peak := base-Vector2(0.24,1.0)*(38+25*sin(u*14.0+layer+t*0.42))
			var tint := Color("89ffdf") if layer==0 else Color("bdacff")
			tint.a = (0.13+0.12*wave)*sin(PI*u)
			if i:
				c.draw_polygon(PackedVector2Array([previous,peak,base,bottom]),
						PackedColorArray([Color(old,0),Color(tint,0),tint,old]))
			previous = peak
			bottom = base
			old = tint


static func _leaf(c: CanvasItem, a: Vector2, b: Vector2, width: float, tone: Color) -> void:
	var side := (b-a).normalized().orthogonal()*width
	var mid := a.lerp(b,0.48)
	c.draw_colored_polygon(PackedVector2Array([a,mid+side,b,mid-side]),tone)
	c.draw_colored_polygon(PackedVector2Array([a,mid+side,b]),tone.lightened(0.18))


static func _branch(c: CanvasItem, left: bool, part: int, time: float, frost: bool) -> void:
	var base := Vector2(-15 if left else 855,459)
	var sign_x := 1.0 if left else -1.0
	var sway := sin(time*1.13+part)*3.2 + sin(time*1.67)*1.6
	var tip := base+Vector2(sign_x*(119+sway),-45-14*part+sway)
	var ink := Color("182731") if frost else Color("241e19")
	var leaf := Color("234659") if frost else Color("686027")
	var light := Color("c2dcec") if frost else Color("ecab44")
	c.draw_line(base,tip,ink,4.0,true)
	for i in 6:
		var p := base.lerp(tip,0.21+i*0.15)
		var length := 56.0-4.1*i
		var dir := Vector2(sign_x*(0.14+i*0.09),-0.88 if i%2==0 else 0.33)
		var q := p+dir*length+Vector2(sway,0)
		c.draw_line(p,q,ink,2.1,true)
		var count := 5 if frost else 3
		for j in count:
			var a := p.lerp(q,0.24+0.72*j/count)
			var b := a+dir*15.0+Vector2((17.0-j)*(1 if j%2==0 else -1),sin(i+j+time)*2)
			_leaf(c,a,b,2.7 if frost else 6.1,leaf.lerp(ink,0.5 if j%2==0 else 0.22))
			if j == count-1 or (frost and j%2==0): c.draw_line(a,b,light,1.5,true)
		_leaf(c,q-dir*4,q+dir*16,3.8 if frost else 6.4,light)


static func _grass(c: CanvasItem, left: bool, t: float, part: int) -> void:
	var sign_x := 1 if left else -1
	for i in 14:
		var a := Vector2((-7 if left else 847)+i*sign_x*8.0,466+8*cos(i*0.93))
		var height := 49.0+22.0*sin(i*3.1+part)+8*cos(i*1.79)
		var drift := 9*sin(i*0.31+t*1.55)
		var b := a+Vector2(drift+sign_x*28.0*sin(i*4.4),-height)
		_leaf(c,a,b,3.8,Color("21352e") if i%2 else Color("685a30"))
		if i%4==0: _leaf(c,b,b+Vector2(drift*0.72,-17),2.6,Color("e2be78"))


static func sky(c: CanvasItem, index: int, time: float, still: bool, back: bool) -> void:
	var part := index%4
	var t := time+part*1.97
	match index/4:
		0,1,3:
			if not still: _flight(c,part,t,index/4==1,back)
		2:
			var vent: Vector2 = SOURCES[index]
			_fog(c,vent+Vector2(0,83),t,Color("33203242"),127.0)
			pool(c,vent+Vector2(0,58),Vector2(103,60),Color("ff954c30"))
		4,8: _veil(c,t,part)
		5:
			_fog(c,Vector2(167+part*125,198),t,Color("ecfffa61"),123.0)
			_fog(c,Vector2(560-part*66,217),t+3.0,Color("cbe9ff54"),91.0)
		6:
			if not still: _flight(c,part,t,true,back)
		7:
			pool(c,Vector2(618-part*120,77),Vector2(176,106),Color("fff1bf6d"))
		9:
			for i in 4:
				var phase := i*1.57+t*0.07
				var p := Vector2(420+cos(phase)*223,106+sin(phase)*37)
				pool(c,p,Vector2(18,18),Color("69cffe7b"))
				c.draw_circle(p,2.1,Color("fbf6ed"),true,-1,true)


static func edge(c: CanvasItem, index: int, time: float, still: bool) -> void:
	var part := index%4
	var t := time+part*1.97
	var left: bool = LEFT[index] if index < LEFT.size() else part%2==1
	var p: Vector2 = LOW[index] if index < LOW.size() else Vector2(190+part*118,376)
	match index/4:
		0:
			_branch(c,left,part,t,false)
			if part!=2: _surf(c,p,t,Color("ffebbfad"),29)
		1,5,6:
			_grass(c,left,t,part)
			_surf(c,p,t,Color("cdfaffce"),48)
		2:
			var heat := 0.26+0.09*sin(2.4*t)+0.03*cos(7*t)
			pool(c,p,Vector2(91,43),Color(1.0,0.36,0.08,heat))
			_fog(c,p,t,Color("ffc29822"),76.0)
			if not still:
				for i in 6:
					var u := fposmod(t*0.31+i*0.39,1)
					var a := p+Vector2(36*sin(3.2*u+i*21),-55.0*u)
					c.draw_line(a,a+Vector2(1,-3),Color(1.0,0.81,0.4,sin(PI*u)*0.82),1.2,true)
		3:
			var veil := Color("f6ead63d")
			pool(c,p+Vector2(sin(t*0.32)*44,0),Vector2(157,27),veil)
			_grass(c,left,t,part)
		4,8:
			_branch(c,left,part,t,true)
			pool(c,p+Vector2(sin(t*0.25)*67,-7),Vector2(156,26),Color("c4e6f545"))
		7: _surf(c,p,t,Color("fff1c8cc"),66)
		9: _branch(c,left,part,t,true)
