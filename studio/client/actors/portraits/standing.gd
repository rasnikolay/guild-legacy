extends "res://r02/progress/personal_art.gd"

## На листе три самостоятельные иллюстрации в базовой одежде.
## Отдельная область для каждого героя, независимо от имени и порядка в отряде.
const ATLAS := preload("res://actors/portraits/standing.webp")
const REGIONS := {
	1: Rect2(0,0,532,941),
	2: Rect2(534,0,483,941),
	3: Rect2(1022,0,638,941),
}

var region := Rect2()


func present(id: String, caption: String) -> void:
	super(id,caption)
	region = REGIONS.get(int(id),Rect2()) if id.is_valid_int() else Rect2()


func _draw() -> void:
	if portrait == null:
		return
	if not region.has_area():
		super()
		return
	var extent := region.size * minf(size.x/region.size.x,size.y/region.size.y)
	var origin := (size-extent)*0.5
	var rect := Rect2(origin,extent)
	draw_texture_rect_region(ATLAS,rect,region)
	var clear := Color(SHADE,0)
	var feather := minf(30.0,extent.x*0.095)
	for x in [origin.x,rect.end.x]:
		var inner: float = x+feather if x==origin.x else x-feather
		draw_polygon(PackedVector2Array([Vector2(x,origin.y),Vector2(inner,origin.y),
				Vector2(inner,rect.end.y),Vector2(x,rect.end.y)]),
				PackedColorArray([SHADE,clear,clear,SHADE]))
	for y in [origin.y,rect.end.y]:
		var inner: float = y+extent.y*0.04 if y==origin.y else y-extent.y*0.07
		draw_polygon(PackedVector2Array([Vector2(origin.x,y),Vector2(origin.x,inner),
				Vector2(rect.end.x,inner),Vector2(rect.end.x,y)]),
				PackedColorArray([SHADE,clear,clear,SHADE]))
