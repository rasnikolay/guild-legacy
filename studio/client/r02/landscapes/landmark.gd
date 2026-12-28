extends RefCounted

const DARK := Color("10252b")
const BRASS := Color("e6bb72")
const PALE := Color("f5e3b8")
const TILE := Color("bc5d3b")
const SHALE := Color("779699")


# В локальных координатах медальона, после установки масштаба картой.
static func draw(canvas: CanvasItem, id: int) -> void:
	match id:
		0:
			_tower(canvas,0,13,31)
			canvas.draw_circle(Vector2(0,5),6,DARK)
			canvas.draw_rect(Rect2(-6,5,12,9),DARK)
			canvas.draw_line(Vector2(-18,14),Vector2(18,14),BRASS,3,true)
		1,11:
			for side in [-1,1]:
				var p := Vector2(9*side,-18 if side < 0 else -12)
				var foot := Vector2(21*side,13)
				var start := Vector2(-4*side,13)
				canvas.draw_colored_polygon(PackedVector2Array([p,foot,start]),PALE if id == 11 else SHALE)
				canvas.draw_colored_polygon(PackedVector2Array([p,foot,Vector2(10*side,13)]),Color("45616c"))
				canvas.draw_colored_polygon(PackedVector2Array([p,p+Vector2(-5,12),p+Vector2(5,12)]),Color.WHITE)
			if id == 11:
				canvas.draw_line(Vector2(-16,17),Vector2(15,17),BRASS,2,true)
		2:
			for x in [-12,11,0]:
				var y := 0 if x == 0 else 8
				canvas.draw_line(Vector2(x,y),Vector2(x,14),BRASS,3,true)
				canvas.draw_colored_polygon(PackedVector2Array([Vector2(x,-20+y),Vector2(x+9,6+y),Vector2(x-9,6+y)]),
					Color("93d0a5") if x == 0 else Color("4a9182"))
			canvas.draw_line(Vector2(-14,17),Vector2(14,17),SHALE,2,true)
		10:
			canvas.draw_line(Vector2(0,-21),Vector2(0,8),BRASS,2,true)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(3,-18),Vector2(17,4),Vector2(3,4)]),PALE)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(-4,-13),Vector2(-4,4),Vector2(-15,4)]),TILE)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(-20,7),Vector2(20,7),Vector2(11,15),Vector2(-12,15)]),BRASS)
		12:
			for side in [-1,1]:
				canvas.draw_line(Vector2(-14*side,16),Vector2(15*side,-17),PALE,4,true)
				canvas.draw_line(Vector2(-15*side,3),Vector2(-3*side,15),BRASS,3,true)
		13:
			canvas.draw_arc(Vector2(0,11),15,PI,TAU,24,PALE,5,true)
			canvas.draw_line(Vector2(-18,-7),Vector2(18,-7),BRASS,3,true)
			for x in [-17,17]:
				canvas.draw_line(Vector2(x,-14),Vector2(x,10),BRASS,4,true)
			canvas.draw_line(Vector2(-15,15),Vector2(15,15),SHALE,3,true)
		14:
			_tower(canvas,-10,14,24)
			_tower(canvas,10,14,24)
			canvas.draw_line(Vector2.ZERO,Vector2(0,13),DARK,5)
		_:
			canvas.draw_circle(Vector2.ZERO,7,BRASS)


static func _tower(canvas: CanvasItem, x: int, y: int, h: int) -> void:
	canvas.draw_rect(Rect2(x-9,y-h+6,18,h-6),PALE)
	canvas.draw_rect(Rect2(x+2,y-h+6,7,h-6),SHALE)
	canvas.draw_colored_polygon(PackedVector2Array([Vector2(x-12,y-h+6),Vector2(x,y-h-5),
		Vector2(x+12,y-h+6)]),TILE)
	canvas.draw_line(Vector2(x-12,y-h+6),Vector2(x+12,y-h+6),BRASS,2)
