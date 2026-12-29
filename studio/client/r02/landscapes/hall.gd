extends Node2D

const PLATE := preload("res://r02/landscapes/hall.png")
const GLOW := preload("res://features/room_details/light.svg")
const WATER := Vector2(731,203)
const HEARTH := Vector2(1150,177)
const ICE := Color("a4fff8")
const FIRE := Color("ffa342")
var _time := -1.0


func _init() -> void:
	var stone := Sprite2D.new()
	stone.texture = PLATE
	stone.centered = false
	stone.position.y = 80
	stone.scale = Vector2(1280,540) / PLATE.get_size()
	stone.show_behind_parent = true
	add_child(stone)


# Единые часы боя, в том числе при показе уходящего зала.
func seek(seconds: float) -> void:
	var sample_time := floorf(30.0 * seconds) / 30.0
	if _time == sample_time:
		return
	_time = sample_time
	queue_redraw()


func _draw() -> void:
	var t := _time
	var flare := 0.6 + 0.25*sin(8*t) + 0.15*sin(13*t)
	draw_texture_rect(GLOW,Rect2(HEARTH-Vector2(96,75),Vector2(192,150)),false,Color(FIRE,0.28*flare))
	# Слабый двойник огня на мокром камне.
	for i in 9:
		var y := 228.0 + i*5.7
		var length := 3.0 + 8.0*absf(sin(i+3*t))
		var x := HEARTH.x + sin(i*8.2+t)*7.0
		draw_line(Vector2(x-length,y),Vector2(x+length,y),Color(FIRE,flare*(0.34-i*0.034)),1.6,true)
	for i in 6:
		var p := fposmod(t*0.73+i*0.39,1)
		var ember := HEARTH + Vector2(8*sin(t*4+i*12)+14*p,-7-36*p)
		draw_line(ember,ember+Vector2(-1,3),Color("ffdc86",sin(PI*p)),1.5,true)
	draw_texture_rect(GLOW,Rect2(WATER-Vector2(75,41),Vector2(150,82)),false,Color(ICE,0.15+0.03*sin(t*5)))
	for i in 11:
		var p := fposmod(t*(1.15+i%3*0.11)+i*0.43,1)
		var drop := WATER + Vector2(sin(9.7*i)*8,-62+55*p*p)
		draw_line(drop,drop+Vector2(0,3+6*p),Color(ICE,0.55*sin(p*PI)),1.2,true)
		var spray := WATER + Vector2(3.0+21.0*p,-24*p*(1-p)).rotated(sin(i*3.1)*0.22)
		if i%2 == 0:
			spray.x = 2*WATER.x-spray.x
		draw_circle(spray,1.3,Color(ICE,1.0-p))
	for i in 16:
		var p := fposmod(t*0.15+i*0.317,1)
		var mote := Vector2(174+127*p+58*sin(i*3.3+t*0.24),108+170*p)
		draw_circle(mote,0.8+i%3*0.28,Color("ffefb0",0.67*sin(p*PI)),true,-1,true)
