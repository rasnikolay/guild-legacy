extends SceneTree

const Stamp := preload("res://r02/insignia/record_stamp.gd")
var _failed := false


func _initialize() -> void:
	var stamp := Stamp.new()
	var a := {"route_id":10.0, "difficulty":0.0, "grant_version":7.0,
			"index":0.0, "label":"А", "color":"#9ce3b9"}
	var b := a.duplicate()
	b.merge({"index":1.0, "label":"Б", "color":"#96caff"}, true)
	var entry := {"id":"supply", "observations":["А", "Б"], "compare":[a, b]}
	stamp.present(entry)
	_expect(stamp.visible and stamp._swatches == [a.color, b.color],
			"Печать должна сохранять порядок подтверждённых наблюдений")
	stamp.present({})
	_expect(not stamp.visible and stamp._swatches.is_empty() and stamp.accessibility_name.is_empty(),
			"Закрытие должно убрать печать и её описание")
	stamp.present(entry)
	stamp.present({"id":"supply", "observations":["Б"], "compare":[b]})
	_expect(stamp.visible and stamp._swatches == [b.color] and not stamp.accessibility_name.contains("А"),
			"При смене кампании должен остаться только её цвет")
	for key in ["route_id", "difficulty", "grant_version", "index", "label", "color"]:
		var incomplete := entry.duplicate(true)
		incomplete.compare[1].erase(key)
		stamp.present(entry)
		stamp.present(incomplete)
		_expect(not stamp.visible and stamp._swatches.is_empty(),
				"Без поля %s не должно оставаться прежней печати" % key)
	stamp.free()
	quit(1 if _failed else 0)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
