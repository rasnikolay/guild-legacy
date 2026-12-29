extends Panel

const UI := preload("../design/ui.gd")
const Choice := preload("../design/option.gd")
const Finish := preload("res://r02/forge/fittings.gd")
const Portraits := preload("res://actors/portraits/portraits.gd")

signal section_changed(guests: bool)
signal selected(id: String)

var guests := UI.tab("Гости")
var members := UI.tab("В гильдии")
var choices := UI.column(UI.TIGHT)
var hire := UI.button("Нанять бесплатно", "primary")
var retry := UI.button("Обновить")
var message := UI.paragraph("", "text", UI.WARN)
var _scroll := ScrollContainer.new()
var _body := BoxContainer.new()
var _pad := UI.inset(_body)
var _list := UI.column(UI.GAP)
var _hint := UI.paragraph("", "text", UI.MUTED)
var _card := UI.column(UI.GAP)
var _name := UI.label("", "title")
var _portrait := TextureRect.new()
var _status := UI.paragraph("", "control")
var _detail := UI.paragraph("")
var _bio := UI.paragraph("", "text", UI.MUTED)
var _facts := UI.paragraph("", "note")
var _tabs := PanelContainer.new()


func _ready() -> void:
	add_child(_scroll)
	_scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(_pad)
	_pad.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_child(_list)
	_list.add_child(_tabs)
	var frame := UI.box(Color("06141d"), Color("52656c"))
	frame.set_content_margin_all(4)
	_tabs.add_theme_stylebox_override("panel", frame)
	var tabs := UI.row(UI.STEP)
	_tabs.add_child(tabs)
	tabs.add_child(guests)
	tabs.add_child(members)
	guests.pressed.connect(section_changed.emit.bind(true))
	members.pressed.connect(section_changed.emit.bind(false))
	_list.add_child(_hint)
	_list.add_child(choices)
	_list.add_child(message)
	_list.add_child(retry)
	_card.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_child(_card)
	_card.add_child(UI.rule())
	var row := UI.row(UI.GAP)
	_card.add_child(row)
	_portrait.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_portrait.mouse_filter = MOUSE_FILTER_IGNORE
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(_portrait)
	var lines := UI.column(UI.STEP)
	lines.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(lines)
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lines.add_child(_name)
	lines.add_child(_status)
	_card.add_child(_bio)
	_card.add_child(_detail)
	_card.add_child(_facts)
	_card.add_child(hire)


func fit(narrow: bool) -> void:
	var frame := UI.box(Color("0b1c26"), UI.BRONZE, 0)
	frame.set_corner_radius_all(0)
	frame.set_border_width(SIDE_TOP if narrow else SIDE_LEFT, 1)
	add_theme_stylebox_override("panel", frame)
	var compact := narrow or size.y < 600
	var pad := UI.GAP if compact else 26
	for side in ["top","bottom","left","right"]:
		_pad.add_theme_constant_override("margin_" + side, pad)
	_body.vertical = not narrow
	_body.add_theme_constant_override("separation", UI.INSET if compact else UI.BLOCK)
	_portrait.custom_minimum_size = Vector2.ONE * (58 if compact else 80)
	_name.theme = UI.theme_for(compact)
	_bio.theme_type_variation = "GuildNote" if compact else "GuildText"
	_card.get_child(0).visible = not narrow
	for column in [_list, _card]:
		column.add_theme_constant_override("separation", UI.TIGHT if compact else UI.INSET)
	for tab in [guests, members]:
		tab.add_theme_font_size_override("font_size", 17 if narrow else 20)


func _clear() -> void:
	for child in choices.get_children():
		choices.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0


func notice(text: String, error := false) -> void:
	_clear()
	_tabs.hide()
	_hint.hide()
	_card.hide()
	message.show()
	message.text = text
	message.add_theme_color_override("font_color", UI.WARN if error else UI.MUTED)
	retry.visible = error


func _face(id: String) -> Texture2D:
	return Portraits.get_portrait(int(id))


static func available(home: Dictionary, person: Dictionary) -> bool:
	return person.free and not person.on_guard and person.reason.is_empty() \
			and not home.lands.plots.any(func(plot): return plot.guard == person.id) \
			and not home.get("runs", []).any(func(run): return person.id in run.slots)


# До приёма имя приходит из приглашения, затем из списка гильдии.
# Тёзки могут оказаться на разных вкладках или совпасть с основателем.
static func display_name(home: Dictionary, person: Dictionary) -> String:
	for other in home.lands.recruits + home.lands.candidates + home.get("heroes", []):
		if other.id != person.id and other.get("name") == person.name:
			return "№%s · %s" % [person.id, person.name]
	return person.name


func _state(home: Dictionary, person: Dictionary, guest: bool, brief := false) -> String:
	if guest:
		return "Можно пригласить" if person.reason.is_empty() else "Найм недоступен"
	for plot in home.lands.plots:
		if plot.guard == person.id:
			return "В карауле" if brief else "Караул · " + plot.name
	if person.on_guard: return "В карауле"
	for run in home.get("runs", []):
		if person.id in run.slots:
			return "В вылазке" if brief else "В вылазке · " + run.title
	if not available(home, person): return person.reason if not person.reason.is_empty() else "Занят"
	return "В строю глав" if person.in_line else "Можно в отряд"


func present(home: Dictionary, guest: bool, id: String) -> void:
	_clear()
	_tabs.show()
	_hint.show()
	message.hide()
	retry.hide()
	guests.text = "Гости · %d" % home.lands.recruits.size()
	members.text = "В гильдии · %d" % home.lands.candidates.size()
	Finish.tab(guests, guest, not _body.vertical)
	Finish.tab(members, not guest, not _body.vertical)
	var people: Array = home.lands.recruits if guest else home.lands.candidates
	if guest:
		_hint.text = "Кого пригласить в гильдию?" if people.size() else "У стойки нет новых гостей."
	else:
		_hint.text = "Кого взять с собой в бой?" if people.size() else "В гильдии пока нет спутников. Загляните к гостям у стойки."
	for person in people:
		var state := _state(home, person, guest, true)
		var choice := Choice.new(display_name(home, person), state, _face(person.id), true)
		choice.title.clip_text = true
		choice.title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		choice.tooltip_text = choice.title.text
		choice.set_meta("id", person.id)
		choice.pressed.connect(selected.emit.bind(person.id))
		choices.add_child(choice)
	select(home, guest, id)


func select(home: Dictionary, guest: bool, id: String) -> void:
	_card.hide()
	hire.hide()
	var people: Array = home.lands.recruits if guest else home.lands.candidates
	for i in people.size():
		var person: Dictionary = people[i]
		var choice: Choice = choices.get_child(i)
		choice.choose(person.id == id, choice.accessibility_description)
		if person.id != id: continue
		_card.show()
		_name.text = choice.title.text
		_name.tooltip_text = _name.text
		_portrait.texture = _face(id)
		_status.text = _state(home, person, guest)
		_status.add_theme_color_override("font_color", UI.GOLD)
		_bio.text = person.bio.strip_edges() if person.get("bio") is String else ""
		_bio.visible = not _bio.text.is_empty()
		_facts.text = ""
		if guest:
			_detail.text = "Приходит со своим оружием. Может сражаться в отряде или охранять землю."
			if not person.reason.is_empty(): _detail.text = person.reason
			hire.show()
			hire.disabled = not person.reason.is_empty()
		else:
			_member(home, person)
		_facts.visible = not _facts.text.is_empty()


func _member(home: Dictionary, person: Dictionary) -> void:
	for hero in home.get("heroes", []):
		if hero.id != person.id: continue
		var role: Dictionary = hero.role if hero.get("role") is Dictionary else {}
		var gear := PackedStringArray()
		for value in [role.get("title"), hero.get("weapon")]:
			if value is String and not value.is_empty(): gear.append(value)
		var facts := PackedStringArray()
		if not gear.is_empty(): facts.append(" · ".join(gear))
		if hero.has_all(["attack", "health"]):
			facts.append("Атака %s   ·   Здоровье %s" % [hero.attack, hero.health])
		if role.get("effect") is String and not role.effect.is_empty(): facts.append(role.effect)
		_facts.text = "\n".join(facts)
		break
	if person.on_guard or home.lands.plots.any(func(plot): return plot.guard == person.id):
		_detail.text = "Чтобы взять в бой, отзовите с участка или смените караул."
	elif home.get("runs", []).any(func(run): return person.id in run.slots):
		_detail.text = "В другой отряд можно взять после возвращения."
	elif available(home, person):
		_status.add_theme_color_override("font_color", UI.GOOD)
		_detail.text = "Можно взять в бой при сборе отряда."
	else:
		_detail.text = "Сейчас нельзя взять в бой."
