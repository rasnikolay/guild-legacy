extends Node2D

# Неподвижный лист шире окна. При осмотре смещается весь слой,
# рельеф и вода не перерисовываются для каждого положения камеры.
const DEEP := Color("102b39")
const MOSS := Color("446058")
const SUN := Color("d7b574")
const RIVER := [Vector2(-56,305),Vector2(103,275),Vector2(214,294),Vector2(338,227),
	Vector2(439,219),Vector2(512,244),Vector2(630,210),Vector2(676,159),Vector2(790,141),
	Vector2(910,178),Vector2(1018,168),Vector2(1112,119),Vector2(1201,144),Vector2(1289,223),
	Vector2(1436,212),Vector2(1546,164),Vector2(1654,167),Vector2(1820,210)]


func _draw() -> void:
	draw_polygon(PackedVector2Array([Vector2(0,0),Vector2(1780,0),Vector2(1780,360),Vector2(0,360)]),
		PackedColorArray([Color("344a53"),Color("51605f"),Color("283d3a"),Color("365550")]))
	for x in range(0,1810,148):
		var y := 55.0 + 34.0*cos(x*0.02)
		_ridge(Vector2(x,y),87 + 27*sin(x*0.08),Color("618081"),Color("283f4b"))
		_ridge(Vector2(x+68,y+31),67 + 18*sin(x*0.035),Color("7e8d82"),Color("243942"))
	for cluster in [Vector2(96,197),Vector2(242,117),Vector2(443,103),Vector2(530,208),
			Vector2(711,291),Vector2(888,113),Vector2(1038,271),Vector2(1228,141),Vector2(1502,77)]:
		for i in 12:
			var at: Vector2 = cluster + Vector2(49*sin(i*2.7),i*3-18)
			_tree(at,14 + i%5*3)
	_water()
	for x in range(0,1800,96):
		var y := 369.0 - 20.0*cos(x*0.03)
		_ridge(Vector2(x,y),53 + 22*cos(x*0.04),MOSS,DEEP)
		_tree(Vector2(x+31,y-25),36)
		_tree(Vector2(x+18,y-23),24)


func _water() -> void:
	var banks := PackedVector2Array()
	for i in RIVER.size()-1:
		var a: Vector2 = RIVER[maxi(0,i-1)]
		var b: Vector2 = RIVER[i]
		var c: Vector2 = RIVER[i+1]
		var d: Vector2 = RIVER[mini(i+2,RIVER.size()-1)]
		for j in 8:
			banks.append(b.cubic_interpolate(c,a,d,j/8.0))
	for width in [65,53,43,38,33]:
		var color: Color = {65:Color("253e3b"),53:Color("879070"),43:SUN,38:DEEP,33:Color("266073")}[width]
		draw_polyline(banks,color,width,true)
	for i in range(2,banks.size()-2,3):
		var dir := (banks[i+1] - banks[i]).normalized()
		var p := banks[i] + dir.orthogonal()*sin(i*4.3)*10
		draw_line(p-dir*10,p+dir*6,Color("98d3be96"),1.5,true)
		draw_line(p+dir.orthogonal()*3,p+dir*9+dir.orthogonal()*3,Color("f7dea669"),1,true)


func _ridge(base: Vector2, height: float, light: Color, dark: Color) -> void:
	var peak := base + Vector2(0,-height)
	var tip := base + Vector2(-height*0.98,0)
	var foot := base + Vector2(-height*0.18,-height*0.14)
	draw_colored_polygon(PackedVector2Array([tip,peak,base+Vector2(height*0.9,0),foot]),dark)
	draw_colored_polygon(PackedVector2Array([tip,peak,peak+Vector2(-height*0.14,height*0.5),foot]),light)
	draw_polyline(PackedVector2Array([tip,peak,peak+Vector2(height*0.21,height*0.24)]),Color("cfccad83"),1.5,true)
	if height > 72:
		draw_colored_polygon(PackedVector2Array([peak+Vector2(-20,21),peak,peak+Vector2(17,19),
			peak+Vector2(4,14),peak+Vector2(-4,25),peak+Vector2(-8,15)]),Color("e3e1cb"))


func _tree(at: Vector2, h: float) -> void:
	var tip := at + Vector2(0,-h)
	var bough := at + Vector2(-h*0.33,0)
	draw_colored_polygon(PackedVector2Array([bough,tip,at+Vector2(h*0.35,0)]),Color("122f32"))
	draw_colored_polygon(PackedVector2Array([bough,tip,at-Vector2(0,h*0.23)]),Color("638673"))
