extends Button

const Navigator := preload("res://r02/map/navigator.gd")
const GOLD := Color("#edc383")
const PALE := Color("#ffebba")
const STEEL := Color("#77929e")
const MINT := Color("#98e2cd")
const INK := Color("#0a1a22")

var _number := ""
var _state := ""
var _tint := STEEL
var _selected := false


func _ready() -> void:
	# Плашка лежит над картиной, не закрывая заголовок.
	$Picture/Shade.draw.connect(_draw_state)


func configure(route: Dictionary, picture: Texture2D, face: Font) -> void:
	_number = "" if route.has("difficulty") else str(int(route.id) + 1)
	_state = "Открыто" if route.unlocked else "Закрыто"
	_tint = MINT if route.unlocked else Color("#c1cdd4")
	if route.active:
		_state = "В пути"
		_tint = GOLD
	if route.has("difficulty"):
		_state += "  ·  " + Navigator.condition(route)
	$Picture.texture = picture
	$Picture/Shade.queue_redraw()
	$Picture.self_modulate = Color.WHITE if route.unlocked else Color("#8594a2")
	$Title.add_theme_font_override(&"font", face)
	$Title.text = route.title
	var record := PackedStringArray()
	if not route.wins.is_empty():
		record.append("Побед  " + route.wins)
	if not route.best.is_empty():
		record.append("Рекорд  " + route.best)
	$Record.text = "    ·    ".join(record)
	$Detail.text = route.detail
	if Navigator.ordered(route) and route.unlocked:
		$Detail.text = "В финале пять целей. Порядок ударов влияет на остаток щита."
	if Navigator.approach(route) and route.unlocked:
		var drops := PackedStringArray()
		for item in route.loot:
			drops.append("%s · %s" % [item.chance, item.name])
		$Detail.text = "\n".join(drops)
	tooltip_text = "%s\n%s\n%s" % [route.title, $Record.text, $Detail.text]
	accessibility_name = "%s. %s" % [route.title, _state] + ". " + $Detail.text
	queue_redraw()


func clear_picture() -> void:
	hide()
	$Picture.texture = null


func mark(selected: bool) -> void:
	_selected = selected
	queue_redraw()


func _draw() -> void:
	var edge := GOLD if _selected else STEEL
	if is_hovered() and not disabled:
		edge = PALE
	var box := Rect2(0, 62, 384, 270)
	draw_rect(Rect2(-3, 63, 390, 276), Color("#030f1680"))
	draw_rect(box, Color("#213942") if _selected else Color("#12262f"))
	draw_rect(box, edge, false, 3.0 if _selected else 1.0)
	if has_focus():
		draw_rect(box.grow(5), Color("#e3ffff"), false, 1.5)
	if _selected:
		draw_colored_polygon(PackedVector2Array([
			Vector2(180, 332), Vector2(204, 332), Vector2(192, 343)
		]), GOLD)
	if not _number.is_empty():
		_draw_marker(edge)


func _draw_marker(edge: Color) -> void:
	var center := Vector2(192, 28)
	draw_line(center, center + Vector2(0, 34), edge, 2.0)
	for i in range(1, 10):
		draw_circle(center, 23 + i * 1.5, Color(edge, 0.06 if _selected else 0.025))
	draw_circle(center, 24, INK, true, -1.0, true)
	draw_circle(center, 23, edge, false, 2.0, true)
	draw_circle(center, 19, GOLD if _selected else Color("#24414a"), true, -1.0, true)
	draw_string(get_theme_default_font(), center + Vector2(-18, 8), _number,
			HORIZONTAL_ALIGNMENT_CENTER, 36, 22, INK if _selected else PALE)


func _draw_state() -> void:
	var layer: TextureRect = $Picture/Shade
	var font := get_theme_default_font()
	var width := font.get_string_size(_state, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	layer.draw_rect(Rect2(13, 13, width + 40, 30), Color("#07131eee"))
	layer.draw_rect(Rect2(13, 13, 2, 30), _tint)
	layer.draw_circle(Vector2(28, 28), 3.5, _tint, true, -1.0, true)
	layer.draw_string(font, Vector2(40, 34), _state, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, _tint)
