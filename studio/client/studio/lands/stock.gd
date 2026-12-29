extends HBoxContainer

const UI := preload("../design/ui.gd")
const Icons := preload("../desktop/resources/icons.gd")
const EMBLEMS := preload("emblems.svg")
const KEYS := ["wood", "stone", "wheat", "marble", "silver_ore", "gold_ore"]
const FLAG := 6
const SHIELD := 7

var _titles: Array[Label] = []
var _totals: Array[Label] = []
var _rates: Array[Label] = []

static func icon(index: int, extent := 28) -> TextureRect:
	if index < KEYS.size():
		return Icons.icon(KEYS[index], extent)
	var atlas := AtlasTexture.new()
	atlas.atlas = EMBLEMS
	atlas.region = Rect2((index - FLAG) * 96, 0, 96, 96)
	var picture := TextureRect.new()
	picture.texture = atlas
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size = Vector2.ONE * extent
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	return picture

static func amount(value: String) -> String:
	var result := value
	var offset := value.length() - 3
	while offset > 0:
		result = result.insert(offset, " ")
		offset -= 3
	return result

static func compact(value: String) -> String:
	if value.length() <= 5: return amount(value)
	var power := floori((value.length() - 1) / 3.0)
	return value.left(-power * 3) + ["", " т.", " млн", " млрд", " трлн", " квадр.", " квинт."][power]

func _init() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	custom_minimum_size.y = 48
	add_theme_constant_override("separation", UI.STEP)
	for i in KEYS.size():
		var pair := UI.row(UI.STEP)
		pair.size_flags_horizontal = SIZE_EXPAND_FILL
		pair.add_child(icon(i))
		var values := UI.column(0)
		values.size_flags_vertical = SIZE_SHRINK_CENTER
		var figures := BoxContainer.new()
		var title := UI.label("", "note")
		var total := UI.label("", "number", UI.TITLE)
		var rate := UI.label("", "note", UI.GOOD)
		_titles.append(title)
		_totals.append(total)
		_rates.append(rate)
		values.add_child(title)
		values.add_child(figures)
		figures.add_child(total)
		figures.add_child(rate)
		pair.add_child(values)
		add_child(pair)

func fit(wide: bool) -> void:
	for i in KEYS.size():
		_titles[i].visible = wide
		var figures := _totals[i].get_parent() as BoxContainer
		figures.vertical = not wide
		figures.add_theme_constant_override("separation", UI.STEP if wide else 0)

func present(plots: Array, show_rates := true) -> void:
	for plot in plots:
		var i := int(plot.index)
		_titles[i].text = plot.resource_name
		_totals[i].text = compact(plot.stock)
		_rates[i].text = "+%s/мин" % plot.rate
		_rates[i].visible = show_rates and plot.rate != "0"
		var hint := "%s · %s" % [plot.resource_name, amount(plot.stock)]
		if plot.rate != "0": hint += " · " + _rates[i].text
		var pair := get_child(i)
		pair.tooltip_text = hint
		pair.accessibility_name = hint
