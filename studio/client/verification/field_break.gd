extends "res://verification/field_ranks.gd"


func _observed_break() -> bool:
	var start := _frame(24, 1, [], [])
	start.targets[0].shield = 1
	_field.start(2, start, {})
	var actor = _field._targets[1]
	var model = actor._model
	var hit := {"kind":"contact","attack":"basic","action_id":7,"actor_id":0,"victim_id":1,
		"tick":25,"start_tick":9,"contact_tick":25,"shield_loss":1,"shield":0,"damage":0,"hp":18}
	var packet := _frame(28, 1, [hit], [])
	_field.present(packet)
	if (model.break_elapsed != 0 or model._guard or actor.down
			or _field._contacts.get_child_count() != 1):
		return false
	var contact = _field._contacts.get_child(0)
	if not contact.broken or contact.tick != 25 or contact.shield_loss != 1 or contact.shield_after != 0:
		return false
	# Снимки подаются синхронно без рендера. Моделируем только отметку
	# первого показа из Contact._draw, возраст дальше ведёт само поле.
	contact.shown = true
	var peak = model._motion()
	var paused := packet.duplicate(true)
	paused.run.paused = true
	_field.present(paused)
	_field.present(packet)
	if model.break_elapsed != 0 or model._motion().rattle != peak.rattle:
		return false
	model.break_elapsed = -1
	var ordinary = model._motion()
	if (not is_equal_approx(absf(peak.rattle - ordinary.rattle), 1.4)
			or ordinary.press != peak.press or ordinary.drive != peak.drive):
		return false
	model.break_elapsed = 0
	_field.present(_frame(32, 1, [], []))
	if model.break_elapsed != 6 or contact._age != 6:
		return false
	# След живёт минимум семь показов, большой скачок тика их не заменяет.
	for tick in range(36, 61, 4):
		_field.present(_frame(tick, 1, [], []))
	if model.break_elapsed != -1:
		return false
	# Тот же пакет при входе уже относится к прошлому.
	_field.start(2, packet, {})
	return _field._targets[1]._model.break_elapsed == -1 and _field._contacts.get_child_count() == 0


func _run() -> void:
	_field = preload("res://r02/field/field.tscn").instantiate()
	root.add_child(_field)
	if not _observed_break():
		push_error("Отклик должен принадлежать только наблюдаемой потере последней единицы щита")
		quit(1)
		return
	print("GL_FIELD_BREAK_OK")
	quit(0)
