extends OptionButton

signal requested(request: Dictionary)

const Portraits := preload("res://actors/portraits/portraits.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var _portrait := TextureRect.new()
var current := {}
var _page := ""
var _confirmed := -1
var _caption := ""


func mount(parent: Control, area: Rect2, page: String) -> void:
	_page = page
	parent.add_child(self)
	fit_to_longest_item = false
	clip_text = true
	add_theme_font_size_override("font_size", 17)
	position = area.position
	size = area.size
	_portrait.mouse_filter = MOUSE_FILTER_IGNORE
	_portrait.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	add_child(_portrait)
	resized.connect(_fit_portrait)
	theme_changed.connect(_fit_portrait)
	item_selected.connect(_choose)
	hide()


func present(home: Dictionary) -> void:
	clear()
	current = {}
	_portrait.texture = null
	_portrait.hide()
	_confirmed = -1
	_caption = ""
	for hero: Dictionary in home.get("heroes", []):
		var title := Portrait.display_name(hero, home.heroes)
		var description := "%s  ·  ур. %s  ·  атака %s  ·  здоровье %s" % [
			title, hero.level, hero.attack, hero.health]
		if not hero.busy_reason.is_empty():
			description += "  ·  " + hero.busy_reason
		add_item(description)
		set_item_metadata(item_count - 1, hero.id)
		get_popup().set_item_tooltip(item_count - 1, description)
		if hero.id == home.get("hero_id"):
			current = hero
			_caption = title
			_confirmed = item_count - 1
	visible = _confirmed >= 0
	if visible:
		_restore()


func _restore() -> void:
	select(_confirmed)
	text = "%s  ·  ур. %s" % [_caption, current.level]
	if current.get("on_guard", false):
		text += "  ·  караул"
	elif not current.busy_reason.is_empty():
		text += "  ·  занят"
	tooltip_text = get_popup().get_item_tooltip(_confirmed)
	accessibility_name = "Выбор героя. " + tooltip_text
	_portrait.texture = Portraits.get_portrait(int(current.id))
	_fit_portrait()


# Не меняем область текста OptionButton и ширину раскрывающегося меню.
# На короткой кнопке и при длинном имени остаётся только штатная надпись.
func _fit_portrait() -> void:
	_portrait.hide()
	if not _portrait.texture or alignment != HORIZONTAL_ALIGNMENT_LEFT or is_layout_rtl(): return
	var font := get_theme_font("font")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
	var frame := get_theme_stylebox("normal")
	var arrow := get_theme_icon("arrow", "OptionButton")
	var right := size.x - frame.get_margin(SIDE_RIGHT) - arrow.get_width() - get_theme_constant("arrow_margin") - 8
	var side := minf(40, size.y - 8)
	if side < 32 or frame.get_margin(SIDE_LEFT) + width + 8 > right - side: return
	_portrait.size = Vector2.ONE * side
	_portrait.position = Vector2(right - side, (size.y - side) / 2).floor()
	_portrait.show()


func _choose(index: int) -> void:
	var id: String = get_item_metadata(index)
	# Пока новый ответ не принят, старые сравнения принадлежат прежнему герою.
	_restore()
	if index != _confirmed and not disabled:
		requested.emit({"op":"select_hero", "id":id, "page":_page})


func has_menu_input(event: InputEventKey) -> bool:
	return get_popup().visible or (has_focus() and event.keycode not in [KEY_ESCAPE, KEY_TAB])
