extends "../design/room.gd"

const Worksite := preload("worksite.gd")
const Stock := preload("../lands/stock.gd")
const Orders := preload("../lands/guild_orders.gd")
const Sheet := preload("../design/dialog.gd")
const KEYS := ["sawmill", "stoneworks"]
const TAB_NAMES := ["Лесопилка", "Мастерская"]

signal selected(index: int)
var site := Worksite.new()
var tabs: Array[Button] = []
var action := UI.button("", "primary")
var guard := UI.button("К караулу")
var retry := UI.button("Обновить")
var hint := UI.paragraph("", "note")
var rate := UI.paragraph("", "control", UI.GOOD)
var heading := UI.label("", "item", UI.GOLD)
var _pair := UI.row(UI.STEP)
var _flow := UI.row()
var _cost := UI.label("Стоимость", "control", UI.TITLE)
var _quote := UI.row(UI.TIGHT)
var _stocks: Array[Label] = []
var _rates: Array[Label] = []
var _prices: Array[Label] = []
var _balances: Array[Label] = []


func _ready() -> void:
	super()
	title.text = "Строительство"
	panorama.texture = null
	panorama.add_child(site)
	for i in KEYS.size():
		var pair := UI.row(UI.TIGHT)
		slots.add_child(pair)
		pair.add_child(Stock.icon(i,32))
		var figures := UI.column(0)
		pair.add_child(figures)
		figures.add_child(UI.label(["Брёвна", "Камень"][i], "note"))
		var line := UI.row(UI.TIGHT)
		figures.add_child(line)
		_stocks.append(UI.label("", "amount", UI.TITLE))
		_rates.append(UI.label("", "note", UI.GOOD))
		line.add_child(_stocks[i])
		line.add_child(_rates[i])
		var tab := UI.tab(TAB_NAMES[i])
		_pair.add_child(tab)
		tabs.append(tab)
		tab.pressed.connect(func(): selected.emit(i))
		var column := UI.column(0)
		column.size_flags_horizontal = SIZE_EXPAND_FILL
		if i: _quote.add_child(UI.rule(true))
		_quote.add_child(column)
		var price := UI.row(UI.TIGHT)
		price.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_child(price)
		price.add_child(Stock.icon(i,26))
		_prices.append(UI.label("", "amount", UI.TITLE))
		price.add_child(_prices[i])
		var balance := UI.paragraph("", "note")
		balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(balance)
		_balances.append(balance)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",UI.box(UI.DARK,UI.RULE))
	frame.add_child(UI.inset(_pair,UI.STEP))
	details.add_child(frame)
	details.add_child(heading)
	guard.custom_minimum_size = Vector2(118, UI.HIT)
	guard.size_flags_vertical = SIZE_SHRINK_CENTER
	_flow.add_child(rate)
	_flow.add_child(guard)
	details.add_child(_flow)
	details.add_child(UI.rule())
	details.add_child(_cost)
	details.add_child(_quote)
	details.add_child(hint)
	action.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_child(action)
	details.add_child(retry)
	resized.connect(_adapt)
	_adapt()


func _adapt() -> void:
	_cost.visible = _quote.visible
	if service.position.x == 0:
		details.add_theme_constant_override("separation", UI.STEP if service.size.y < 360 else UI.TIGHT)


func message(text: String, error := false) -> void:
	for node in details.get_children():
		node.visible = node == hint or (node == retry and error)
	for slot in slots.get_children(): slot.hide()
	site.clear()
	notice(text, error)
	if error: retry.grab_focus()


func notice(text: String, warn := false) -> void:
	hint.text = text
	hint.visible = not text.is_empty()
	hint.add_theme_color_override("font_color", UI.WARN if warn else UI.MUTED)


static func effect(work: Dictionary, plot: Dictionary) -> String:
	if plot.guard == "":
		return "%s · нет караула\nПри охране прибавка +%s/мин" % [plot.resource_name, work.bonus_rate]
	if work.built:
		return "%s · +%s/мин" % [plot.resource_name, work.rate]
	return "%s · +%s → +%s/мин" % [plot.resource_name, work.rate, work.future_rate]


func present(data: Dictionary, index: int, reduced: bool) -> void:
	for node in details.get_children(): node.show()
	retry.hide()
	var work: Dictionary = data.works[index]
	var plot: Dictionary = data.plots[int(work.resource_index)]
	var running: bool = work.remaining_secs > 0
	var paid: bool = running or work.built
	site.present(data.works, index, reduced)
	for i in KEYS.size():
		var item: Dictionary = data.works[i]
		var material: Dictionary = data.plots[i]
		slots.get_child(i).show()
		_stocks[i].text = Stock.compact(material.stock)
		_stocks[i].tooltip_text = Stock.amount(material.stock)
		_rates[i].text = "+%s/мин" % material.rate if material.rate != "0" else ""
		_rates[i].visible = material.rate != "0"
		UI.select_tab(tabs[i], i == index)
		# Остаток виден один раз, на площадке или на вкладке фоновой работы.
		var counting: bool = i != index and item.remaining_secs > 0
		tabs[i].icon = site.seconds.icon if counting else null
		tabs[i].text = "%d с" % item.remaining_secs if counting else TAB_NAMES[i]
		tabs[i].accessibility_name = item.name
		if counting: tabs[i].accessibility_name += " · " + tabs[i].text
		var amount: String = work.cost[i]
		var deficit: String = work.deficit[i]
		_prices[i].text = Stock.amount(amount)
		var line := _balances[i]
		var stock := Stock.amount(material.stock)
		line.text = "В запасе " + stock
		var missing := not paid and deficit != "0"
		if missing:
			line.text += " · Не хватает " + Stock.amount(deficit)
		elif not paid:
			line.text += " · Останется " + Stock.amount(Orders.balance(material.stock, amount, true))
		line.add_theme_color_override("font_color", UI.WARN if missing else UI.MUTED)
		line.accessibility_name = "%s · %s · %s" % [material.resource_name, amount, line.text]
	heading.text = work.name
	rate.text = effect(work, plot)
	guard.tooltip_text = "Земли · " + plot.name
	if plot.get("guard_name","") != "":
		guard.tooltip_text += " · " + plot.guard_name
	guard.accessibility_name = guard.text + " · " + guard.tooltip_text
	_quote.visible = not work.built
	_cost.text = "Уже оплачено" if running else "Стоимость"
	action.visible = not work.built
	action.disabled = not (work.can_assist if running else work.can_build)
	action.text = "" if running else "Построить · %d с" % work.duration_secs
	action.icon = site.seconds.icon if running else null
	action.accessibility_name = "Работать на стройке · " + work.name if running else action.text
	action.size_flags_horizontal = SIZE_SHRINK_CENTER if running else SIZE_FILL
	action.custom_minimum_size.x = 72 if running else UI.HIT
	action.theme_type_variation = UI.button_variant("normal" if running else "primary")
	if running and not work.can_assist:
		notice(work.reason, true)
	elif running or data.works[1-index].remaining_secs > 0:
		notice("")
	elif work.built:
		var status := "Добыча идёт под охраной." if plot.guard != "" else "Для добычи назначьте караул."
		notice("В запасе %s. %s" % [Stock.amount(plot.stock),status])
	elif not work.can_build:
		notice(work.reason, true)
	else:
		notice("Материалы спишутся один раз после подтверждения.")
	_adapt()


func confirm(work: Dictionary, plots: Array, submit: Callable) -> Sheet:
	var dialog := Sheet.new()
	dialog.open(self, action, "Начать стройку?", UI.CHOICE)
	dialog.body.add_child(UI.label(work.name, "item", UI.GOLD))
	dialog.body.add_child(UI.paragraph(effect(work, plots[int(work.resource_index)]), "text", UI.GOOD))
	for i in KEYS.size():
		var row := UI.row()
		row.add_child(Stock.icon(i,26))
		row.add_child(UI.paragraph("%s · %s   Останется %s" % [plots[i].resource_name, Stock.amount(work.cost[i]),
			Stock.amount(Orders.balance(plots[i].stock,work.cost[i],true))]))
		dialog.body.add_child(row)
	dialog.body.add_child(UI.paragraph("Оплата сразу. Стройка займёт %d с." % work.duration_secs, "note"))
	dialog.actions("Построить", submit, true)
	return dialog
