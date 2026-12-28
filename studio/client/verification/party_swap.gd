extends SceneTree

const Swap := preload("res://r02/insignia/party_swap.gd")
const Party := preload("res://r02/map/party.gd")
const NAME := "Александра Александровна Длинноимённая"


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var panel := Swap.new()
	root.add_child(panel)
	var people := []
	for id in ["1", "2", "3"]:
		people.append({"id":id, "name":NAME, "items":[], "reason":""})
	var before := ["1", "", "2", "", ""]
	var after := ["2", "", "1", "", ""]
	if not panel.present(before, after, people, Party.PLACES) or not panel.visible:
		_fail("Обмен между рядами должен быть виден.")
		return
	var cells := panel._cells
	if cells.size() != 4 or cells[0].style == cells[1].style or cells[0].style != cells[3].style:
		_fail("Портрет должен следовать за героем.")
		return
	if not cells[0].title.begins_with("№1 ") or not cells[2].title.begins_with("№2 ") or not panel.accessibility_description.contains(NAME):
		_fail("У тёзок должны сохраниться номера и полные доступные имена.")
		return
	before[4] = "3"
	after[4] = "3"
	if not panel.present(before, after, people, Party.PLACES) or panel._cells.size() != 6 or panel._cells[2].moved or panel._cells[2] != panel._cells[5]:
		_fail("Третье место должно остаться без выделения.")
		return
	after[4] = ""
	if panel.present(before, after, people, Party.PLACES) or panel.visible or not panel._cells.is_empty() or not panel.accessibility_description.is_empty():
		_fail("Изменение состава должно убрать прежние портреты и описание.")
		return
	print("GL_PARTY_SWAP_OK")
	quit(0)


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
