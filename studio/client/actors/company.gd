extends RefCounted

const Founder := preload("res://actors/a/actor.tscn")
const Hood := preload("res://actors/company/hood.gd")
const Copper := preload("res://actors/company/copper.gd")


# Если дерево персонажа ещё не определено, номер отличает его от любого
# другого бойца. Выпуск с неполным списком должна поймать проверка.
class Marker extends "res://features/actors/actor.gd":
	var number: String

	func _init(id: int) -> void:
		number = str(id)

	func _draw() -> void:
		var at := Vector2(0,-29)
		draw_circle(at,17,Color("19343e"),true,-1,true)
		draw_circle(at,17,Color("dab56e"),false,1.5,true)
		draw_string(ThemeDB.fallback_font,at+Vector2(-16,5),number,HORIZONTAL_ALIGNMENT_CENTER,32,14)


# Порядок в строю меняется независимо от идентификатора героя.
static func make(hero_id: int) -> Node2D:
	match hero_id:
		1: return Founder.instantiate()
		2: return Hood.new()
		3: return Copper.new()
		_: return Marker.new(hero_id)


static func dress(unit: Node2D, worn: Dictionary) -> void:
	if unit is Marker: return
	unit.set_blade(worn.get("wide",false))
	unit.set_gear(worn.get("chest",false),worn.get("gloves",false),worn.get("boots",false))
	unit.set_shapes(worn.get("shapes",{}))
