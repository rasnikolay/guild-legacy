extends SceneTree

const Wearer := preload("res://r02/insignia/wearer.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var small := Wearer.new()
	var large := Portrait.new()
	root.add_child(small)
	root.add_child(large)
	var heroes := [{"id":"4","name":"А","role":{"id":"defender","title":"Защитник"}},
		{"id":"5","name":"А","role":null}]
	var rows := [{"hero_id":"5","equipment":{"shapes":{"blade":"a"}}},
		{"hero_id":"4","equipment":{"wide":true,"shapes":{"blade":"d"}}}]
	var data := {"hero_id":"4","heroes":heroes,"yard":{"heroes":rows}}
	small.present(data,"4")
	large.present(data,"4")
	_expect(small.visible and small.accessibility_name.begins_with("№4") and small._badge.visible
		and small._picture._figure._blade_trim == large._figure._blade_trim,
		"Оба портрета должны показывать один подтверждённый выбор среди тёзок")
	_expect(small.size == Vector2(136,146) and small._title.get_rect().end.x <= 136
		and small._badge.get_rect().end.y <= 146 and small.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Вставка должна оставлять место и ввод сводке")
	small.present(data,"5")
	_expect(not small.visible, "Запрос другого героя до смены снимка должен скрыть вставку")
	data.hero_id = "5"
	small.present(data,"5")
	_expect(small.visible and not small._badge.visible and small._title.text.is_empty()
		and small._picture._figure._blade_trim != large._figure._blade_trim,
		"Смена героя не должна переносить знак или оружие")
	heroes[1].name = "А".repeat(48)
	large.present(data,"5")
	_expect(large._name.text.begins_with("№5") and large.accessibility_name.contains(heroes[1].name),
		"Длинное имя должно сохраняться целиком для чтения с экрана")
	rows.remove_at(0)
	small.present(data,"5")
	_expect(not small.visible, "Без подтверждённой экипировки вставка должна исчезнуть")
	small.present({},"")
	_expect(not small.visible and small.accessibility_name.is_empty(), "Сброс должен убрать прежнего владельца")
	if not _failed:
		print("STUDIO_WEARER_OK")
	quit(1 if _failed else 0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
