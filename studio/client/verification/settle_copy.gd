extends SceneTree

class Subject extends "res://studio/main.gd":
	func _blocked(_text: String) -> void:
		page="blocked"

	func _show_page(next: String, _answer: Dictionary, _reset := false) -> void:
		page=next


func _initialize() -> void:
	var previous := Node.get_orphan_node_ids()
	var game := Subject.new()
	var result := {"ok":false,"code":"reserve_conflict","page":"saves",
		"view":{"requires_selection":false,"preview":{"key":"origin:copy:1"}}}
	game.page="home"
	game._after_settle={"op":"confirm","key":"old"}
	game._desired_run={"id":"2"}
	game._leaving="gear"
	game._settled(result)
	var ok := game.page=="saves" and game._after_settle.is_empty() and game._desired_run.is_empty() and game._leaving.is_empty()
	for bad in [{}, {"key":""}, {"key":1}]:
		result.view.preview=bad
		game.page="home"
		game._settled(result)
		ok=ok and game.page=="blocked"
	result.view.preview={"key":"origin:copy:1"}
	result.code="unknown"
	game.page="home"
	game._settled(result)
	ok=ok and game.page=="blocked"
	game.free()
	# Без _ready дочерние контролы не были присоединены к сцене.
	for id in Node.get_orphan_node_ids():
		if id not in previous and is_instance_id_valid(id):
			var node := instance_from_id(id) as Node
			if node and not node.get_parent(): node.free()
	if ok: print("GL_SETTLE_COPY_OK")
	quit(0 if ok else 1)
