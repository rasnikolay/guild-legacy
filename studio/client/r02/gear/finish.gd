extends RefCounted

# Общая отделка примерки и сумки. На всех размерах свет падает сверху слева.
const RULE := Color("58737c")
const BRASS := Color("bd904e")
const GOLD := Color("ffda8b")
const MINT := Color("83ebc8")
const CORAL := Color("ff9181")
const Glow := preload("res://r02/progress/personal_art.gd")


static func wash(canvas: CanvasItem, box: Rect2, light: Color, dark: Color) -> void:
	var a := box.position
	var b := box.end
	canvas.draw_polygon(PackedVector2Array([a, Vector2(b.x,a.y), b, Vector2(a.x,b.y)]),
			PackedColorArray([light, light.lerp(dark,0.38), dark, light.lerp(dark,0.62)]))


static func _edge(radius: int, minor: int, tone: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = tone
	style.set_border_width_all(width)
	style.set_corner_radius_all(minor)
	style.corner_radius_top_left = radius
	style.corner_radius_bottom_right = radius
	return style


static func plate(canvas: CanvasItem, rect: Rect2, warm: bool) -> void:
	if rect.size.x < 2 or rect.size.y < 2: return
	var major := mini(16,floori(minf(rect.size.x,rect.size.y)*0.25))
	var minor := mini(4,major)
	var light := Color("453329") if warm else Color("1b3440")
	var dark := Color("17181e") if warm else Color("0d2028")
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	# Одинаковая линейная интерполяция на всех треугольниках без видимых стыков.
	for corner in 4:
		var radius := major if corner % 2 == 0 else minor
		var center := Vector2(radius if corner in [0,3] else rect.size.x-radius,
				radius if corner < 2 else rect.size.y-radius)
		for step in 9:
			var p := center + radius*Vector2.from_angle(PI+(corner+step/8.0)*PI*0.5)
			points.append(rect.position+p)
			colors.append(light.lerp(dark, 0.39*p.x/rect.size.x + 0.61*p.y/rect.size.y))
	canvas.draw_polygon(points,colors)
	canvas.draw_style_box(_edge(major,minor,BRASS if warm else RULE,1),rect)


static func socket(canvas: CanvasItem, at: Vector2, radius: float, tone: Color, empty := false) -> void:
	if radius < 3: return
	var box := Rect2(at-Vector2.ONE*radius,Vector2.ONE*radius*2.0)
	var style := _edge(clampi(roundi(radius*0.3),6,16),4,tone,1 if empty else 2)
	style.draw_center = true
	style.bg_color = Color("0d1d25") if empty else Color("08121e")
	if not empty:
		style.shadow_color = Color("00000072")
		style.shadow_size = clampi(roundi(radius*0.09),2,6)
		style.shadow_offset = Vector2(0,2)
	canvas.draw_style_box(style,box)
	if not empty:
		Glow.glow(canvas,at,radius-1,Color(tone,0.23))


# Для пары используется один масштаб, поэтому пропорции полос совпадают с числами.
static func score_base(canvas: CanvasItem, box: Rect2, score: Dictionary, tone: Color, column: float) -> void:
	wash(canvas,box,Color("172d34"),Color("08191f"))
	for y in [box.position.y,box.end.y-1]:
		canvas.draw_line(Vector2(box.position.x,y),Vector2(box.end.x,y),Color("977344"),1)
	if not score.before.is_valid_int() or not score.after.is_valid_int(): return
	var scores := [int(score.before),int(score.after)]
	var peak := maxi(scores[0],scores[1])
	if peak <= 0 or mini(scores[0],scores[1]) < 0: return
	var span := Vector2.RIGHT * (column-16)
	for i in 2:
		var left := Vector2(box.position.x+8 if i == 0 else box.end.x-column+8,box.end.y-11)
		canvas.draw_line(left,left+span,Color("2a434e"),4,true)
		if scores[i] > 0:
			canvas.draw_line(left,left+span*scores[i]/peak,Color("edbe75") if i == 0 else tone,4,true)
