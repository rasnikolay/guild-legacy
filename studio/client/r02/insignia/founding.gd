extends Control

# Иллюстрация на обложке. Здесь ещё нет снимка кампании и выбранного имени.
const SKY := preload("res://places/a/depth.svg")
const RIDGE := preload("res://places/a/middle.svg")
const FLOOR := preload("res://places/a/ground.svg")
const LIGHT := preload("res://features/room_details/light.svg")
const INK := Color("0d1922")
const GOLD := Color("e6ba72")
const CENTER := Vector2(272,214)


func _ready() -> void:
	$Founder.tailored = true
	$Founder.identify(0,false)
	$Founder.pose("idle",0.0,Vector2(2,-1))
	$Shadow.draw.connect(_shadow)
	$Shadow.queue_redraw()


func _shadow() -> void:
	# Сухие плиты заканчиваются на y=418. Тень остаётся на камне.
	$Founder.cast_on($Shadow,$Founder.position,Vector2(-0.42,0.09),0.31,0.0)


func _draw() -> void:
	draw_rect(Rect2(0,0,544,470),INK)
	draw_texture_rect(SKY,Rect2(-212,30,960,285),false,Color("ffe7bb"))
	draw_texture_rect(LIGHT,Rect2(165,-24,362,297),false,Color("ffcc7bbd"))
	draw_circle(Vector2(346,124),31,Color("fff1ba"),true,-1,true)
	draw_texture_rect(RIDGE,Rect2(-212,30,960,285),false,Color("a7a5a4"))
	draw_texture_rect(FLOOR,Rect2(-212,210,960,360),false,Color("9697a0"))
	draw_texture_rect(LIGHT,Rect2(66,72,506,345),false,Color("ffe3a1af"))
	_causeway()
	_arch()
	for side in [-1,1]:
		_pillar(side)
	draw_colored_polygon(PackedVector2Array([Vector2(349,110),Vector2(464,290),
		Vector2(260,417),Vector2(46,386)]),Color("ffdd9516"))
	_threshold()
	draw_rect(Rect2(3,3,538,464),Color("b49b69"),false,1)
	draw_rect(Rect2(8,8,528,454),Color("ba925e75"),false,1)


func _causeway() -> void:
	# Лучи швов сходятся к освещённому просвету, у ног лежат крупные плиты.
	var vanishing := Vector2(333,235)
	for row in 6:
		var near := 12.0 + 5.2 * (row+1) * (row+1)
		var far := 12.0 + 5.2 * row * row
		for i in range(-4,4):
			var k := (i + (0.5 if row%2 else 0.0))*0.79
			var slab := PackedVector2Array([vanishing + Vector2(k*far,far),
				vanishing + Vector2((k+0.79)*far,far),vanishing + Vector2((k+0.79)*near,near),
				vanishing + Vector2(k*near,near)])
			var stone := Color("eac58b").lerp(Color("384247"),0.13*row + 0.07*absf(k))
			draw_colored_polygon(slab,stone)
			draw_polyline(slab,Color("131e2877"),1.4,true)
			draw_line(slab[2]-Vector2(0,2),slab[3]-Vector2(0,2),Color("ffe2aa55"),1,true)


func _arch() -> void:
	draw_arc(CENTER,254,PI,TAU,56,INK,148,true)
	for i in 17:
		var a := Vector2.from_angle(PI + PI*i/17.0)
		var b := Vector2.from_angle(PI + PI*(i+1)/17.0)
		var radius := 165.0 if i == 8 else 181.0
		var stone := PackedVector2Array([CENTER+a*radius,CENTER+b*radius,CENTER+b*248,CENTER+a*248])
		draw_colored_polygon(stone,Color("283744").lerp(Color("645e50"),0.17*(i%4)))
		draw_polyline(stone,INK,3,true)
		draw_line(stone[0],stone[1],GOLD if i == 8 else Color("8c846f"),4,true)
		draw_line(stone[0]+a*8,stone[1]+b*8,Color("131e2a"),2,true)
	draw_arc(CENTER,208,PI,TAU,54,Color("ad8455"),2,true)
	draw_colored_polygon(PackedVector2Array([Vector2(272,12),Vector2(284,28),
		Vector2(272,45),Vector2(260,28)]),GOLD)
	draw_circle(Vector2(272,28),5,INK)


func _pillar(side: int) -> void:
	draw_set_transform(Vector2(272,0),0,Vector2(side,1))
	draw_rect(Rect2(180,212,98,220),INK)
	for i in 4:
		var y := 214 + 44*i
		draw_rect(Rect2(183,y,90,41),Color("283844"))
		draw_rect(Rect2(182,y,14,41),Color("716454"))
		draw_line(Vector2(182,y),Vector2(182,y+41),GOLD,2)
	for y in [204,351,385]:
		draw_rect(Rect2(165,y,115,23),INK)
		draw_rect(Rect2(168,y+2,112,12),Color("4b5255"))
		draw_line(Vector2(168,y+2),Vector2(263,y+2),Color("998468"),3)
	# Узкое полотнище и ромб повторяют цвета плаща и застёжки основателя.
	draw_colored_polygon(PackedVector2Array([Vector2(207,16),Vector2(257,16),Vector2(253,245),
		Vector2(230,280),Vector2(210,247)]),Color("612e2d"))
	draw_colored_polygon(PackedVector2Array([Vector2(211,16),Vector2(241,16),
		Vector2(232,268),Vector2(212,244)]),Color("9d452f"))
	draw_polyline(PackedVector2Array([Vector2(231,71),Vector2(248,112),Vector2(231,153),
		Vector2(215,112),Vector2(231,71)]),GOLD,2,true)
	draw_circle(Vector2(231,112),6,GOLD)
	draw_line(Vector2(210,233),Vector2(252,233),GOLD,3)
	draw_set_transform(Vector2.ZERO)


func _threshold() -> void:
	draw_rect(Rect2(0,418,544,52),INK)
	draw_rect(Rect2(0,418,544,8),Color("665749"))
	draw_line(Vector2(0,418),Vector2(544,418),GOLD,2)
	draw_line(Vector2(153,400),Vector2(383,400),Color("fff4d0"),3,true)
	for x in [153,383]:
		draw_circle(Vector2(x,400),4,Color("fff4d0"))
