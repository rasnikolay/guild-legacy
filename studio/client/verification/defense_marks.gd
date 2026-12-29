extends SceneTree

const Marks := preload("res://r02/insignia/defense_marks.gd")


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var panel := RichTextLabel.new()
	panel.size = Vector2(590, 242)
	root.add_child(panel)
	var failure := await _reuse(panel)
	panel.free()
	if not failure.is_empty():
		push_error(failure)
		quit(1)
		return
	print("GL_DEFENSE_MARKS_OK")
	quit(0)


func _reuse(panel: RichTextLabel) -> String:
	for row: Dictionary in [{"reaction":"defense", "can_share":true},
			{"reaction":"defense", "can_share":false}, {"reaction":"none", "can_share":false}]:
		if not Marks.append_to(panel, row):
			return "Подтверждённое назначение должно показать два деления."
		await process_frame
		if panel.get_content_width() < 52:
			return "В строке должен быть виден знак."
		panel.clear()
		if Marks.append_to(panel, {"reaction":"none", "can_share":true}) or Marks.append_to(panel, null):
			return "Без подтверждённого назначения знак не нужен."
		await process_frame
		if panel.get_content_width() >= 52 or panel.get_child_count() != 0:
			return "После смены набора в пустой строке остался знак."
	return ""
