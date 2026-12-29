extends Control

const ROLES := {
	"swordsman": "Мечник", "sweeper": "Рубака", "defender": "Защитник",
	"guard": "Страж", "breaker": "Пробойник", "healer": "Лекарь",
}
const RIM := Color("ebc581")
const STEEL := Color("f6f0da")
const SHADE := Color("91b9bc")
const SECONDARY := {"sweep":"sweeper", "brace_hit":"defender", "cover":"guard",
	"sunder":"breaker", "mend":"healer"}
var _id := ""


static func from_build(hero: Dictionary) -> String:
	var build: Variant = hero.get("build")
	var id: Variant = hero.get("hero_id")
	if not id is String or id.is_empty() or not build is Dictionary:
		return ""
	if build.get("hero_id") != id or not build.has("secondary"):
		return ""
	return "swordsman" if build.secondary == null else SECONDARY.get(build.secondary, "")


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func present(id: Variant) -> void:
	_id = id if id is String and ROLES.has(id) else ""
	visible = not _id.is_empty()
	accessibility_name = ROLES.get(_id, "")
	queue_redraw()


func _draw() -> void:
	if _id.is_empty():
		return
	var unit := minf(size.x, size.y) / 36.0
	draw_set_transform(size * 0.5, 0, Vector2.ONE * unit)
	var rim := PackedVector2Array([Vector2(-15,-12), Vector2(0,-16), Vector2(15,-12),
		Vector2(14,5), Vector2(9,11), Vector2(0,16), Vector2(-9,11), Vector2(-14,5)])
	draw_colored_polygon(rim, Color("10222c"))
	rim.append(rim[0])
	draw_polyline(rim, RIM, 1.8, true)
	match _id:
		"swordsman":
			_stroke(-7,7,5,-5,RIM)
			_stroke(-7,0,0,7,RIM)
			draw_colored_polygon(PackedVector2Array([Vector2(-4,1), Vector2(5,-9),
				Vector2(10,-10), Vector2(9,-5), Vector2(-1,4)]), STEEL)
			_stroke(-1,2,7,-7,SHADE,1.5)
		"sweeper":
			_stroke(-6,8,2,-10,RIM)
			draw_colored_polygon(PackedVector2Array([Vector2(-8,-9), Vector2(8,-5),
				Vector2(11,-1), Vector2(7,4), Vector2(0,-2), Vector2(-8,-4)]), STEEL)
			_stroke(7,3,10,-1,SHADE,2)
		"defender":
			draw_colored_polygon(PackedVector2Array([Vector2(-9,-7), Vector2(9,-7),
				Vector2(7,3), Vector2(0,10), Vector2(-7,3)]), STEEL)
			draw_colored_polygon(PackedVector2Array([Vector2(0,-7), Vector2(9,-7),
				Vector2(7,3), Vector2(0,10)]), SHADE)
			draw_circle(Vector2.ZERO,3,Color("19383e"))
		"guard":
			_stroke(0,-6,0,10,RIM)
			_stroke(-6,-2,6,-2,STEEL)
			draw_colored_polygon(PackedVector2Array([Vector2(0,-12),Vector2(5,-5),
				Vector2(0,-2),Vector2(-5,-5)]),STEEL)
			_stroke(-8,-6,-6,3,SHADE,2)
			_stroke(8,-6,6,3,SHADE,2)
		"breaker":
			_stroke(-6,8,2,-6,RIM)
			_stroke(-5,-9,9,-1,STEEL,6)
			_stroke(-6,-5,-2,-12,SHADE)
		"healer":
			_stroke(0,-10,0,8,STEEL,6)
			_stroke(-9,-1,9,-1,STEEL,6)
			draw_circle(Vector2(0,-1),2.5,Color("216458"))


func _stroke(x: float, y: float, u: float, v: float, tone: Color, width := 3.0) -> void:
	draw_line(Vector2(x,y), Vector2(u,v), tone, width, true)
