extends Control

# Значения и пояснения уже посчитаны для выбранного героя в том же снимке.
const Finish := preload("res://r02/gear/finish.gd")
const Comparison := preload("res://r02/gear/comparison.gd")
const UI := preload("res://studio/design/ui.gd")
const CAPTION := preload("res://r02/gear/find_review.gd").Caption
const HEIGHT := 54

var _score := {}
var _title := ""
var _tone := UI.TITLE


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for key in ["Before","Score","Delta","After"]:
		var label := CAPTION.new()
		label.name = key
		label.clip_text = true
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = MOUSE_FILTER_PASS
		label.add_theme_font_override("font",UI.face("control"))
		add_child(label)
	resized.connect(_arrange)
	hide()


func present(item: Dictionary) -> void:
	_score = Comparison.rating(item) if item.get("ring_comparisons",[]).is_empty() else {}
	visible = not _score.is_empty()
	if not visible: return
	_tone = Comparison.TONES.get(_score.tone,UI.TITLE)
	_title = "С учётом комплекта" if item.has("collection_change") else "Оценка с бонусами"
	accessibility_name = "%s. Надето %s. В сумке %s. Изменение %s." % [_title,_score.before,_score.after,_score.delta]
	_arrange()


func _column() -> float:
	return clampf(floorf(size.x*0.238),62,126)


func _arrange() -> void:
	if _score.is_empty() or size.x<=0: return
	var edge := _column()
	var middle := size.x-2*edge
	_label($Before,Rect2(0,0,edge,40),_score.before,24,UI.TITLE)
	_label($After,Rect2(size.x-edge,0,edge,40),_score.after,24,_tone)
	_label($Score,Rect2(edge,1,middle,24),_title,17,UI.TITLE)
	_label($Delta,Rect2(edge,24,middle,26),_score.delta,22,_tone)
	queue_redraw()


func _label(node: Label, box: Rect2, value: String, px: int, color: Color) -> void:
	var font := node.get_theme_font("font")
	while px>13 and (font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>box.size.x or font.get_height(px)>box.size.y):
		px -= 1
	node.text = value
	node.add_theme_font_size_override("font_size",px)
	node.add_theme_color_override("font_color",color)
	node.position = box.position
	node.size = box.size
	node.tooltip_text = _score.get("hint","")


func _draw() -> void:
	if not _score.is_empty():
		Finish.score_base(self,Rect2(Vector2.ZERO,size),_score,_tone,_column())
