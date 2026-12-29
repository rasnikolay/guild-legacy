extends "../design/dialog.gd"

const Stock := preload("stock.gd")
const Choice := preload("../design/option.gd")
const GUARDS := preload("guards.svg")

signal ordered(order: Dictionary)
var _order := {}
var _choices: Array[Button] = []
var _hint: Label

func _submit() -> void:
	if not visible or action.disabled or _order.is_empty(): return
	action.disabled = true
	close()
	ordered.emit(_order)

func roster(area: Control, source: Button, data: Dictionary, plot: Dictionary) -> void:
	open(area, source, "Гарнизон · " + plot.name, UI.CHOICE)
	body.add_child(UI.paragraph("Защитник даёт +%s/мин (%s). После отзыва земля останется нашей." %
		[plot.base_rate, plot.resource_name.to_lower()]))
	var grid := GridContainer.new()
	grid.columns = 2
	for axis in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(axis, UI.TIGHT)
	body.add_child(grid)
	for hero in data.candidates:
		_person(grid, hero, plot, false)
	for hero in data.recruits:
		_person(grid, hero, plot, true)
	_hint = UI.paragraph("Выберите свободного спутника.", "text", UI.MUTED)
	if not data.recruits.is_empty():
		_hint.text = "Выберите спутника для найма." if data.candidates.is_empty() else "Выберите свободного спутника или наймите нового."
	body.add_child(_hint)
	actions("Назначить", _submit)
	action.disabled = true
	for choice in _choices:
		if not choice.disabled:
			choice.grab_focus()
			return
	_hint.text = "Свободных спутников нет. Освободите защитника или дождитесь конца похода."

func _person(grid: GridContainer, hero: Dictionary, plot: Dictionary, recruit: bool) -> void:
	var face := AtlasTexture.new()
	face.atlas = GUARDS
	face.region = Rect2((hero.id.hash() % 2) * 104, 0, 104, 104)
	var status: String = hero.reason
	if status.is_empty():
		status = "Доступен найм" if recruit else "В строю глав" if hero.in_line else "Свободен"
	var choice := Choice.new(hero.name, status, face, true)
	choice.disabled = hero.reason != "" or (not recruit and not hero.free)
	choice.size_flags_horizontal = SIZE_EXPAND_FILL
	choice.choose(false, status)
	if not choice.disabled:
		choice.description.add_theme_color_override("font_color", UI.GOOD)
	choice.pressed.connect(_pick.bind(choice, hero, plot, recruit))
	_choices.append(choice)
	grid.add_child(choice)

func _pick(choice: Button, hero: Dictionary, plot: Dictionary, recruit: bool) -> void:
	if choice.disabled: return
	for other in _choices:
		other.choose(other == choice, other.accessibility_description)
	action.disabled = false
	_hint.add_theme_color_override("font_color", UI.GOLD)
	if recruit:
		_order = {"action":"join", "id":hero.id}
		_hint.text = "%s вступит в гильдию. Назначение в караул — отдельный шаг." % hero.name
		action.text = "Нанять"
		return
	_order = {"action":"assign", "index":int(plot.index), "id":hero.id}
	action.text = "Назначить" if plot.guard == "" else "Заменить"
	_hint.text = "%s заступит в караул." % hero.name
	if hero.in_line:
		_hint.text = "%s покинет строй глав и заступит в караул." % hero.name
		_hint.add_theme_color_override("font_color", UI.WARN)
	if plot.guard != "":
		_hint.text += " %s освободится." % plot.guard_name

func recall(area: Control, source: Button, plot: Dictionary) -> void:
	open(area, source, "Отозвать защитника?")
	_order = {"action":"recall", "index":int(plot.index)}
	body.add_child(UI.paragraph("%s освободится. Доход +%s/мин (%s) прекратится. Земля и запасы останутся у гильдии." %
		[plot.guard_name, plot.rate, plot.resource_name.to_lower()]))
	actions("Отозвать", _submit, true)

func development(area: Control, source: Button, plots: Array, plot: Dictionary) -> void:
	open(area, source, "Развитие · " + plot.name, UI.CHOICE)
	_order = {"action":"upgrade", "index":int(plot.index)}
	var production := "%s · при охране +%s/мин" % [plot.resource_name, plot.base_rate]
	if plot.remaining_secs > 0:
		production += " → +%s/мин через %d с" % [plot.upgraded_rate, plot.remaining_secs]
	elif plot.upgraded_rate != plot.base_rate:
		production += " → +%s/мин за %d с" % [plot.upgraded_rate, plot.duration_secs]
	body.add_child(UI.paragraph(production, "control", UI.GOLD))
	var uses: PackedStringArray = []
	for other in plots:
		if other.cost[int(plot.index)] != "0":
			uses.append(other.name)
	var spending := "Все улучшения за этот ресурс уже оплачены." if uses.is_empty() else "На развитие земель · " + ", ".join(uses)
	body.add_child(UI.paragraph(spending, "note"))
	if plot.remaining_secs <= 0 and plot.upgraded_rate != plot.base_rate:
		body.add_child(UI.rule())
		for material in plots:
			var i := int(material.index)
			if plot.cost[i] == "0": continue
			var row := UI.row()
			row.add_child(Stock.icon(i))
			row.add_child(UI.paragraph(material.resource_name))
			row.add_child(UI.label(Stock.amount(plot.cost[i]), "number"))
			var shortfall: String = plot.deficit[i]
			if shortfall != "0":
				row.add_child(UI.label("Не хватает " + Stock.amount(shortfall), "note", UI.WARN))
			else:
				row.add_child(UI.label("В запасе " + Stock.amount(material.stock), "note", UI.GOOD))
			body.add_child(row)
	if plot.reason != "":
		body.add_child(UI.paragraph(plot.reason, "text", UI.WARN))
	actions("Улучшить", _submit)
	action.disabled = not plot.can_upgrade
