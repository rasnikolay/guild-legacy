extends OptionButton

signal requested(request: Dictionary)

var current := {}
var _page := ""
var _confirmed := -1


func mount(parent: Control, area: Rect2, page: String) -> void:
	_page = page
	parent.add_child(self)
	fit_to_longest_item = false
	clip_text = true
	add_theme_font_size_override("font_size", 17)
	position = area.position
	size = area.size
	item_selected.connect(_choose)
	hide()


func present(home: Dictionary) -> void:
	clear()
	current = {}
	_confirmed = -1
	for hero: Dictionary in home.get("heroes", []):
		var description := "%s  ·  ур. %s  ·  атака %s  ·  здоровье %s" % [
			hero.name, hero.level, hero.attack, hero.health]
		if not hero.busy_reason.is_empty():
			description += "  ·  " + hero.busy_reason
		add_item(description)
		set_item_metadata(item_count - 1, hero.id)
		get_popup().set_item_tooltip(item_count - 1, description)
		if hero.id == home.get("hero_id"):
			current = hero
			_confirmed = item_count - 1
	visible = _confirmed >= 0
	if visible:
		_restore()


func _restore() -> void:
	select(_confirmed)
	text = "%s  ·  ур. %s" % [current.name, current.level]
	if current.get("on_guard", false):
		text += "  ·  караул"
	elif not current.busy_reason.is_empty():
		text += "  ·  занят"
	tooltip_text = get_popup().get_item_tooltip(_confirmed)
	accessibility_name = "Выбор героя. " + tooltip_text


func _choose(index: int) -> void:
	var id: String = get_item_metadata(index)
	# Пока новый ответ не принят, старые сравнения принадлежат прежнему герою.
	_restore()
	if index != _confirmed and not disabled:
		requested.emit({"op":"select_hero", "id":id, "page":_page})


func has_menu_input(event: InputEventKey) -> bool:
	return get_popup().visible or (has_focus() and event.keycode not in [KEY_ESCAPE, KEY_TAB])
