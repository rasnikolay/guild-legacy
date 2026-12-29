extends Control

# Из school.html перенесены зал, портреты и два слоя знамени.
# Рамка героя и ткань подстраиваются под доступное место, герб остаётся круглым.
const UI := preload("ui.gd")
const Mastery := preload("mastery.gd")
const BANNERS := preload("mastery/banners.svg")
const HALL := preload("mastery/hall.svg")
const HEROES := [preload("mastery/left.svg"), preload("mastery/right.svg"), preload("mastery/third.svg")]
const SIGNS := {
	"sweep":0, "brace_hit":1, "momentum":2, "vigor":3,
	"cover":1, "formation_guard":3, "warden":0,
	"sunder":2, "focus":0, "breaker":3,
	"mend":1, "medic":3, "assault":2, "defense":1,
}
var portrait := TextureRect.new()
var _shade := TextureRect.new()
var _hero_width := 0.0
var _cloth := 0.0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for layer in [portrait,_shade]:
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.clip_contents = true
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0.0,0.44,0.62,0.82,1.0])
	fade.gradient.colors = PackedColorArray([Color("070d1700"),Color("070d1700"),
		Color("070d1788"), Color("070d17ee"),Color("070d17fa")])
	fade.fill_to = Vector2.DOWN
	_shade.texture = fade


func arrange(width: float, left: float, style: int) -> void:
	size = Vector2(width,720)
	_hero_width = left
	_cloth = clampf(width * 0.112, 104, 140)
	portrait.texture = HEROES[style]
	for layer in [portrait, _shade]:
		layer.position = Vector2(0,84)
		layer.size = Vector2(left,420)
	queue_redraw()


static func medallion(button: Button, style: int, detailed: bool) -> void:
	if not detailed:
		Mastery.emblem(button, Rect2(6, (button.size.y-50)/2, 50,50), 2+style)
		return
	var radius := minf(31, button.size.x/2-5)
	var center := Vector2(button.size.x/2, 34)
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 64:
		var ray := Vector2.from_angle(TAU * i / 64)
		points.append(center + ray * radius)
		uvs.append((Vector2(134,136)+ray*130)/Vector2(310,424))
	if button.button_pressed:
		for i in 6:
			button.draw_circle(center, radius+i*3, Color("f5b3580d"), true, -1, true)
	button.draw_colored_polygon(points, Color.WHITE, uvs, HEROES[style])
	button.draw_arc(center,radius,0,TAU,64,UI.BRONZE,1,true)
	if button.button_pressed or button.is_hovered():
		button.draw_arc(center,radius+3,0,TAU,64,UI.FOCUS,1.5,true)


func dress(button: Button, id: String, rect: Rect2, zoom: float) -> void:
	button.position = rect.position
	button.size = rect.size
	var title := button.get_child(0) as Label
	var status := button.get_child(1) as Label
	var narrow := rect.size.x < 160
	var top := _cloth + 3
	var px := roundi((19 if narrow else 24)*zoom)
	var font := title.get_theme_font("font")
	for word in title.text.split(" "):
		while px > 16 and font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x:
			px -= 1
	title.add_theme_font_size_override("font_size", px)
	title.position = Vector2(0, top)
	title.size = Vector2(rect.size.x, rect.size.y - top - 31)
	Mastery.fit(status, Rect2(0,rect.size.y-30,rect.size.x,28), roundi(16*zoom))
	button.set_meta("insignia", SIGNS.get(id, 0))
	button.queue_redraw()


func banner(button: Button) -> void:
	var sign: int = button.get_meta("insignia",0)
	var cloth := Rect2(0,0,button.size.x,_cloth)
	var selected := button.button_pressed or button.has_focus()
	var fabric := Rect2(sign*416,0,416,392)
	button.draw_texture_rect_region(BANNERS,cloth, fabric, Color(Color.WHITE, 1 if selected or button.is_hovered() else 0.74))
	var side := minf(button.size.x - 6, _cloth - 22)
	var center := Vector2(button.size.x/2, _cloth/2 + 2)
	var medal := Rect2(center - Vector2.ONE * side/2, Vector2.ONE * side)
	var mark := Rect2(sign*416+24,400,368,368)
	button.draw_texture_rect_region(BANNERS,Rect2(medal.position+Vector2.DOWN*5,medal.size),mark,Color("00000092"))
	button.draw_texture_rect_region(BANNERS,medal,mark)
	if button.get_meta("locked",false):
		Mastery.lock(button,center+Vector2(0.31,0.32)*side)
	if selected or button.is_hovered():
		button.draw_arc(center,side*0.43,0,TAU,80,UI.FOCUS,2,true)
		var bar := Vector2(center.x,button.size.y-2)
		button.draw_line(bar+Vector2.LEFT*32,bar+Vector2.RIGHT*32,UI.GOLD,2,true)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0d1420"))
	draw_texture_rect(HALL, Rect2(0,84,size.x,530), false)
	draw_rect(Rect2(0,504,_hero_width,110), Color("101825"))
	draw_rect(Rect2(_hero_width,382,size.x-_hero_width,232), Color("0f1f2ae8"))

	draw_texture_rect_region(BANNERS, Rect2(30,14,56,56), Rect2(48,808,320,320))
	draw_line(Vector2(_hero_width+32,156),Vector2(size.x-32,156),UI.BRONZE,4)
	for y in [2,83,614,700]:
		draw_line(Vector2(0,y),Vector2(size.x,y), UI.BRONZE)
	draw_line(Vector2(_hero_width,382),Vector2(size.x,382),UI.RULE)
	draw_line(Vector2(0,504),Vector2(_hero_width,504),UI.BRONZE)
	draw_line(Vector2(_hero_width,84),Vector2(_hero_width,614),UI.BRONZE)
