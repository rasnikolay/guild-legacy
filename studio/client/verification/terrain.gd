extends SceneTree

const Terrain := preload("res://r02/insignia/terrain.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var map := Terrain.new()
	root.add_child(map)
	var first := {"location_id":0.0,"scene_id":0,"location":"А","key":"","unlocked":true}
	map.present([first,{"location_id":1,"unlocked":false}],0,[{"from":0,"to":1}])
	_expect(map.visible and map.point(0) == Vector2(396,174) and map.point(1).x < 0 and map._roads.is_empty(),
		"Пустой ключ должен сохранять открытую точку без закрытого соседа")
	var places := [first]
	for id in [14,10,1,13,2,12,11]:
		places.append({"location_id":id,"scene_id":0,"location":"Б"})
	var edges := [{"from":13,"to":14},{"from":10.0,"to":14.0},{"from":13,"to":14},
		{"from":99,"to":14},{"from":13,"to":13}]
	map.present(places,1,edges)
	_expect(map._roads == [Vector2i(4,1),Vector2i(2,1)],"Связи должны соответствовать обоим открытым концам по ID")
	var area := Rect2(0,0,792,400)
	var occupied: Array[Rect2] = []
	for i in places.size():
		var box := Rect2(map.point(i)-Vector2(92,56),Vector2(184,130))
		_expect(area.encloses(box),"Знак, кнопка и подпись должны оставаться на карте")
		for other in occupied:
			_expect(not box.intersects(other),"Подписи и кнопки разных мест не должны пересекаться")
		occupied.append(box)
	var center := map.point(1)
	map.present(places,2,edges)
	_expect(map.point(1) == center and map._selected == 2,"Осмотр не должен смещать кнопки вместе с рельефом")
	map.present([], -1, [])
	_expect(not map.visible and map.point(0).x < 0 and map._roads.is_empty() and map._pan == null,
		"Сброс должен убрать точки и связи и остановить смещение")
	map.free()
	quit(1 if _failed else 0)


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
