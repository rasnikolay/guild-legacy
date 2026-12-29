extends SceneTree

const Note := preload("res://r02/insignia/assistance_note.gd")
const Assistance := preload("res://r02/receipt/assistance.gd")


func _initialize() -> void:
	var line := Note.new()
	root.add_child(line)
	var failure := _reuse(line)
	line.free()
	if not failure.is_empty():
		push_error(failure)
		quit(1)
		return
	print("GL_ASSISTANCE_NOTE_OK")
	quit(0)


func _reuse(line: Note) -> String:
	var data := {"from_id":"18446744073709551614", "to_id":"18446744073709551615",
		"from_name":"Алексей", "to_name":"Алексей"}
	for kind in ["mutual", "mutual", "cover", "heal"]:
		data.kind = kind
		data.text = Assistance.CAPTIONS[kind]
		if not line.present(data) or line._mutual != (kind == "mutual") or line.get_child_count() != 3:
			return "При повторном показе должна остаться одна подпись с верным направлением."
		if line._author.text != "№18446744073709551614 Алексей" or line._recipient.text != "№18446744073709551615 Алексей":
			return "У тёзок должны сохраниться полные номера."
	for changes: Dictionary in [{"to_id":data.from_id}, {"from_name":""}, {"kind":"mutual"},
			{"to_name":"Я".repeat(80)}, {"from_id":"9".repeat(39)}, {}]:
		var invalid := {} if changes.is_empty() else data.merged(changes, true)
		if not line.present(data) or line.present(invalid) or line.visible or line._mutual:
			return "При отказе прежняя стрелка должна исчезнуть."
		if not (line._caption.text + line._author.text + line._recipient.text + line.accessibility_description).is_empty():
			return "Скрытая подпись должна очиститься вместе с именами."
	return ""
