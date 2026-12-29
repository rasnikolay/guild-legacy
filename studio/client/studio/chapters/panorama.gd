extends RefCounted

const Trail := preload("trail.gd")
const Maps := preload("scenery/routes.gd")
const SKY := Color("091722")
const LOGICAL := Vector2(840,480)
const MIN_FIELD := Vector2(386,343)


# Поле до первой раскладки может иметь нулевой размер. Высоту рисунка
# ограничивают и пропорции окна, и место под подписи над и под дорогой.
static func frame(size: Vector2,index: int) -> Rect2:
	var map: Dictionary=Maps.MAPS[index]
	var w := maxf(size.x,MIN_FIELD.x)
	var h := maxf(size.y,MIN_FIELD.y)
	var low := 1.0
	var high := 0.0
	for i: int in map.stops:
		var y: float=map.knots[i].y/map.pixels.y
		low=minf(low,y)
		high=maxf(high,y)
	var fh := minf(h,w*0.72)
	fh=minf(fh,(h-111)/maxf(high-low,0.01))
	fh=minf(fh,(h-59)/maxf(high,0.01))
	fh=minf(fh,(h-52)/maxf(1.0-low,0.01))
	var top := minf((h-fh)*0.5,h-59-fh*high)
	top=maxf(maxf(0.0,52-fh*low),minf(h-fh,top))
	return Rect2(0,top*LOGICAL.y/h,LOGICAL.x,fh*LOGICAL.y/h)


static func route(index: int,size: Vector2) -> Trail:
	var rect := frame(size,index)
	var map: Dictionary=Maps.MAPS[index]
	var points := PackedVector2Array()
	for point: Vector2 in map.knots:
		points.append(rect.position+point*rect.size/map.pixels)
	return Trail.new(points,PackedInt32Array(map.stops))


# Двигаем только знаки. На каждой оси границы распространяются вдоль
# указанных пар, затем усредняем два размещения с противоположных сторон.
# Запас 2 пикселя оставляет точку дороги внутри кнопки после округления.
static func markers(index: int,trail: Trail,size: Vector2,diameter: float) -> PackedVector2Array:
	var field := size.max(MIN_FIELD)
	var points := PackedVector2Array()
	for stop in trail.stops:
		points.append(stop*field/LOGICAL)
	var radius := diameter*0.5
	var gap := diameter+1.15
	for axis in 2:
		var low := 0.65 if axis==0 else 46.65
		var high := field[axis]-(0.65 if axis==0 else 53.65)
		var lo := PackedFloat64Array()
		var hi := PackedFloat64Array()
		for p in points:
			lo.append(maxf(low+radius,p[axis]-radius+2))
			hi.append(minf(high-radius,p[axis]+radius-2))
		var forward: Array=Maps.MAPS[index].edges[axis]
		var backward := forward.duplicate()
		backward.reverse()
		for pair: Array in forward:
			lo[pair[1]]=maxf(lo[pair[1]],lo[pair[0]]+gap)
		for pair: Array in backward:
			hi[pair[0]]=minf(hi[pair[0]],hi[pair[1]]-gap)
		var left := PackedFloat64Array()
		for i in points.size():
			assert(lo[i]<=hi[i]+0.0001,"Проверьте пары знаков участка %d"%index)
			left.append(clampf(points[i][axis],lo[i],hi[i]))
		var right := left.duplicate()
		for pair: Array in forward:
			left[pair[1]]=maxf(left[pair[1]],left[pair[0]]+gap)
		for pair: Array in backward:
			right[pair[0]]=minf(right[pair[0]],right[pair[1]]-gap)
		for i in points.size():
			points[i][axis]=(left[i]+right[i])*0.5
	return points
