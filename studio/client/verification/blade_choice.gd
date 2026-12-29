extends SceneTree

const Sets := preload("res://r02/gear/loadouts.gd")
const Trip := preload("res://r02/gear/find_trip.gd")
var calls: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _comparison() -> bool:
	var a := {"id":"41","title":"Клинок","level":1,"sets":["Первый","Второй"],"owner_name":"А",
		"issued_trait":"shield","effective_trait":"group","group":13,"shielded":9,"sharpen":{"allowed":true}}
	var b := a.duplicate(true)
	b.merge({"id":"42","owner_name":"Склад","sets":[],"level":0,"effective_trait":"shield","group":10,"shielded":14},true)
	var items := {"41":a,"42":b}
	var text := Trip.details(items,"42")
	b.erase("group")
	return (text.contains("№42 (+0) · двое, цель без щита 10 · один со щитом 14")
		and text.contains("№41 (+1) · двое, цель без щита 13 · один со щитом 9")
		and text.contains("При выдаче · против щита. Сейчас · против группы.")
		and not Trip.details(items,"42").contains("до поглощения"))


func _choose() -> bool:
	var rows := []
	for preset in ["first","second"]:
		rows.append({"name":preset,"skills":"","items":["Старый","","",""],"mode_change":false,
			"replacements":[{"hero_id":"1","preset":preset,"reason":"","key":preset,"item_id":"41","new_id":"42"}]})
	var result := Sets.replacement(rows,"1","41","42")
	if not result.has("choices"):
		return false
	var sets := Sets.new()
	root.add_child(sets)
	sets.hero_id = "1"
	sets.requested.connect(func(command): calls.append(command))
	sets.open(rows,0,result.choices)
	sets.leave()
	var ok := calls.is_empty() and not sets.visible
	sets.open(rows,0,result.choices)
	sets._tabs[1].pressed.emit()
	ok = ok and calls == [{"op":"loadout_preview","key":"second"}]
	var impact := {"hero_id":"1","hero_name":"А","name":"second","preset":"second","items":[
		{"id":"41","title":"Старый","owner_before":"Склад","owner_after":"Склад","sets_before":["first","second"],"sets_after":["first"]},
		{"id":"42","title":"Новый","owner_before":"А","owner_after":"А","sets_before":[],"sets_after":["second"]}]}
	var offer := {"key":"one","save":true,"replacement":true,"name":"second","impact":impact,
		"before":rows[1].items,"after":["Новый","","",""],"before_skills":"","after_skills":""}
	sets.present({"loadouts":rows,"loadout_offer":offer},result)
	ok = ok and sets._confirm.visible and sets._back.has_focus()
	sets.leave()
	ok = ok and calls.size() == 2 and calls.back() == {"op":"gear"}
	sets.present({"loadouts":rows},result)
	ok = ok and not sets.visible
	sets.free()
	rows[1].mode_change = true
	return ok and Sets.replacement(rows,"1","41","42").is_empty()


func _run() -> void:
	if not _comparison():
		push_error("Оба прогноза должны относиться к своим номерам")
	elif not _choose():
		push_error("Выбор второго набора должен допускать отмену до записи")
	else:
		print("GL_BLADE_CHOICE_OK")
		quit()
		return
	quit(1)
