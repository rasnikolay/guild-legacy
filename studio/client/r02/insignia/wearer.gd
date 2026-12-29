extends Control
## Вставка в сводку. Изменение вещи подтверждает экран снаряжения.
const Portrait := preload("res://r02/progress/portrait.gd")
const Role := preload("res://r02/insignia/role.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var _picture := Portrait.new(true)
var _badge := Role.new()
var _title := Label.new()


func _init() -> void:
	size = Vector2(136,146)
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	_picture.scale = Vector2.ONE * 0.4
	add_child(_picture)
	_badge.position = Vector2(5,117)
	_badge.size = Vector2(28,28)
	add_child(_badge)
	_title.position = Vector2(37,117)
	_title.size = Vector2(98,28)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.mouse_filter = MOUSE_FILTER_IGNORE
	Interface.label(_title,"note")
	add_child(_title)
	hide()


func present(account: Dictionary, hero_id: String) -> void:
	hide()
	accessibility_name = ""
	_badge.present(null)
	_title.text = ""
	# Не показывать на месте подтверждённого владельца запасной силуэт.
	_picture.present(account,hero_id if account.get("hero_id") == hero_id else "")
	if not _picture.visible or not _picture._figure.visible:
		return
	accessibility_name = _picture.accessibility_name
	for person: Dictionary in account.heroes:
		if person.id == hero_id and person.get("role") is Dictionary:
			_badge.present(person.role.get("id"))
			_title.text = _badge.accessibility_name
			if _badge.visible:
				accessibility_name += " · " + _title.text
			break
	show()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Portrait.INK)
	draw_rect(Rect2(1,1,134,144),Color("536b73"),false,1)
