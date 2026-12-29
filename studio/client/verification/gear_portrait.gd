extends "res://verification/wardrobe.gd"

# Тёзки в разных порядках во дворе и в списке. Данные о форме вещей
# берём из отдельного снимка двора, как при обычном входе в снаряжение.
const Residents := preload("res://places/a/residents.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const GearMenu := preload("res://r02/gear/gear_menu.gd")
var yard := Residents.new()
var development := Portrait.new(true,false,true)


func _select(id: String) -> bool:
	home.hero_id = id
	yard.present(home.yard.heroes,false,0.0,id)
	development.present(home,id)
	gear.heroes.present(home)
	var view := _view(12)
	view.hero_id = id
	view.hero_name = "А"
	view.erase("focus_id")
	gear.present(view)
	if gear._board.narrow:
		if not _inventory() or not _tap(gear._rows[1]): return false
	else:
		gear._hover(1)
	if not _check(gear.selected_item_id() == gear._rows[1]._item.id,"Выбор в сумке должен сменить сравнение"): return false
	var portrait = gear._board.portrait
	var figure = portrait._figure
	var resident = yard._figures[yard._placements[id]]
	if not _check(portrait.is_visible_in_tree() and figure.visible and portrait._name.text == "№"+id+" · А",
			"Снаряжение должно показывать выбранного героя с номером"): return false
	for model in [resident,development._figure]:
		if not _check(figure._emblem == model._emblem and figure._wide == model._wide
				and figure._blade_trim == model._blade_trim and figure._chest == model._chest
				and figure._gloves == model._gloves and figure._boots == model._boots,
				"Облик и надетые вещи должны совпадать со двором и развитием при просмотре замены"): return false
	return true


func _framing() -> bool:
	var portrait = gear._board.portrait
	var figure = portrait._figure
	var frame := Rect2(Vector2.ZERO,portrait.size)
	for phase in [0.0,0.25,0.5,0.75]:
		figure.pose("idle",phase,Vector2(2,-1))
		var tip: Vector2 = figure.transform * figure.blade_tip()
		if not _check(frame.has_point(tip) and tip.x < gear._slots[0].position.x,
				"Остриё должно оставаться между колонками снаряжения"): return false
	for label: Label in [portrait._name,portrait._rank]:
		if not _check(frame.encloses(label.get_rect()),"Подпись героя должна помещаться под фигурой"): return false
	return true


func _long_names() -> bool:
	var long_name := "Ш".repeat(512)
	var data := home.duplicate(true)
	data.heroes[1].name = long_name
	data.hero_id = "5"
	var view := _view(12)
	view.hero_id = "5"
	view.hero_name = long_name
	view.rows = [_card("900",0)]
	view.rows[0].name = long_name
	view.erase("focus_id")
	gear.heroes.present(data)
	gear.present(view)
	if not _inventory() or not _tap(gear._rows[0]): return false
	var id: String = gear.selected_item_id()
	var card: Label = gear._board.pair.get_node("BagName")
	var picker: Button = gear.heroes
	if not _check(gear._catalog.held == id and long_name in card.tooltip_text
			and long_name in gear._rows[0].accessibility_name and long_name in picker.accessibility_name
			and picker.text.begins_with("№5") and picker is GearMenu.Opener and "▾" not in picker.text
			and picker.get_theme_stylebox("normal").get_margin(SIDE_RIGHT) >= GearMenu.Opener.RIGHT
			and _visible(gear._equip) and _visible(picker),
			"Длинные имена должны сохраняться в описании, номер и кнопки должны оставаться видны"): return false
	if not _tap(picker): return false
	var letter := InputEventKey.new()
	letter.unicode = "А".unicode_at(0)
	letter.pressed = true
	root.push_input(letter,true)
	if not _check(gear._choice.buttons[0].has_focus(),"Ввод буквы должен находить героя по имени"): return false
	_key(KEY_ESCAPE)
	return _check(gear.selected_item_id() == id and picker.has_focus() and not gear._choice.visible,
			"После закрытия списка должны сохраниться выбор вещи и фокус")


func _personal_art() -> bool:
	var data := home.duplicate(true)
	data.heroes[0].id = "1"
	data.hero_id = "1"
	data.yard.heroes[1].hero_id = "1"
	gear.heroes.present(data)
	var view := _view(12)
	view.hero_id = "1"
	gear.present(view)
	var portrait = gear._board.portrait
	var expected := preload("res://actors/portraits/portraits.gd").get_portrait(1)
	return _check(portrait.face.is_visible_in_tree() and portrait.face.portrait == expected
			and gear._party[0].icon == expected and not portrait._figure.is_visible_in_tree()
			and gear._slots[0]._item.id == view.slots[0].worn.id,
			"Личный портрет и надетое оружие должны принадлежать выбранному герою")


func _run() -> void:
	for id in ["4","5"]:
		home.heroes.append({"id":id,"level":1,"attack":12,"health":40,"busy_reason":"","name":"А"})
	home.yard = {"heroes":[{"hero_id":"5","free":true,"equipment":{"shapes":{"blade":"b"}}},
		{"hero_id":"4","free":true,"equipment":{"wide":true,"chest":true,"gloves":true,
			"boots":true,"shapes":{"blade":"d"}}}]}
	gear = Gear.instantiate()
	root.add_child(yard)
	root.add_child(development)
	root.add_child(gear)
	for width in [740,1280]:
		for scale in [1.0,1.25]:
			await _resize(width,scale)
			for id in ["4","5"]:
				if not _select(id) or not _framing(): return
			if not _long_names() or not _personal_art(): return
	home.yard.heroes.clear()
	gear.heroes.present(home)
	var view := _view(12)
	view.hero_id = home.hero_id
	gear.present(view)
	if not _check(not gear._board.portrait._figure.visible,
			"Без снимка вещей не должен оставаться прежний герой"): return
	gear.free()
	yard.free()
	development.free()
	print("GEAR_PORTRAIT_OK")
	quit(0)
