extends RefCounted

const PORTRAITS := {
	1: preload("res://actors/portraits/1.png"),
	2: preload("res://actors/portraits/2.png"),
	3: preload("res://actors/portraits/3.png"),
}


# Номер в строю и имя могут меняться. Для неизвестного ID оставляем
# выбор заглушки экрану, чтобы не показать другого героя.
static func get_portrait(hero_id: int) -> Texture2D:
	return PORTRAITS.get(hero_id)
