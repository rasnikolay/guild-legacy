extends Control

const UI := preload("../design/ui.gd")
const SkyLayer := preload("../sky_layer.gd")
const Stock := preload("stock.gd")
const WORLD := preload("world.png")
# Точки поставлены у подножия ориентиров в исходном рисунке.
const POINTS := {
	"wood": Vector2(0.51, 0.467), "stone": Vector2(0.184, 0.785),
	"wheat": Vector2(0.515, 0.755), "marble": Vector2(0.831, 0.772),
	"silver_ore": Vector2(0.194, 0.315), "gold_ore": Vector2(0.81, 0.302)
}

signal selected(index: int)

var marks: Array[Button] = []
var points: Array[Vector2] = []
var _world := Rect2()
var _plots: Array = []
var _change := ""
var _notice := Timer.new()
var _air := SkyLayer.new(SkyLayer.View.LAND)
var detail := -1:
	set(value):
		if value != detail:
			_notice.stop()
			_change = ""
		detail = value
		_air.visible = detail >= 0
		if detail < 0:
			self_modulate = Color.WHITE

func _init() -> void:
	size_flags_vertical = SIZE_EXPAND_FILL
	clip_contents = true
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_air.hide()
	add_child(_air)
	add_child(_notice)
	_notice.one_shot = true
	_notice.timeout.connect(_clear_change)
	for i in POINTS.size():
		var mark := UI.button("")
		mark.name = "Plot%d" % i
		var row := UI.row(UI.TIGHT)
		row.add_child(Stock.icon(Stock.FLAG))
		row.add_child(Stock.icon(Stock.SHIELD))
		var text := UI.column(0)
		text.add_child(UI.label("", "item"))
		text.add_child(UI.label("", "note"))
		row.add_child(text)
		var center := CenterContainer.new()
		center.add_child(row)
		mark.add_child(center)
		center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		for child in mark.find_children("*", "Control", true, false):
			child.mouse_filter = MOUSE_FILTER_IGNORE
		mark.pressed.connect(selected.emit.bind(i))
		mark.draw.connect(_pointer.bind(mark))
		marks.append(mark)
		points.append(Vector2.ZERO)
		add_child(mark)
	resized.connect(_layout)

func set_sky(source: SkyLayer.Daylight) -> void:
	_air.set_sky(source)

func _draw() -> void:
	draw_texture_rect(WORLD, _world, false)

func _pointer(mark: Button) -> void:
	var center := Vector2(roundf(mark.size.x * 0.5), 1)
	var style := mark.get_theme_stylebox("normal") as StyleBoxFlat
	if style == null: return
	var vertices := PackedVector2Array([center + Vector2(-6, 0), center - Vector2(0, 6), center + Vector2(6, 0)])
	mark.draw_colored_polygon(vertices, style.bg_color)
	mark.draw_polyline(vertices, style.border_color, 1.5, true)

func _clear_change() -> void:
	_change = ""
	_layout()

func _detail_state(plot: Dictionary) -> String:
	if plot.guard != "":
		return "%s · +%s/мин" % [_change if not _change.is_empty() else plot.guard_name, plot.rate]
	if not _change.is_empty(): return _change
	return "Наша · без охраны" if plot.owned else "Свободна"

func _layout() -> void:
	# Продолжение пейзажа за верхней и нижней планками, как в lands.html.
	_world = Rect2(0, -size.y * 0.13, size.x, size.y * 1.27)
	if _plots.is_empty(): return
	if detail >= 0:
		# С общей карты уже пришли на конкретный участок. Показываем его
		# крупно, без второго набора кнопок выбора земель.
		var scale_factor := maxf(size.x/WORLD.get_width(),size.y/WORLD.get_height())*1.72
		_world.size = WORLD.get_size()*scale_factor
		_world.position = (size*Vector2(0.5,0.64)-points[detail]*_world.size).clamp(size-_world.size,Vector2.ZERO)
		_air.frame = _world
		_air.queue_redraw()
	queue_redraw()
	for i in marks.size():
		var mark := marks[i]
		mark.visible = detail < 0 or i == detail
		if not mark.visible: continue
		var row := mark.get_child(0).get_child(0)
		var title := row.get_child(2).get_child(0)
		title.theme = UI.theme_for(size.x < 900)
		var compact := size.x < 900
		title.theme_type_variation = "GuildControl" if compact else "GuildItem"
		title.custom_minimum_size.y = UI.TYPE.control.y if compact else UI.TYPE.item.y
		var plot: Dictionary = _plots[i]
		var state := row.get_child(2).get_child(1)
		if detail >= 0:
			state.text = _detail_state(plot)
		elif plot.guard != "":
			state.text = ("+%s/мин" if compact else "Охрана · +%s/мин") % plot.rate
		elif plot.owned:
			state.text = "Без охраны" if compact else "Наша · без охраны"
		else:
			state.text = "Свободна"
		if detail >= 0:
			mark.accessibility_name = "%s · %s · %s" % [plot.name, plot.resource_name, state.text]
			if plot.guard == "": mark.accessibility_name += " · При охране +%s/мин" % plot.base_rate
			mark.tooltip_text = mark.accessibility_name + "\n← →  Сменить участок   ·   Enter  К действиям"
		var at := _world.position + points[i] * _world.size
		mark.size = row.get_combined_minimum_size() + Vector2(20, 10)
		mark.position = Vector2(clampf(at.x - mark.size.x / 2, 8, size.x - mark.size.x - 8),
			clampf(at.y, 10, size.y - mark.size.y - 8)).round()

	if detail >= 0: return
	# У длинных названий на узком экране края крайних меток упираются в рамку.
	var fields := marks[Stock.KEYS.find("wheat")]
	var left := marks[Stock.KEYS.find("stone")].get_rect().end.x + UI.TIGHT
	var right := marks[Stock.KEYS.find("marble")].position.x - fields.size.x - UI.TIGHT
	fields.position.x = clampf(fields.position.x, left, right)
	var forest := marks[Stock.KEYS.find("wood")]
	var min_y := marks[Stock.KEYS.find("silver_ore")].get_rect().end.y + UI.TIGHT
	forest.position.y = maxf(forest.position.y, min_y)

func present(plots: Array, current: int, confirmed := false) -> void:
	# Сообщаем только о принятом приказе. Фоновое чтение может обновить
	# запасы или доход в этот же момент, не повторяя подтверждение.
	if detail >= 0 and not _plots.is_empty() and _plots[detail].guard != plots[detail].guard:
		var before: Dictionary = _plots[detail]
		var after: Dictionary = plots[detail]
		_change = ""
		if confirmed:
			if after.guard == "": _change = "Караул снят · " + before.guard_name
			elif before.guard == "": _change = "В карауле · " + after.guard_name
			else: _change = "%s → %s" % [before.guard_name, after.guard_name]
			_notice.start(3.5)
	_plots = plots
	for plot in plots:
		var i := int(plot.index)
		points[i] = POINTS[plot.key]
		var mark := marks[i]
		var guarded: bool = plot.guard != ""
		var active := i == current
		var row := mark.get_child(0).get_child(0)
		row.get_child(0).visible = not guarded
		row.get_child(1).visible = guarded
		var caption := row.get_child(2).get_child(0)
		var state := row.get_child(2).get_child(1)
		caption.text = plot.name
		state.add_theme_color_override("font_color", UI.GOOD if guarded else UI.GOLD if active else UI.MUTED)
		if detail < 0:
			var status := "Охрана · +%s/мин" % plot.rate if guarded else ("Наша · без охраны" if plot.owned else "Свободна")
			mark.accessibility_name = "%s · %s · %s" % [plot.name, plot.resource_name, status]
			mark.tooltip_text = "%s · %s" % [plot.resource_name, plot.guard_name if guarded else "При охране +%s/мин" % plot.base_rate]
		var fill := Color("422f1e") if active else Color("10252ff7")
		var edge := UI.FOCUS if active else UI.GOOD if guarded else UI.GOLD
		for mode in ["normal", "hover", "pressed"]:
			var skin := UI.box(fill if mode == "normal" else fill.lightened(0.12), edge)
			skin.shadow_color = Color("ffc56370") if active else Color("00000092")
			skin.shadow_size = 12 if active else 6
			skin.shadow_offset.y = 3
			mark.add_theme_stylebox_override(mode, skin)
	_layout()
