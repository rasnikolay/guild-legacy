extends Control

# Рисунок содержит только окружение. Имя и девиз остаются в форме.
const ENTRANCE := preload("res://r02/insignia/entrance.png")
const Idle := preload("res://r02/insignia/idle.gd")


func _ready() -> void:
	$Founder.tailored = true
	$Founder.identify(0,false)
	$Shadow.add_child(Idle.new($Founder))


func _draw() -> void:
	draw_texture_rect(ENTRANCE,Rect2(0,0,544,470),false)
	draw_rect(Rect2(3,3,538,464),Color("b49b69"),false,1)
	draw_rect(Rect2(8,8,528,454),Color("ba925e75"),false,1)
