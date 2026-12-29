extends RefCounted

# Клинки и нагрудники строятся целиком. На остальных вещах детали
# совмещены с ячейкой 96 × 96 в treasures.svg. В гнезде поворот задаёт Art.
const UNDER := Color("0a141f")
const EDGE := Color("132433")
const BRONZE := Color("86603b")
const BRASS := Color("d7ac64")
const SUN := Color("ffe6af")
const PEARL := Color("eefbff")
const WARM := Color("ffe6a3")
const COPPER := Color("b76b34")
const BROWN := Color("592c25")
const INK := Color("102035")
const SILVER := Color("cce8f4")
const BLUE := Color("49718a")
const ENAMEL := [Color("32c9d9"), Color("ef5944"), Color("508cf8"), Color("a476eb")]
const ANGLES := [39, 0, 25, -16, 0, -16, 0, 0, 0, 33, 0, 0, -27, -27, 0, 0]
# Остриё смотрит вверх. Отсчёт от центра значка. Нулевой крой для вещи без номера.
const GUARDS := [
	[-9,15.2, -3,15.5, 0,14.7, 3,15.5, 9,15.2, 9,18, 3,18.3, 0,19.5, -3,18.3, -9,18],
	[-10.6,13.2, -9.5,12.7, -7.7,14.1, -3,15.4, 0,14.5, 3,15.4, 7.7,14.1,
			9.5,12.7, 10.6,13.2, 10,15.7, 7,17, 3,18.2, 0,19.4, -3,18.2, -7,17, -10,15.7],
	[-11.3,15.7, -10.5,14.9, -8.9,15.3, -2.9,15.3, -2,14.6, 2,14.6, 2.9,15.3, 8.9,15.3,
			10.5,14.9, 11.3,15.7, 11.3,18.2, 9.8,18.5, 8.9,17.8, 3,17.8, 1.8,19.2,
			-1.8,19.2, -3,17.8, -8.9,17.8, -9.8,18.5, -11.3,18.2],
	[-10.1,19.8, -8.6,17.4, -5.2,16, -2.7,15.5, -1.3,14.6, 2.8,15.1, 6,14.6,
			8.6,12.8, 9.6,12.1, 10.3,13.9, 8.4,16, 5.2,17.5, 2.8,18, 0,19.5, -3,18.2,
			-5.8,18.7, -8.1,20.7, -9.8,21.1],
]
const GRIP := [-2.1,18, 2.1,18, 1.68,25, 1.95,31.8, -1.95,31.8, -1.68,25]
const POMMELS := [
	[-2,31, 2,31, 2.9,34, 2,36.1, -2,36.1, -2.9,34],
	[-2,31, 0,30.5, 2,31, 3,32.4, 3,34.4, 1.9,36, 0,36.6, -1.9,36, -3,34.4, -3,32.4],
	[-2.1,31, 2.1,31, 3.4,32.7, 3,34.8, 1.3,36, -1.3,36, -3,34.8, -3.4,32.7],
	[-1.9,30.8, 1.9,30.8, 2.6,32.3, 2.2,34.8, 0,37.1, -2.2,34.8, -2.6,32.3],
]
# Полуширина, высота боковой кромки, прогиб к грудной кости.
const TORSO := [
	Vector3(13.6,-23,2.1), Vector3(15.1,-19,2.8), Vector3(16.6,-13,2.9),
	Vector3(17.2,-8,3.8), Vector3(16.4,-3,4.4), Vector3(14.4,3.6,4.1),
	Vector3(12.1,8.6,3.2),
]
# Выкройка правой чашки и линия её нижнего канта. Для левой зеркалим x.
const CAPS := [
	[12.4,-21.6,15.4,-24.3,20,-25,24.5,-23.9,27.5,-20.4,28.6,-15.8,24,-14,18.3,-13.6,15.1,-15.4],
	[12.2,-21.5,15.2,-24.7,19,-25.5,22.7,-25,26.8,-22.3,28.8,-18.3,29,-15.1,
			24.7,-13.7,19,-13.4,16,-14.5,14,-17.2],
	[12,-22.2,15,-26.4,20.2,-26.1,25.2,-24.2,28,-20.9,29.3,-16.3,26.2,-14.3,
			21.7,-13.5,17.4,-13.8,14.4,-17.7],
	[12,-20.5,15,-23.5,18.6,-25.2,23.1,-25.7,26.4,-23.8,28.4,-20.4,28.8,-16.6,
			25.8,-15.2,20.6,-13.1,17.8,-12.1,15.2,-15.7],
]
const CROWNS := [
	[15.7,-16.1,18.5,-14.5,23.8,-14.9,28,-16.4],
	[16.1,-15.6,19.1,-14.3,24.3,-14.6,28.5,-15.8],
	[15,-18.3,17.9,-14.7,21.8,-14.5,25.8,-15.2,28.6,-16.8],
	[15.9,-16.1,18,-13.3,21,-14.2,25.8,-16.2,28.2,-17.2],
]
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
	if slot < 2: _canvas.draw_colored_polygon(_points(blank(index)),UNDER)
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


static func _points(coords: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0,coords.size(),2):
		points.append(Vector2(coords[i],coords[i+1]))
	return points


func _seam(coords: Array, tone: Color, width: float) -> void:
	_canvas.draw_polyline(_points(coords),tone,width,true)


func _panel(coords: Array, top: Color, base: Color, edge: Color, width := 1.1) -> void:
	var points := _points(coords)
	var colors := PackedColorArray()
	var low := INF
	var high := -INF
	for p in points:
		var d := p.y + p.x*0.32
		low = minf(low,d)
		high = maxf(high,d)
	for p in points:
		colors.append(top.lerp(base,(p.y+p.x*0.32-low)/maxf(0.01,high-low)))
	_canvas.draw_polygon(points,colors)
	points.append(points[0])
	_canvas.draw_polyline(points,edge,width,true)


# В каждом сечении идут левая кромка, середина дола, правая кромка и высота.
# У корня оставляем место для перекрестья. У изогнутого полотна дол
# следует изгибу, у широкого сохраняется асимметричный спуск острия.
static func profile(index: int) -> Array[Vector4]:
	match index:
		16: return [Vector4(-0.1,0,0.1,-33),Vector4(-4,0,4,-21),Vector4(-4.4,0,4.4,-12),
				Vector4(-3.7,0,3.7,5),Vector4(-4,0,4,16)]
		17: return [Vector4(-0.08,0,0.08,-37),Vector4(-2.2,0,2.2,-26),Vector4(-2.7,0,2.7,-16),
				Vector4(-2.9,0,2.9,-6),Vector4(-3.1,0,3.1,6),Vector4(-3.35,0,3.35,16)]
		18: return [Vector4(-0.8,-0.7,-0.6,-37),Vector4(-4.2,-0.5,2,-30),Vector4(-4.3,-0.4,4.1,-23),
				Vector4(-4.4,-0.4,4.2,-14),Vector4(-4.5,-0.3,4.4,-4),Vector4(-4.6,-0.2,4.5,6),
				Vector4(-4.6,0,4.6,16)]
		19: return [Vector4(-5.1,-5,-4.9,-36),Vector4(-1.6,0,1.8,-29),Vector4(0.1,2.7,6,-21),
				Vector4(0.9,3.8,7.2,-13),Vector4(0.7,3.5,7,-4),Vector4(-1.2,1.9,5.3,6),
				Vector4(-3.2,0,3.3,16)]
		20: return [Vector4(-5.1,-5,-4.9,-34),Vector4(-5.2,-2.5,1.5,-30),Vector4(-5.1,-1.2,6,-26),
				Vector4(-4.8,-1.1,5.7,-15),Vector4(-4.2,-0.6,4.2,-4),Vector4(-3.6,0,3.5,6),
				Vector4(-3.7,0,3.7,16)]
		21: return [Vector4(-2.5,0,2.5,-35),Vector4(-4.3,0,4.3,-32),Vector4(-4.1,0,4.1,-17),
				Vector4(-4,0,4,-6),Vector4(-3.8,0,3.8,6),Vector4(-3.8,0,3.8,16)]
		22: return [Vector4(-2.9,-0.4,2.9,-35),Vector4(-5,-0.4,5,-31),Vector4(-4.9,-0.4,4.9,-16),
				Vector4(-4.2,-0.4,4.2,-8),Vector4(-4,-0.3,4,8),Vector4(-4.7,0,4.7,16)]
		29,48: return [Vector4(-0.1,0,0.1,-37),Vector4(-4.1,0,4.1,-26),Vector4(-4.6,0,4.6,-14),
				Vector4(-4.4,0,4.4,-5),Vector4(-4.3,0,4.3,5),Vector4(-4.5,0,4.5,16)]
		32: return [Vector4(6,6.1,6.2,-36),Vector4(-0.8,1.6,4.8,-24),Vector4(-3,0,3.4,-13),
				Vector4(-4,-0.6,3,-4),Vector4(-3.9,-0.3,3.4,7),Vector4(-3.8,0,3.8,16)]
		64: return [Vector4(-0.1,0,0.1,-37),Vector4(-5.1,0,5.1,-25),Vector4(-3.4,0,3.4,-21),
				Vector4(-3.1,0,3.1,-10),Vector4(-3.3,0,3.3,0),Vector4(-3.4,0,3.4,16)]
		_: return [Vector4(-0.1,0,0.1,-37),Vector4(-3,0,3,-25),Vector4(-3.4,0,3.4,-15),
				Vector4(-3.6,0,3.6,-6),Vector4(-3.7,0,3.7,5),Vector4(-3.8,0,3.8,16)]


# Тёмная основа под металлом. Связана с формой, не с отделкой экземпляра.
static func blank(index: int) -> Array:
	if index == 23:
		return [-16,-20,-9,-28,9,-28,16,-20,17,-6,12,10,17,28,8,31,0,28,-8,31,-17,28,-12,10,-17,-6]
	if index == 24:
		return [-15,-20,-8,-27,8,-27,15,-20,17,-7,12,11,16,27,9,30,0,32,-9,30,-16,27,-12,11,-17,-7]
	if index in [1,33,49,65]:
		return [-14,-21,-9,-26,9,-26,14,-21,17,-6,12,10,16,28,0,32,-16,28,-12,10,-17,-6]
	var rows := profile(index)
	var coords := []
	for row in rows: coords.append_array([row.x-0.66,row.w])
	for i in range(rows.size()-1,-1,-1): coords.append_array([rows[i].z+0.66,rows[i].w])
	return coords


# Короткие блики идут вдоль поверхности. Положение вершин от света не меняется.
# Соседние полосы разделяют одни и те же вершины, включая вогнутые грани дола.
func _surface(points: PackedVector2Array, colors: PackedColorArray, stride: int) -> void:
	for row in range(stride,points.size(),stride):
		for j in range(1,stride):
			var d := row+j-1
			var a := d-stride
			_canvas.draw_polygon(PackedVector2Array([points[a],points[a+1],points[d+1],points[d]]),
					PackedColorArray([colors[a],colors[a+1],colors[d+1],colors[d]]))


func _blade(index: int) -> void:
	var rows := profile(index)
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var groove: float = [0.26,0.22,0.34,0.27][_style]
	if index == 22: groove = 0.46
	var steel: Color = [Color("89a6b8"), Color("a3bdc8"), Color("849aaa"),Color("82a8b7")][_style]
	var channel := EDGE.lerp(steel,0.38)
	var width := 1.05 if _small else 0.66
	for row in rows:
		var y: float = row.w
		var l := Vector2(row.x,y)
		var r := Vector2(row.z,y)
		var m := Vector2(row.y,y)
		left.append(l)
		right.append(r)
		var cut := groove * (0.32+0.68*smoothstep(-32.0,-17.0,y))
		var shine := maxf(0.0,1.0-absf(y+14.0-_lit*9.0)/15.0)
		var gleam := steel.lerp(PEARL,0.15+shine*(0.39+_lit*0.45))
		var dark := EDGE.lerp(steel,0.35+0.23*shine)
		# Два светлых спуска, затенённая стенка и узкое дно канавки.
		points.append_array(PackedVector2Array([l,l.lerp(m,0.23),m.lerp(l,cut),
				m.lerp(r,cut*0.38),m.lerp(r,cut),r.lerp(m,0.24),r]))
		colors.append_array(PackedColorArray([PEARL,gleam,steel.lerp(gleam,0.46),channel,
				gleam.lerp(steel,0.37),dark,gleam]))
	_surface(points,colors,7)
	_canvas.draw_polyline(left,Color(PEARL,0.89),width,true)
	_canvas.draw_polyline(right,Color(SILVER,0.74),width*0.91,true)
	if not _small:
		# Подвод у пяты. Риски остаются только на металле.
		_line(left[-1].lerp(left[-2],0.46),left[-1].lerp(right[-1],0.28),_polish,0.7)
		_line(right[-1].lerp(right[-2],0.46),right[-1].lerp(left[-1],0.28),steel,0.7)
		if index == 21:
			for y in [-25,-19,-13]: _line(Vector2(-3.3,y),Vector2(-1.7,y+0.65),EDGE,0.82)
	_hilt()


func _hilt() -> void:
	var gilt := _style != 2
	var light := SUN if gilt else PEARL
	var mid := BRASS if gilt else _polish
	var shade := Color("75442b") if gilt else Color("374959")
	var hide: Color = [Color("875039"),Color("834327"),Color("394454"),Color("6d3530")][_style]
	_panel(GRIP,hide,Color("261c23"),UNDER,1.2)
	_line(Vector2(-1.3,19.5),Vector2(-1.1,30.8),hide.lightened(0.27),0.84)
	if not _small:
		for i in 5:
			var y := 21.3 + i*2.0
			_line(Vector2(-1.54,y+0.54),Vector2(1.54,y-0.54),Color("201921"),0.77)
			if _fine: _line(Vector2(-1.5,y),Vector2(1.43,y-1),hide.lightened(0.19),0.41)
	for y in [19.9,30.6]:
		_line(Vector2(-2.1,y),Vector2(2.1,y),mid,1.3)
		if _fine: _line(Vector2(-2.05,y-0.46),Vector2(0.7,y-0.46),light,0.43)
	_panel(GUARDS[_style],light,shade,UNDER,1.18)
	_panel(POMMELS[_style],light,shade,UNDER,1.03)
	match _style:
		1:
			_seam([-9.7,13.5,-7.4,14.9,-3,16.2,0,15.2,3,16.2,7.4,14.9,9.7,13.5],light,0.89)
			_canvas.draw_circle(Vector2(0,33.6),2.13,shade,true,-1,true)
			_canvas.draw_circle(Vector2(0,33.6),1.46,mid,true,-1,true)
			if _fine: _canvas.draw_arc(Vector2(0,33.6),1.68,-3.1,-0.58,8,light,0.55,true)
		2:
			_line(Vector2(-10.6,15.9),Vector2(10.6,15.9),light,0.91)
			_seam([-2.4,32.6,0,31.7,2.5,32.6,0,35.6,-2.4,32.6],_polish,0.61)
			if not _small:
				for side in [-1,1]:
					_line(Vector2(9.3*side,15.4),Vector2(9.3*side,17.8),BRASS,1.1)
		3:
			_seam([-9.4,19.9,-8,18,-5,16.7,0,15.5,3,15.9,6.4,15.4,9.4,13.1],light,0.94)
			_face(Vector2(-1.9,32),Vector2(0,31),Vector2(0,36.4),light,BRONZE)
			_line(Vector2(-1.8,32),Vector2(1.8,32),mid,0.76)
		_:
			_line(Vector2(-8.4,15.9),Vector2(8.4,15.9),light,0.85)
	# Небольшой штифт удерживает перекрестье. Цвет вставки остаётся у семейства.
	if not _small:
		_canvas.draw_circle(Vector2(0,17),1.53,shade,true,-1,true)
		_canvas.draw_circle(Vector2(0,17),0.98,_gem.lerp(_polish,0.5),true,-1,true)
		if _fine: _line(Vector2(-0.8,16.5),Vector2(0.05,16.2),PEARL,0.52)


func _boss(at: Vector2, radius: float) -> void:
	_canvas.draw_circle(at,radius+1.1,INK,true,-1,true)
	_canvas.draw_circle(at,radius,COPPER,true,-1,true)
	_canvas.draw_circle(at,radius-1.6,BROWN,true,-1,true)
	_canvas.draw_arc(at,radius-0.8,-3.3,-0.5,12,WARM,2.1,true)
	_stone(at,radius*0.49,radius*0.57)


static func _mirror(coords: Array, side: int) -> Array:
	if side == 1: return coords
	var flipped := coords.duplicate()
	for i in range(0,flipped.size(),2): flipped[i] = -flipped[i]
	return flipped


func _pauldron(side: int, metal: Color, rim: Color, trim: Color) -> void:
	# Нижняя кромка каждой пластины перекрывает верх следующей.
	# Между последней пластиной и талией оставляем воздух.
	var glint := metal.lerp(_polish,0.82 if side < 0 else 0.42)
	var deep := EDGE.lerp(metal,0.14)
	var extra := _style == 2 or (_style == 3 and side == -1)
	if extra:
		_panel(_mirror([19,-12,28,-14,29,-7,26,-5,21,-4,19,-7],side),metal,deep,UNDER,1.14)
		_seam(_mirror([21,-5,25,-5.7,28.5,-7.2],side),trim,0.86)
	_panel(_mirror([16,-18,27,-19,29.3,-11,27.7,-9.6,22,-8.4,19,-9.1],side),
			glint,deep,UNDER,1.18)
	_seam(_mirror([19.5,-10.2,22,-9.4,26.8,-10.3,28.5,-11.4],side),rim,0.83)
	_panel(_mirror(CAPS[_style],side),glint,deep,UNDER,1.33)
	var crown := _mirror(CROWNS[_style],side)
	_seam(crown,trim,1.1)
	# Круглая чашка с бликом у внешнего сгиба, без крупной инкрустации.
	_seam(_mirror([15.3,-20.4,18,-22.3,21,-22.7,23.7,-21.6,25.5,-19.5],side),
			Color(glint.lightened(0.35),0.66),1.26)
	if _small: return
	var lift := 0.55 if side < 0 else 0.18
	var polish := glint.lerp(PEARL,lift+_lit*0.26)
	_seam(_mirror([16.7,-20.5,19,-21.7,21,-21.9,22.7,-21.3],side),polish,0.78)
	if _fine:
		for x in [20,25]:
			var p := Vector2(side*x,-16.2 if x==20 else -17.1)
			_canvas.draw_circle(p,0.92,EDGE,true,-1,true)
			_canvas.draw_circle(p-Vector2(0.13,0.19),0.6,trim,true,-1,true)


func _skirt(metal: Color, rim: Color, trim: Color) -> void:
	# Расклёшенный низ собран из отдельных изогнутых полос. Верх
	# спрятан под пояс, на центральной оси виден небольшой прогиб.
	var shade := EDGE.lerp(metal,0.28)
	var pale := metal.lerp(_polish,0.44)
	var split := _style == 2
	var end_y := 33 if _style == 3 else 31
	if split:
		for side in [-1,1]:
			_panel(_mirror([1.2,21,14.4,19,17.4,30,12.7,32.6,2.1,33.2],side),pale,shade,UNDER,1.4)
			_seam(_mirror([2.6,32,12.2,31.4,16.7,29.4],side),trim,0.84)
	else:
		_panel([-15,21,15,21,17.6,28,12,30,0,end_y,-12,30,-17.6,28],pale,shade,UNDER,1.4)
		_seam([-17,27.3,-11.5,29.1,0,end_y-0.9,11.5,29.1,17,27.3],trim,1.0)
	_panel([-13.8,16,13.8,16,15.7,23.9,11,25.1,0,26.5,-11,25.1,-15.7,23.9],pale,shade,UNDER,1.29)
	_seam([-14.7,23.3,-9,24.5,0,25.5,9,24.5,14.7,23.3],rim,0.77)
	_panel([-13,11.9,13,11.9,14.2,19.5,9.3,20.7,0,22,-9.3,20.7,-14.2,19.5],metal,shade,UNDER,1.2)
	_seam([-13.6,18.9,-8,20.1,0,21,8,20.1,13.6,18.9],rim,0.86)
	if _fine:
		for side in [-1,1]:
			_seam(_mirror([7,21,8.5,25.2,10,30.1],side),Color(rim,0.32),0.72)
			for i in 2:
				_canvas.draw_circle(Vector2(side*(11.7+i*1.1),18.4+i*4.4),0.64,trim,true,-1,true)


func _belt(trim: Color) -> void:
	var strap: Color = [Color("744834"),Color("7e4830"),Color("613630"),Color("743729")][_style]
	_panel([-12.9,10.5,0,12.6,12.9,10.5,13.6,14.6,0,16.9,-13.6,14.6],strap,Color("2b1c20"),UNDER,0.93)
	_seam([-12.3,11.4,0,13.3,12.3,11.4],strap.lightened(0.24),0.67)
	var x: float = [0.0,0.0,-3.3,3.8][_style]
	var y := 14.6-absf(x)*0.155
	var clasp := Rect2(x-2.6,y-2.1,5.2,4.2)
	_canvas.draw_rect(clasp,UNDER)
	_canvas.draw_rect(clasp,trim,false,1.0,true)
	if not _small:
		_line(Vector2(x-1,y),Vector2(x+2.9,y),trim,0.81)
		for s in [-1,1]:
			_line(Vector2(s*8,12),Vector2(s*8.4,15.1),BRONZE,1.22)
			_line(Vector2(s*8,12.1),Vector2(s*8.4,14.8),BRASS,0.53)


func _breastplate(metal: Color, rim: Color, trim: Color) -> void:
	# Свет идёт сверху слева. Ширина меняется от пройм к рёбрам и талии,
	# а выступ посередине задаёт центральное ребро и форму нижнего края.
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	const STOPS := [-1.0,-0.83,-0.56,-0.28,-0.06,0.0,0.09,0.42,0.76,1.0]
	const VALUES := [0.26,0.55,0.96,0.81,0.64,0.93,0.35,0.58,0.39,0.14]
	for section: Vector3 in TORSO:
		for i in STOPS.size():
			var u: float = STOPS[i]
			var bow := 1.0-absf(u)*absf(u)
			var p := Vector2(section.x*u,section.y+section.z*bow)
			var rise := 1.0-smoothstep(-9.0,11.0,p.y)
			var tone := EDGE.lerp(metal,float(VALUES[i])*(0.62+0.38*rise))
			var distance := Vector2((p.x+8.7-_lit*3.1)/9.6,(p.y+11.0-_lit*3.0)/10.0)
			var gleam := maxf(0.0,1.0-distance.length_squared())
			points.append(p)
			colors.append(tone.lerp(PEARL,gleam*gleam*(0.44+0.46*_lit)))
	_surface(points,colors,STOPS.size())
	for side in [-1,1]:
		var edge := _mirror([13.6,-23,15.1,-19,16.6,-13,17.2,-8,16.4,-3,14.4,3.6,12.1,8.6,0,11.8],side)
		_seam(edge,UNDER,1.45)
		_seam(_mirror([15.6,-11,16.2,-8,15.3,-3,13.6,3,11.6,7.8,0,10.8],side),rim,0.81)
		match _style:
			1:
				_seam(_mirror([13.4,-15,14.3,-8,12.8,-3.1,8.3,2.7,0,9.3],side),Color(trim,0.9),0.89)
			2:
				_seam(_mirror([12.7,-13,11.2,-5.4,7.3,3.6,4.4,9.1],side),Color(UNDER,0.81),1.05)
				if not _small:
					_seam(_mirror([12,-13,10.4,-5.4,6.6,3.6,3.7,9.1],side),Color(rim,0.71),0.8)
					_seam(_mirror([7.5,-9.1,6.4,-2,2.4,8.9],side),Color(UNDER,0.61),0.73)
			3:
				_seam(_mirror([14.7,-4.8,11.7,-1,7.4,2.4,0,4],side),Color(trim,0.92),1.07)
				if not _small:
					_seam(_mirror([14.6,-3.1,11,1.1,7.4,4,0,6],side),Color(EDGE,0.76),0.79)
	_seam([0,-14,0,-6,0,10.9],Color(rim,0.7),0.74)
	if _fine:
		_line(Vector2(0,-12),Vector2(0,-4),Color(PEARL,0.63+0.27*_lit),0.62)
		_seam([-13.6,-10.7,-12.1,-7.3,-11.6,-6.8],Color(PEARL,0.27),0.49)


func _collar(fur: bool, metal: Color, rim: Color, trim: Color) -> void:
	var high := _style == 2
	var top := -33.0 if high else -30.4
	var lip := -25.3 if high else -23.6
	var point := -12.7 if _style == 3 else -15.5
	if fur:
		_panel([-15,-21,-12.6,-29,-10.2,-28.3,-8.7,-31.6,0,-29,9.6,-31.5,11,-28.6,
				13.1,-29.4,15.5,-20.4,10.9,-15.5,7.1,-16.4,0,-12.1,-6,-16.4,-10.7,-15.4],
				Color("f2ddba"),Color("8a532f"),UNDER,1.14)
	_panel([-10,top+2.8,-7,top+0.7,0,top,7,top+0.7,10,top+2.8,10.3,-21,6,-18.7,0,-17.5,
			-6,-18.7,-10.3,-21],rim,EDGE,UNDER,1.23)
	# Видимый просвет внутри ворота. Эллипс уже плечевого пояса.
	_panel([-8.6,top+3,-6,top+1.9,0,top+1.4,6,top+1.9,8.6,top+3,6.2,top+4.4,
			0,top+5.1,-6.2,top+4.4],UNDER,Color("192a36"),trim,0.77)
	_panel([-11.8,lip,-9,lip+1.5,-5.7,lip+2.7,0,lip+3.6,5.7,lip+2.7,9,lip+1.5,11.8,lip,
			12.7,-20.7,8.3,-17.4,4.2,-15.8,0,point,-4.2,-15.8,-8.3,-17.4,-12.7,-20.7],
			metal.lightened(0.17),EDGE,UNDER,1.08)
	_seam([-12.1,-21,-8.1,-18.1,-4,-16.7,0,point-0.86,4,-16.7,8.1,-18.1,12.1,-21],trim,0.95)
	if _fine:
		_seam([-9.7,lip+1.8,-5.5,lip+3.4,0,lip+4.3,5.5,lip+3.4,9.7,lip+1.8],rim,0.67)
		if fur:
			for side in [-1,1]:
				_seam(_mirror([10.9,-25.2,12.5,-23.8,14,-24.4],side),SUN,1.11)


func _armor(index: int) -> void:
	var fur := index == 23
	var metal: Color = [Color("97b2be"),Color("9fbcc9"),Color("798d9e"),Color("849fae")][_style]
	if fur: metal = metal.lerp(Color("bd8355"),0.54)
	var rim := metal.lerp(PEARL,0.42+0.24*_lit)
	var trim := rim if _style == 2 else BRASS.lerp(SUN,0.18+0.34*_lit)
	_skirt(metal,rim,trim)
	_panel([-13.5,6.4,0,8.1,13.5,6.4,12.6,12.6,0,14.4,-12.6,12.6],metal,EDGE,UNDER,1.01)
	_breastplate(metal,rim,trim)
	_belt(trim)
	for side in [-1,1]: _pauldron(side,metal,rim,trim)
	_collar(fur,metal,rim,trim)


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
