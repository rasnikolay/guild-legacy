extends RefCounted

const Founder := preload("res://actors/a/actor.tscn")
const Hood := preload("res://actors/company/hood.gd")
const Copper := preload("res://actors/company/copper.gd")


# Порядок в строю меняется независимо от идентификатора героя.
static func make(hero_id: int) -> Node2D:
	match hero_id:
		1: return Founder.instantiate()
		3: return Copper.new()
		_: return Hood.new()
