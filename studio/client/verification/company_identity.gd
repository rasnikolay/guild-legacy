extends SceneTree

const Company := preload("res://actors/company.gd")
const Portraits := preload("res://actors/portraits/portraits.gd")
const Standing := preload("res://actors/portraits/standing.gd")
const Residents := preload("res://places/a/residents.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, clue: String) -> void:
	if not ok:
		failed = true
		push_error(clue)


func _run() -> void:
	_profiles()
	_unknown()
	_yard()
	if not failed:
		print("GL_COMPANY_IDENTITY_OK")
	quit(int(failed))


func _profiles() -> void:
	var model_scripts: Array = []
	var seen: Array[Rect2] = []
	var sheet := Standing.new()
	var bounds := Rect2(Vector2.ZERO,Standing.ATLAS.get_size())
	for id in Portraits.PORTRAITS:
		sheet.present(str(id),"А")
		_check(sheet.portrait == Portraits.get_portrait(id) and sheet.region.has_area()
				and bounds.encloses(sheet.region), "У героя %s должен быть собственный ростовой рисунок" % id)
		for other in seen:
			_check(not other.intersects(sheet.region), "Не должно быть соседнего героя в той же области")
		seen.append(sheet.region)
		var unit := Company.make(id)
		_check(not unit is Company.Marker and unit.get_script() not in model_scripts,
				"У героя %s должна быть собственная фигура на поле" % id)
		model_scripts.append(unit.get_script())
		unit.free()
	sheet.free()


func _unknown() -> void:
	var sheet := Standing.new()
	sheet.present("2","А")
	sheet.present("99999","А")
	var unknown := Company.make(99999)
	Company.dress(unknown,{"wide":true})
	_check(sheet.portrait == null and not sheet.region.has_area()
			and unknown is Company.Marker, "Неизвестный герой не должен получить облик другого участника")
	unknown.free()
	sheet.free()


func _yard() -> void:
	var yard := Residents.new()
	root.add_child(yard)
	var rows := [{"hero_id":"3","free":true,"equipment":{"chest":true,"shapes":{"blade":"b"}}},
			{"hero_id":"1","free":true},{"hero_id":"2","free":true,"equipment":{"shapes":{"blade":"d"}}}]
	yard.present(rows,true,0.0,"3")
	yard.seek(0.0,Vector3(1,0,0),0)
	var left = yard._figures[yard._placements["2"]].companion
	var right = yard._figures[yard._placements["3"]].companion
	_check(left.get_script()==Company.Hood and right.get_script()==Company.Copper,
			"Порядок найма не должен менять модели спутников")
	_check(left._blade==left.BLADES["d"] and right._blade==right.BLADES["b"]
			and right._chest!=Vector2.ZERO, "Оружие и броня должны соответствовать владельцу")
	rows.reverse()
	rows[0].free=false
	yard.present(rows,false,2.0,"1")
	_check(not left.is_visible_in_tree() and right.is_visible_in_tree(),
			"Занятый спутник должен покинуть двор один")
	rows[0].free=true
	rows[0].equipment={"gloves":true,"shapes":{"blade":"a","gloves":"j"}}
	yard.present(rows,false,4.0,"2")
	yard.seek(4.5,Vector3(1,0,0),0)
	_check(left.is_visible_in_tree() and left._action=="walk"
			and left._blade==left.BLADES["a"] and left._gloves==left.GLOVES["j"]
			and right._blade==right.BLADES["b"], "При возвращении обновляется только свой комплект")
	yard.free()
