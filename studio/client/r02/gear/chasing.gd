extends RefCounted

# Фаски, насечка и закрепка камней. Координаты плоской вещи заданы
# относительно центра её ячейки 96 × 96 в treasures.svg. У круглого
# значка собственная выкройка и уже установленный в Art поворот.
const WARM := Color("ffe6a3")
const COPPER := Color("b76b34")
const BROWN := Color("592c25")
const INK := Color("102035")
const SILVER := Color("cce8f4")
const BLUE := Color("49718a")
const ENAMEL := [Color("32c9d9"), Color("ef5944"), Color("508cf8"), Color("a476eb")]
const ANGLES := [39, 0, 25, -16, 0, -16, 0, 0, 0, 33, 0, 0, -27, -27, 0, 0]
var _canvas: Control
var _gem: Color
var _polish: Color
var _lit: float
var _fine: bool
var _small: bool
var _round: bool
var _style: int


func _init(canvas: Control, radius: float, light: float, round_icon: bool, item: Dictionary) -> void:
	_canvas = canvas
	_lit = clampf(light, 0.0, 1.0)
	_polish = Color("99bfd5").lerp(Color("fff7dc"),_lit)
	_style = style_for(item)
	_round = round_icon
	_small = radius < 20.0
	_fine = radius >= 31.0


# Постоянный номер приходит десятичной строкой. Даже длинные номера
# разбираем по цифрам, без преобразования в float или ограничения int64.
static func style_for(item: Dictionary) -> int:
	var serial: Variant = item.get("id", "")
	if not serial is String or serial.is_empty(): return 0
	var number: String = serial
	var residue := 0
	for i in number.length():
		var digit := number.unicode_at(i) - 48
		if digit < 0 or digit > 9: return 0
		residue = (residue * 10 + digit) % 3
	return 1 + residue


static func finish(index: int) -> int:
	return 0 if index < 32 else 1 + (index - 32) / 16


static func orientation(slot: int, index: int) -> float:
	if index in [25, 26]: return deg_to_rad(21)
	if index in [27, 28]: return deg_to_rad(12)
	return deg_to_rad(ANGLES[slot])


func atlas(at: Vector2, angle: float, unit: float, slot: int, index: int) -> void:
	if slot == 2 and index not in [25, 26]: unit *= 0.97
	if slot == 3 and index not in [27, 28]: unit *= 0.93
	_canvas.draw_set_transform(at, angle + orientation(slot, index), Vector2.ONE * unit)
	carve(slot, index)


func _line(a: Vector2, b: Vector2, tone: Color, width := 1.6) -> void:
	_canvas.draw_line(a, b, tone, width, true)


func _face(a: Vector2, b: Vector2, c: Vector2, left: Color, right: Color) -> void:
	_canvas.draw_polygon(PackedVector2Array([a,b,c]), PackedColorArray([left,right,left.lerp(right,0.28)]))


func _rivets(a: Vector2, b: Vector2, count: int) -> void:
	if not _fine: return
	for i in count:
		var p := a.lerp(b, float(i) / (count-1))
		_canvas.draw_circle(p, 1.6, BROWN, true, -1, true)
		_canvas.draw_circle(p-Vector2(0.35,0.45), 1.04, WARM, true, -1, true)


func _stone(at: Vector2, w: float, h: float) -> void:
	var l := at-Vector2(w,0)
	var r := at+Vector2(w,0)
	var t := at-Vector2(0,h)
	var b := at+Vector2(0,h)
	var center := at+Vector2((-0.22+0.36*_lit)*w,-0.16*h)
	var crown := _gem.lightened(0.58 + 0.26*_lit)
	var shade := _gem.lerp(INK,0.74)
	_canvas.draw_polyline(PackedVector2Array([l,t,r,b,l]), BROWN, 4.0, true)
	_canvas.draw_polyline(PackedVector2Array([l,t,r,b,l]), WARM, 2.3, true)
	_face(t,l,center,Color.WHITE,crown)
	_face(t,r,center,_gem.lerp(crown,0.82*_lit),shade)
	_face(l,b,center,_gem,shade)
	_face(b,r,center,crown,_gem)
	_line(l,t,WARM,1.3)
	if not _fine or w < 4: return
	# Наклон площадки виден на карточке. На маленьком знаке оставляем
	# только четыре контрастные грани, чтобы блик не сливался с оправой.
	_face(center.lerp(l,0.48), center.lerp(t,0.46), center.lerp(r,0.53),_polish,_gem)
	_face(center.lerp(l,0.48), center.lerp(b,0.41), center.lerp(r,0.53),shade,_gem)
	_line(t.lerp(l,0.36),center.lerp(l,0.58),Color.WHITE,1.3)


func _panel(coords: Array, top: Color, base: Color, edge: Color, width := 1.1) -> void:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var low := INF
	var high := -INF
	for i in range(0,coords.size(),2):
		var p := Vector2(coords[i],coords[i+1])
		points.append(p)
		var d := p.y + p.x*0.32
		low = minf(low,d)
		high = maxf(high,d)
	for p in points:
		colors.append(top.lerp(base,(p.y+p.x*0.32-low)/maxf(0.01,high-low)))
	_canvas.draw_polygon(points,colors)
	points.append(points[0])
	_canvas.draw_polyline(points,edge,width,true)


# В каждом сечении записаны слева направо кромка, ребро, кромка и высота.
# Полосы отражения и узкая выточка повторяют профиль, в том числе в изгибе.
static func profile(index: int) -> Array[Vector4]:
	match index:
		16: return [Vector4(-0.2,0,0.2,-31),Vector4(-8,-1,8,-20),Vector4(-7,-1,7,5)]
		17: return [Vector4(-0.2,0,0.2,-38),Vector4(-5,0,5,-17),Vector4(-4,0,4,-4),Vector4(-6,0,6,6)]
		18: return [Vector4(-0.2,0,0.2,-36),Vector4(-11,-1,6,-28),Vector4(-11,-1,11,-19),
				Vector4(-10,-1,10,-4),Vector4(-11,-1,11,6)]
		19: return [Vector4(-5.3,-5,-4.7,-36),Vector4(-1,3,6,-26),Vector4(-1,4,10,-17),
				Vector4(-4,2,9,-9),Vector4(-11,-5,2,3)]
		20: return [Vector4(-11.1,-11,-10.9,-34),Vector4(-11,-3,13,-24),Vector4(-11,-3,13,-9),
				Vector4(-11,-3,5,-8),Vector4(-6,-1,5,4)]
		21: return [Vector4(-5,0,5,-35),Vector4(-9,0,9,-31),Vector4(-8,0,8,5)]
		22: return [Vector4(-5,-1,5,-35),Vector4(-9,-1,9,-31),Vector4(-9,-1,9,-7),
				Vector4(-7,-1,7,2),Vector4(-9,-1,9,5)]
		29,48: return [Vector4(-0.2,0,0.2,-36),Vector4(-11,0,11,-18),Vector4(-7,0,7,5)]
		32: return [Vector4(9,9.3,9.6,-34),Vector4(-5,1,7,-17),Vector4(-8,0,8,6)]
		64: return [Vector4(-0.2,0,0.2,-35),Vector4(-13,0,13,-23),Vector4(-6,0,6,-18),Vector4(-6,0,6,6)]
		_: return [Vector4(-0.2,0,0.2,-36),Vector4(-6,0,6,-21),Vector4(-6,0,6,5)]


func _facet(a: Vector2, b: Vector2, c: Vector2, d: Vector2, bright: Color, dark: Color) -> void:
	_canvas.draw_polygon(PackedVector2Array([a,b,c,d]), PackedColorArray([bright,dark,dark,bright]))


# Выточки следуют сечениям металла. У широкого и узкого профиля
# расстояние между канавками меняется вместе с шириной клинка.
func _fuller(left: PackedVector2Array, rib: PackedVector2Array, right: PackedVector2Array) -> void:
	match _style:
		1:
			var groove := rib.duplicate()
			groove[0] = rib[0].lerp(rib[1],0.63)
			_canvas.draw_polyline(groove,INK,3.8,true)
			_canvas.draw_polyline(groove,_gem.lerp(WARM,_lit*0.68),1.75,true)
		2:
			for edge: PackedVector2Array in [left,right]:
				var channel := PackedVector2Array()
				for i in range(1,rib.size()):
					channel.append(rib[i].lerp(edge[i],0.46))
				_canvas.draw_polyline(channel,INK,2.1,true)
				if not _small: _canvas.draw_polyline(channel,_polish,0.95,true)
		3:
			var a := rib[0].lerp(rib[1],0.75)
			var b := rib[1].lerp(rib[2],0.8)
			var l := rib[1].lerp(left[1],0.58)
			var r := rib[1].lerp(right[1],0.58)
			_face(a,l,b,INK,BLUE)
			_face(a,r,b,_polish,_gem)
			_canvas.draw_polyline(PackedVector2Array([a,l,b,r,a]),WARM,1.05,true)


func _pommel() -> void:
	match _style:
		1:
			var p := Vector2(0,30)
			_canvas.draw_circle(p,7.2,BROWN,true,-1,true)
			_canvas.draw_circle(p,6.1,WARM,true,-1,true)
			_canvas.draw_circle(p,4.0,INK,true,-1,true)
			if not _small: _canvas.draw_circle(p,2.5,_gem,true,-1,true)
		2:
			_panel([-9,25,9,25,10,31,6,35,-6,35,-10,31],_polish,INK,WARM,1.5)
			_panel([-4,25,4,25,3,35,-3,35],WARM,COPPER,BROWN)
			_rivets(Vector2(-7,29),Vector2(7,29),2)
		3:
			_panel([-5,23,5,23,8,29,0,37,-8,29],WARM,BROWN,WARM,1.4)
			_face(Vector2(-7,29),Vector2(0,25),Vector2(0,36),_polish,BLUE)
			if not _small: _line(Vector2(-5,25),Vector2(5,25),WARM,1.6)


func _hilt(index: int) -> void:
	# Сохраняем исходную изогнутую дужку и укороченную рукоять
	# круглого значка. У остальных профилей меняется весь эфес.
	if index == 19:
		if not (_round and _canvas.size.y > 0 and _canvas.size.y < 52): _pommel()
		if not _small: _stone(Vector2(-9,6),4.4,5.2)
		return
	match _style:
		1:
			for side in [-1,1]:
				_panel([0,5,side*13,1,side*19,-9,side*26,-13,side*22,4,side*20,10,0,13],
						_polish,INK,SILVER,1.45)
				_panel([side*6,7,side*18,3,side*24,-9,side*19,7,side*6,11],WARM,COPPER,WARM)
				if _fine: _line(Vector2(side*16,1),Vector2(side*21,-7),_polish,1.4)
			_panel([-7,8,0,-5,7,8,0,17],WARM,COPPER,BROWN,1.6)
		2:
			_panel([-24,2,-9,2,-6,0,6,0,9,2,24,2,24,11,8,11,4,15,-4,15,-8,11,-24,11],
					Color("b0c9d1"),INK,WARM,1.6)
			for side in [-1,1]:
				_panel([side*16,-1,side*26,-3,side*28,3,side*26,14,side*16,11],WARM,COPPER,BROWN,1.8)
				_face(Vector2(side*17,0),Vector2(side*25,-2),Vector2(side*25,11),_polish,BLUE)
				if not _small: _line(Vector2(side*8,5),Vector2(side*15,5),WARM,2.2)
			_panel([-7,0,7,0,7,13,-7,13],WARM,BROWN,WARM)
		3:
			_panel([-26,17,-23,6,-13,1,5,2,19,4,25,12,22,22,13,28,2,30,4,25,14,22,
					18,16,15,11,4,10,-10,10,-19,12],WARM,BROWN,WARM,1.7)
			_panel([-23,10,-14,3,-4,3,-6,9,-14,8],_polish,BLUE,INK)
			_panel([-7,6,0,-3,11,6,0,15],WARM,BROWN,WARM)
			if not _small:
				_canvas.draw_polyline(PackedVector2Array([Vector2(13,6),Vector2(21,12),
						Vector2(20,18),Vector2(15,23),Vector2(8,26)]),_polish,2.2,true)
	if index not in [21,22]: _pommel()
	if _small: return
	_stone(Vector2(0,7),4.5,5)
	if _fine and index != 22:
		for i in 3:
			var y := 16.0+i*3.1
			_line(Vector2(-3,y+1),Vector2(3,y-1),BROWN,2.6)
			_line(Vector2(-3,y),Vector2(3,y-2),WARM,1.15)


func _blade(index: int) -> void:
	if _round and index==19:
		# Дуга в значке совпадает с саблей на модели.
		_line(Vector2(-3,15),Vector2(0,13),WARM,1.5)
		if _style: _hilt(index)
		return
	var sections := profile(index)
	var ice := Color("709bb8").lerp(Color("ebfdff"),_lit)
	var blue := Color("24415b").lerp(Color("4893ac"),_lit)
	var mirror := Color("d3f0ff").lerp(Color("fff3c4"),_lit)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var rib := PackedVector2Array()
	for row in sections:
		left.append(Vector2(row.x,row.w))
		right.append(Vector2(row.z,row.w))
		rib.append(Vector2(row.y,row.w))
	for i in range(1,sections.size()):
		var a := i-1
		var m := 0.19+0.33*_lit
		var u := left[a].lerp(rib[a],m)
		var v := left[i].lerp(rib[i],m)
		_facet(left[a],u,v,left[i],Color.WHITE,mirror)
		_facet(u,rib[a],rib[i],v,ice,BLUE.darkened(0.34))
		_facet(rib[a],right[a],right[i],rib[i],INK,blue)
		_facet(right[a].lerp(rib[a],0.2),right[a],right[i],right[i].lerp(rib[i],0.2),BLUE,ice)
	_canvas.draw_polyline(left,_polish,1.25,true)
	_canvas.draw_polyline(right,SILVER,1.05,true)
	_canvas.draw_polyline(rib,Color(mirror,0.76),1.1,true)
	var inlay := _gem.lerp(Color("ebfff0"),_lit*0.68)
	if _style and index not in [16,20,21,22]:
		_fuller(left,rib,right)
		if index == 18:
			_panel([-11,-10,0,-4,11,-10,9,-3,0,2,-9,-3],WARM,COPPER,WARM)
		_hilt(index)
		return
	match index:
		16:
			_panel([-2,-18,0,-23,3,-17,2,2,0,4,-2,1],INK,BLUE,SILVER)
			_line(Vector2(0,-18),Vector2(0,-3),inlay,1.8)
			for side in [-1,1]:
				_panel([side*5,7,side*14,2,side*14,-7,side*21,-10,side*21,8,side*8,14],WARM,COPPER,WARM)
				_line(Vector2(17*side,-4),Vector2(17*side,5),BROWN,2.4)
		17:
			_line(Vector2(0,-19),Vector2(0,4),inlay,1.65)
			for side in [-1,1]:
				_panel([side*3,5,side*14,4,side*22,-2,side*18,9,side*5,10],_polish,BLUE,SILVER)
				_line(Vector2(5*side,7),Vector2(16*side,6),WARM,1.5)
		18:
			_panel([-8,-23,-4,-27,-4,-8,-8,-12],INK,BLUE,SILVER)
			_panel([1,-26,7,-19,7,-11,1,-6],blue,INK,ice)
			_panel([-11,-10,0,-4,11,-10,9,-3,0,2,-9,-3],WARM,COPPER,WARM)
			for side in [-1,1]:
				_panel([side*3,4,side*20,1,side*22,10,side*8,13],WARM,BROWN,WARM)
				_line(Vector2(9*side,7),Vector2(18*side,6),BROWN,2.8)
		19:
			_canvas.draw_polyline(rib,inlay,1.8,true)
		20:
			_panel([1,-21,10,-20,7,-14,1,-12],inlay,BLUE,WARM)
			_line(Vector2(-9,-28),Vector2(-9,-9),_polish,1.7)
		21:
			for y in [-26,-17,-8]:
				_panel([-6,y-2,6,y-2,6,y+1,-6,y+3],INK,BLUE,SILVER,0.9)
		22:
			_panel([-5,-30,5,-30,5,-8,0,-2,-5,-8],INK,Color("15586a"),ice)
			_line(Vector2(0,-26),Vector2(0,-10),inlay,2.6)
		_:
			_canvas.draw_polyline(rib,inlay,1.8,true)
	if _style:
		_hilt(index)
		return
	if _small: return
	var joint := Vector2(-9,5) if index == 19 else Vector2(0,10 if index == 16 else 7)
	if _round: joint.y -= 1
	if index in [21,22] and _round: joint.y = 3
	_stone(joint,4.2,5.4)
	if _fine and index not in [16,19,22]:
		for i in 3:
			var y := 14.0+i*3.8
			_line(Vector2(-2.8,y+1),Vector2(2.8,y-1),BROWN,2.5)
			_line(Vector2(-2.8,y),Vector2(2.8,y-2),WARM,1.0)


func _shoulder(side: int, warm: bool) -> void:
	var cap := Color("c48850") if warm else Color("8baabc")
	var top := cap.lerp(WARM if warm else _polish,0.33+_lit*0.62)
	var shade := BROWN if warm else INK
	# Нижняя пластина уходит под выпуклую чашку. Тень под кантом
	# усиливается со стороны, противоположной источнику света.
	_panel([side*14,-17,side*30,-14,side*34,-3,side*32,1,side*17,-2],cap,shade,INK,2.3)
	_panel([side*14,-18,side*22,-24,side*31,-21,side*36,-11,side*32,-5,
			side*19,-6,side*13,-11],top,shade,WARM,1.35)
	_face(Vector2(14*side,-17),Vector2(22*side,-23),Vector2(28*side,-13),_polish,cap)
	_face(Vector2(30*side,-20),Vector2(35*side,-11),Vector2(24*side,-10),cap,shade)
	_line(Vector2(side*21,-6),Vector2(side*32,-5),WARM,1.9)
	if not _small:
		_line(Vector2(side*20,-1),Vector2(side*30,1),COPPER,1.6)
		_canvas.draw_circle(Vector2(side*26,-10),1.7,WARM,true,-1,true)


func _boss(at: Vector2, radius: float) -> void:
	_canvas.draw_circle(at,radius+1.1,INK,true,-1,true)
	_canvas.draw_circle(at,radius,COPPER,true,-1,true)
	_canvas.draw_circle(at,radius-1.6,BROWN,true,-1,true)
	_canvas.draw_arc(at,radius-0.8,-3.3,-0.5,12,WARM,2.1,true)
	_stone(at,radius*0.49,radius*0.57)


func _garment(fur: bool) -> void:
	var lining := Color("fff3d4") if fur else _polish
	var shade := Color("955432") if fur else INK
	var shell := Color("c88c56") if fur else BLUE
	match _style:
		1:
			# Открытый ворот и два ремня под круглой фибулой.
			for side in [-1,1]:
				_shoulder(side,fur)
				_panel([side*17,4,side*19,21,side*5,27,side*9,13],shell,shade,WARM)
			_panel([-19,-17,-13,-30,0,-24,13,-30,19,-17,0,-2],lining,shade,WARM,1.8)
			_panel([-12,-26,0,-22,12,-26,8,-17,0,-10,-8,-17],shade,INK,lining)
			_panel([-20,-11,-16,-15,17,9,16,16],Color("c27d46"),BROWN,WARM)
			_panel([20,-11,16,-15,-17,9,-16,16],Color("b66a40"),BROWN,WARM)
			_rivets(Vector2(-12,10),Vector2(-8,7),2)
			_rivets(Vector2(8,7),Vector2(12,10),2)
			_boss(Vector2(0,0),8.0)
		2:
			# Стоячая горловина, ступени наплечника и два запора с язычками.
			for side in [-1,1]:
				_panel([side*15,-14,side*32,-17,side*36,3,side*21,8,side*16,-2],shell,shade,WARM,1.5)
				_panel([side*11,-23,side*29,-28,side*35,-20,side*36,-8,side*18,-4],
						lining,shade,INK,2.3)
				_face(Vector2(13*side,-22),Vector2(29*side,-27),Vector2(34*side,-19),lining,shell)
				_line(Vector2(19*side,-5),Vector2(35*side,-9),WARM,2.3)
				if not _small:
					_line(Vector2(22*side,2),Vector2(34*side,-2),_polish,1.7)
					_rivets(Vector2(side*21,-10),Vector2(side*31,-13),2)
				_panel([side*7,11,side*17,8,side*18,23,side*8,29],shell,shade,COPPER)
			_panel([-16,-32,16,-32,14,-14,0,-9,-14,-14],lining,shade,WARM,1.7)
			_panel([-13,-29,13,-29,10,-23,-10,-23],INK,shade,lining)
			_panel([-5,-17,5,-17,5,21,0,28,-5,21],shell,shade,WARM)
			for y in [-7,6]:
				_panel([-18,y-3,16,y-3,18,y+3,-18,y+3],Color("c68a5c"),BROWN,COPPER)
				_panel([-6,y-5,6,y-5,6,y+5,-6,y+5],WARM,COPPER,WARM)
				_panel([-3,y-2,3,y-2,3,y+2,-3,y+2],INK,BROWN,INK)
				if not _small: _line(Vector2(0,y),Vector2(9,y),WARM,1.7)
		3:
			# Запах идёт под один массивный наплечник. Скоба смещена
			# к плечу, нижняя пола сохраняет направление диагональной складки.
			_shoulder(1,fur)
			_panel([-29,-15,-12,-12,-19,7,-34,11,-37,-3],shell,shade,WARM,1.6)
			_panel([-36,-10,-33,-23,-23,-31,-13,-25,-10,-8,-21,1,-35,0],
					lining,shade,INK,2.2)
			_face(Vector2(-33,-23),Vector2(-23,-30),Vector2(-14,-16),lining,shell)
			_face(Vector2(-35,-9),Vector2(-31,-22),Vector2(-23,-14),shell,shade)
			_line(Vector2(-34,-1),Vector2(-22,0),WARM,2.3)
			_rivets(Vector2(-31,-5),Vector2(-22,-5),3)
			_panel([-16,-26,2,-19,17,-32,16,-13,-10,2],lining,shade,WARM,1.6)
			_panel([-13,-24,2,-17,13,-24,6,-13,-2,-10],shade,INK,lining)
			_panel([-18,-13,-8,-17,19,4,17,24,1,29,-5,14,-16,9],shell,shade,WARM)
			_face(Vector2(-12,-12),Vector2(15,9),Vector2(16,21),lining,shell)
			_panel([-16,5,16,-17,20,-10,-16,15],Color("be7842"),BROWN,WARM,1.6)
			_panel([1,-8,10,-18,18,-8,10,2],WARM,COPPER,BROWN)
			_stone(Vector2(10,-8),4.3,6.1)
			if not _small:
				_line(Vector2(-11,4),Vector2(-7,9),WARM,2.6)
				_line(Vector2(-6,1),Vector2(-2,6),WARM,2.6)


func _armor(index: int) -> void:
	var fur := index == 23
	if _style:
		_garment(fur)
		return
	for side in [-1,1]: _shoulder(side,fur)
	if fur:
		# Меховой отворот и широкий косой ремень с двумя латунными скобами.
		_panel([-20,-17,-12,-30,0,-20,14,-30,19,-18,13,-8,9,-11,1,-5,-6,-10,-12,-7],
				Color("fff7dd"),Color("ba6b3b"),Color("ffdc93"))
		_panel([-10,-25,0,-20,11,-25,7,-18,0,-14,-8,-19],BROWN,Color("261923"),WARM)
		_panel([-20,7,15,-14,18,-7,-17,15],Color("c27b43"),BROWN,WARM,1.25)
		for p in [Vector2(-8,5),Vector2(7,-4)]:
			var a: Vector2 = p + Vector2(-3,-4)
			var b: Vector2 = p + Vector2(2,4)
			_line(a,b,INK,4.6)
			_line(a,b,WARM,2.5)
		if _fine:
			for x in [-12,-6,5,13]:
				_line(Vector2(x,-15),Vector2(x-2,-10),Color("fff3cc"),1.4)
		_stone(Vector2(0,0),4,5)
		return
	if index == 24:
		# Пластинчатая горловина и запор с язычком на кольчатом полотне.
		_panel([-17,-23,0,-18,17,-23,13,-10,0,-6,-13,-10],_polish,BLUE,WARM)
		_panel([-11,-22,0,-19,11,-22,8,-15,0,-12,-8,-15],INK,BLUE,SILVER)
		_panel([-17,-1,15,-4,15,2,-17,6],Color("a96c3e"),BROWN,COPPER)
		_panel([-6,-5,5,-6,7,4,-5,5],WARM,COPPER,WARM)
		_panel([-3,-2,3,-3,4,2,-2,2],INK,BROWN,WARM)
		_line(Vector2(-1,0),Vector2(8,-1),WARM,1.7)
		return
	for side in [-1,1]:
		var p := Vector2(side*19,-11)
		var v := Vector2(side*16,1)
		_face(p,v,Vector2(0,11),_polish if side<0 else BLUE,INK)
		_line(p,Vector2(0,10),Color(WARM,0.9),2.1)
		if not _small: _line(v,Vector2(0,13),Color(_polish,0.8),1.2)
	_stone(Vector2(0,-4),4.6,7.6)


func _leather(slot: int, index: int) -> void:
	if slot == 2:
		if index == 25:
			for j in 3:
				var x := -10+9*j
				var tip := 1 if j!=1 else 6
				_panel([x,-10,x+6,-10,x+5,tip,x+1,tip+2],_polish,BLUE,SILVER,0.95)
				_line(Vector2(x+1,-9),Vector2(x+2,tip),Color.WHITE,1.3)
		elif index == 26:
			_panel([-9,-13,15,-13,12,-2,2,8,-8,2],WARM,BROWN,WARM)
			_face(Vector2(-9,-12),Vector2(1,6),Vector2(-6,1),WARM,COPPER)
			_stone(Vector2(2,-5),5,5)
		var wrist := Vector2(0,20 if index in [25,26] else 16)
		_line(wrist+Vector2(-11,1),wrist+Vector2(10,-1),BROWN,6.0)
		_line(wrist+Vector2(-11,-1),wrist+Vector2(10,-3),COPPER,1.7)
		_canvas.draw_rect(Rect2(wrist-Vector2(3.2,3.0),Vector2(6.4,6.0)),WARM,false,1.8,true)
		_line(wrist,wrist+Vector2(3,-1),WARM,1.3)
		if not _small and index not in [25,26]:
			for i in 3:
				var x := -9.0+9.0*i
				_face(Vector2(x,-7),Vector2(x+5,-6),Vector2(x+1,3),_polish,BLUE)
	else:
		var left: bool = index in [27,28] or _round
		if index in [27,28]:
			_panel([-7,3,1,-1,15,4,17,12,6,12,0,9,-12,14],Color("c2804c"),BROWN,Color("d89b60"))
			_panel([-27,13,-18,17,-8,13,-3,8,7,11,7,15,-3,16,-7,22,-21,23,-28,18],
					Color("754534"),INK,WARM)
			if index == 27:
				_panel([-30,7,-22,9,-13,16,-19,20,-28,16],_polish,BLUE,SILVER)
			else:
				_panel([-14,-14,-13,-22,-5,-19,1,-14,8,-19,18,-20,17,-13,12,-10,
						7,-13,0,-8,-5,-11],Color("fff1cb"),Color("ba7445"),WARM)
		var toe := Vector2(-22,12) if left else Vector2(22,17)
		var buckle := Vector2(6,0) if left else Vector2(-12,5)
		_face(toe+Vector2(-5,-2),toe+Vector2(5,1),toe+Vector2(1,5),_polish,BLUE)
		_line(buckle-Vector2(8,3),buckle+Vector2(6,2),BROWN,4.4)
		_line(buckle-Vector2(8,4),buckle+Vector2(6,1),WARM,1.6)
		_canvas.draw_circle(buckle,3.7,COPPER,true,-1,true)
		_canvas.draw_circle(buckle-Vector2(0.7,1),2.5,WARM,true,-1,true)
		_line(buckle-Vector2(1,1),buckle+Vector2(1,1),BROWN,1.3)
		if left: _rivets(Vector2(-4,-7),Vector2(4,-10),3)
		else: _rivets(Vector2(-18,-11),Vector2(4,-15),5)


func _clasp(slot: int) -> void:
	match slot:
		4:
			_panel([-24,-8,-18,-22,-9,-28,0,-29,-3,-12,-12,-10],_polish,BLUE,SILVER)
			_panel([8,-27,18,-22,25,-10,12,-6,9,-10],BLUE,INK,WARM)
			_line(Vector2(-19,-8),Vector2(-5,-12),WARM,2.4)
			if not _round:
				_panel([-15,0,-3,3,10,1,24,-6,19,3,0,10],Color("cfad65"),BROWN,WARM)
				_line(Vector2(1,10),Vector2(3,27),WARM,2.0)
			_stone(Vector2(1,-17),4,6)
		5:
			var buckle := Vector2(0,0 if _round else 7)
			if not _round:
				for s in [-1,1]:
					_panel([s*16,-3,s*22,-4,s*23,14,s*17,17],Color("c48952"),BROWN,WARM)
					_line(Vector2(s*18,-1),Vector2(s*20,13),COPPER,1.4)
			match _style:
				1: _boss(buckle,11)
				2:
					var box := Rect2(buckle-Vector2(12,8),Vector2(24,16))
					_canvas.draw_rect(box,BROWN)
					_canvas.draw_rect(box,WARM,false,3,true)
					_line(buckle-Vector2(2,0),buckle+Vector2(13,0),WARM,3.8)
				3: _stone(buckle,11.0,6.0)
				_: _stone(buckle,7.0,8.0)
		6:
			for side in [-1,1]:
				_face(Vector2(side*9,-10),Vector2(side*20,18),Vector2(side*12,15),Color(SILVER,0.62),Color(INK,0.7))
			_panel([-5,-8,5,-11,11,21,2,17,-6,21],_gem.darkened(0.35),INK,BLUE)
			_line(Vector2(-9,-11),Vector2(-19,16),Color("ffdc91"),1.8)
			_line(Vector2(11,-12),Vector2(17,17),COPPER,1.6)
			_stone(Vector2(0,-13),6,7)
		8:
			for side in [-1,1]:
				_face(Vector2(side*22,-13),Vector2(side*18,7),Vector2(0,23),_polish if side < 0 else BLUE,INK)
				_panel([side*25,-15,side*19,-10,side*15,9,side*6,22,side*21,10],_polish,BLUE,WARM)
			match _style:
				1:
					_panel([-20,-15,0,-8,20,-15,17,-4,0,9,-17,-4],WARM,BROWN,WARM)
					_boss(Vector2(0,-2),12)
				2:
					_panel([-8,-23,0,-29,8,-23,7,16,0,26,-7,16],_polish,INK,WARM,1.8)
					_panel([-3,-20,3,-20,3,13,0,19,-3,13],WARM,COPPER,INK)
					_stone(Vector2(0,-7),6,9)
				3:
					_panel([-19,3,13,-21,23,-15,-13,15],WARM,COPPER,INK,1.7)
					_panel([-16,7,17,-18,20,-15,-13,11],_polish,BLUE,SILVER)
					_stone(Vector2(0,-2),7,8)
				_: _stone(Vector2(0,-2),7.8,10)
		9:
			if _round:
				_line(Vector2(-9,-16),Vector2(3,18),COPPER,5)
				_line(Vector2(-10,-16),Vector2(2,18),WARM,1.4)
			else:
				for side in [-1,1]:
					_panel([side*18,-15,side*9,-10,side*8,11,side*13,15],_polish,BLUE,WARM)
			_stone(Vector2.ZERO,6,9)
		10:
			_panel([-24,-6,-17,-18,-6,-24,8,-21,24,-12,20,-6,6,-11,-10,-8],_polish,BLUE,SILVER)
			_panel([-22,2,-5,9,15,3,11,10,-4,17,-21,10],_polish,INK,WARM)
			_stone(Vector2(4,-5) if _round else Vector2(-13,-7),5.5,7)


func _setting(center: Vector2) -> void:
	match _style:
		1:
			_panel([-21,-6,-22,-18,-12,-25,12,-25,22,-18,21,-6,9,-10,-9,-10],_polish,BLUE,WARM)
			_boss(center,15.5)
			if not _small:
				for side in [-1,1]: _line(Vector2(14*side,-18),Vector2(20*side,-13),WARM,2.4)
		2:
			_panel([-21,-22,-12,-30,12,-30,21,-22,17,-5,9,-2,-9,-2,-17,-5],WARM,COPPER,BROWN,1.9)
			_panel([-12,-26,12,-26,12,-7,-12,-7],_polish,INK,WARM,1.6)
			_stone(center,10,8)
			_rivets(Vector2(-16,-16),Vector2(16,-16),2)
		3:
			for side in [-1,1]:
				_panel([side*6,-21,side*23,-25,side*25,-11,side*16,-4,side*5,-9],WARM,BROWN,WARM)
				if not _small: _stone(Vector2(17*side,-15),4.5,6)
			_stone(center,9.5,16)


func _jewelry(slot: int) -> void:
	var p := Vector2.ZERO
	match slot:
		7: p.y = 12
		12,13: p.y = -16
		14: p.y = -10 if _round else -7
	var r := 6.0 if slot == 14 else 9.0
	if not _round and slot in [7,12,13,15]: r = 12.0
	if slot in [12,13]:
		var center := Vector2(0,6 if _round else 7)
		var ring := 21.0
		_canvas.draw_arc(center,ring,1.2,2.45,12,COPPER,4.0,true)
		_canvas.draw_arc(center,ring+1,1.3,2.4,12,WARM,1.6,true)
		if not _round:
			for side in [-1,1]:
				_panel([side*12,-21,side*22,-12,side*24,2,side*17,8,side*13,-5],
						Color("f5d490"),BROWN,WARM)
				_face(Vector2(side*17,-12),Vector2(side*20,-7),Vector2(side*19,3),_polish,COPPER)
			_canvas.draw_arc(center,18.0,0.26,1.62,14,Color("ffd998"),1.8,true)
		if _style:
			_setting(p)
			return
	if slot == 11 and not _round:
		for side in [-1,1]:
			_face(Vector2(side*26,-15),Vector2(side*13,-7),Vector2(side*14,1),_polish,BLUE)
	_stone(p,r,r*1.14)
	if _fine and slot in [7,11,15]:
		for side in [-1,1]:
			_rivets(p+Vector2(side*(r+3),-3),p+Vector2(side*(r+3),3),2)


func carve(slot: int, index: int) -> void:
	_gem = ENAMEL[finish(index)]
	match slot:
		0: _blade(index)
		1: _armor(index)
		2,3: _leather(slot,index)
		4,5,6,8,9,10: _clasp(slot)
		_: _jewelry(slot)
