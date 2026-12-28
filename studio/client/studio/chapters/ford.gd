extends RefCounted

# Узлы сняты с авторской панорамы. Между остановками они ведут героя по
# середине тропы, включая пролёт моста и поворот перед воротами.
const Trail := preload("trail.gd")
const ART := preload("ford.png")
const KNOTS := [
	Vector2(88,457),Vector2(146,448),Vector2(190,432),Vector2(247,392),
	Vector2(292,364),Vector2(349,349),Vector2(411,355),Vector2(462,378),
	Vector2(496,415),Vector2(549,470),Vector2(609,504),Vector2(660,523),
	Vector2(692,527),Vector2(730,521),Vector2(794,503),Vector2(838,502),
	Vector2(885,509),Vector2(923,516),Vector2(961,511),Vector2(1009,486),
	Vector2(1070,465),Vector2(1120,468),Vector2(1178,490),Vector2(1230,507),
	Vector2(1294,515),Vector2(1335,510),Vector2(1368,499),Vector2(1406,470),
	Vector2(1419,441),Vector2(1414,412),Vector2(1433,383),Vector2(1493,356)
]
const STOPS := [0,3,6,9,12,17,20,23,26,31]
const ROWS := [0,0,-1,0,1,1,0,1,0,-1]
const SKY := Color("091722")

# У узкого окна оставляем поля под подписи, чтобы не вытягивать пейзаж.
static func frame(size: Vector2) -> Rect2:
	var height := minf(480.0,480.0*0.78*size.x/maxf(1.0,size.y))
	return Rect2(0,(480.0-height)/2.0,840,height)


static func route(size: Vector2) -> Trail:
	var rect := frame(size)
	var points := PackedVector2Array()
	for point: Vector2 in KNOTS:
		points.append(rect.position+point*rect.size/ART.get_size())
	return Trail.new(points,PackedInt32Array(STOPS))


# На компактном поле чередуем высоту знаков. Тропа под ними остаётся на месте.
static func center(index: int, anchor: Vector2, size: Vector2) -> Vector2:
	if size.x>=548: return anchor
	var height := minf(size.y,size.x*0.78)
	if index==0: return Vector2(maxf(23,anchor.x),anchor.y)
	var x := maxf(69,anchor.x) if index==1 else anchor.x
	var middle := size.y*0.5-height*0.039
	if index>=5: middle=size.y*0.5+height*0.03-21.5
	return Vector2(x,middle+45.0*ROWS[index])
