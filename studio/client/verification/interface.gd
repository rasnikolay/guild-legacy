extends SceneTree

const Interface := preload("res://r02/insignia/interface.gd")
const Gates := preload("res://r02/insignia/gates.gd")
const Role := preload("res://r02/insignia/role.gd")
const Yard := preload("res://places/a/yard.gd")
const Runs := preload("res://studio/runs.gd")
var _failed := false


func _initialize() -> void:
	_check.call_deferred()


func _check() -> void:
	var page := Control.new()
	root.add_child(page)
	page.size = Vector2(1280,720)
	Interface.apply(page)
	_back(page)
	_rows(page)
	_role(page)
	_marks()
	_gate_layout(page)
	_gate_progress(page)
	page.free()
	if not _failed:
		print("STUDIO_INTERFACE_OK")
	quit(1 if _failed else 0)


func _back(page: Control) -> void:
	var back := Button.new()
	page.add_child(back)
	back.size = Vector2(48,44)
	back.text = "Назад"
	back.tooltip_text = "К отряду"
	Interface.button(back, "back")
	Interface.button(back, "back")
	_expect(back.text.is_empty() and back.tooltip_text == "К отряду" and not back.accessibility_name.is_empty()
		and back.draw.get_connections().size() == 1 and back.size == Vector2(48,44),
		"Возврат должен сохранить одно изображение, название и область нажатия")


func _rows(page: Control) -> void:
	var runs := Runs.new()
	runs.mount(page,false)
	var rows := []
	for i in 3:
		rows.append({"id":str(i+1),"room":1,"scene_id":0,"slots":["1","","","",""],
			"title":"Путь","repeat":true,"cycle":1,"speed":4,"paused":false})
	var home := {"runs":rows,"heroes":[{"id":"1","name":"Длинное имя участника гильдии"}]}
	runs.present(home)
	for b: Button in runs.buttons:
		_expect(b.get_global_rect().end.x <= 1256 and b.get_global_rect().end.y <= 296
			and b.get_theme_stylebox("pressed").get_margin(SIDE_LEFT) == 180,
			"Карточки должны оставлять место составу и двум строкам вклада")
	var first := runs.buttons[0]
	_expect(first.focus_neighbor_left == first.get_path_to(runs._stop[0]),
		"Стрелка должна вести к доступному действию")
	rows[0].repeat = false
	runs.present(home)
	_expect(first.focus_neighbor_left.is_empty(), "Скрытое действие не должно оставаться соседом")


func _role(page: Control) -> void:
	var badge := Role.new()
	page.add_child(badge)
	badge.size = Vector2(36,36)
	for key in Role.ROLES:
		badge.present(key)
		_expect(badge.visible and badge.accessibility_name == Role.ROLES[key], "Роль должна иметь название")
	for absent in ["unknown", null]:
		badge.present(absent)
		_expect(not badge.visible and badge.accessibility_name.is_empty(), "Старая роль должна исчезнуть")


func _marks() -> void:
	var yard := Yard.new()
	for side in [true,false]:
		yard.set_briefing({"stage":"promises","left_done":false,"right_done":false})
		_expect(yard._mark == Yard.Mark.PAIR, "Две открытые дороги должны оставить обе линии тонкими")
		var one := {"stage":"eyes","left_done":side,"right_done":not side}
		yard.set_briefing(one)
		yard.set_briefing(one)
		_expect(yard._mark == (Yard.Mark.LEFT if side else Yard.Mark.RIGHT),
			"Повтор одной стороны не должен засчитывать другую")
		yard.set_briefing({"stage":"complete","left_done":true,"right_done":true})
		_expect(yard._mark == Yard.Mark.ROOF, "Обе стороны должны сходиться независимо от порядка")
		yard.set_briefing({"stage":"complete"})
		_expect(yard._mark == Yard.Mark.NONE, "Старые сведения не должны подтверждать обе стороны")
	yard.set_briefing({"stage":"pass"})
	_expect(yard._mark == Yard.Mark.PASSAGE, "Первая отметка должна быть одиночной")
	yard.set_briefing({"stage":"complete","left_done":true,"right_done":true})
	_expect(yard._mark == Yard.Mark.ROOF, "Две одновременные победы должны обновить обе линии")
	yard.set_briefing(null)
	_expect(yard._mark == Yard.Mark.NONE, "Смена кампании должна убрать прошлую отметку")
	yard.free()


func _gate_layout(page: Control) -> void:
	var gate := Gates.new()
	page.add_child(gate)
	gate.position = Vector2(448,86)
	for stage in ["vaults","pass","promises","eyes"]:
		gate.present({"stage":stage,"left_done":stage == "eyes","right_done":false})
		var bounds := gate.get_global_rect()
		_expect(gate.visible and bounds.position.x - 424 == 24 and 856 - bounds.end.x == 24
			and bounds.end.y == 426 and bounds.encloses(gate._question.get_global_rect()),
			"Вопрос должен остаться между панорамами над нижним рядом")
		_expect(gate.mouse_filter == Control.MOUSE_FILTER_IGNORE and gate.focus_mode == Control.FOCUS_NONE
			and gate._question.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"Рисунок не должен перехватывать выбор пути")
	gate.free()


func _gate_progress(page: Control) -> void:
	var gate := Gates.new()
	page.add_child(gate)
	for left in [true,false]:
		gate.present({"stage":"promises","left_done":false,"right_done":false})
		_expect(gate.visible and not gate._left_done and not gate._right_done,
			"Выбор двух дорог не должен подсвечивать ни одну пройденной")
		gate.present({"stage":"eyes","left_done":left,"right_done":not left,"outcome_text":"—"})
		_expect(gate.visible and gate._left_done == left and gate._right_done != left,
			"Прогресс должен отражать текущую сторону независимо от архивного исхода")
		gate.present({"stage":"complete","left_done":true,"right_done":true})
		_expect(not gate.visible and gate.accessibility_name.is_empty(), "После обеих побед должна остаться обычная карта")
	for stale in [{}, {"stage":"eyes"}, {"stage":"eyes","left_done":true,"right_done":true}]:
		gate.present({"stage":"eyes","left_done":true,"right_done":false})
		gate.present(stale)
		_expect(not gate.visible and not gate._left_done and gate._question.text.is_empty(),
			"Отсутствие основания должно убрать прошлую отметку и вопрос")
	gate.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
