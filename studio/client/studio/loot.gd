extends RefCounted

# В режиме keep при 125% область меньше исходных 1280 × 720.
# Сжимаем только ту страницу, на которой находятся кнопки маршрута.
static func mount(host: Control, sheet: Control) -> void:
	sheet.pivot_offset = sheet.size * 0.5
	var fit := func():
		if host.size.x <= 0 or host.size.y <= 0: return
		var ratios := host.size / sheet.size
		sheet.scale = Vector2.ONE * minf(1, minf(ratios.x, ratios.y))
	host.resized.connect(fit)
	fit.call()


# Ответ может прийти до второго нажатия. Занимаем и его отпускание,
# даже если в этой точке уже появилась кнопка нового боя.
var _blocked_press: InputEventMouseButton

func second_click(event: InputEvent) -> bool:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT: return false
	if event.pressed:
		_blocked_press = event if event.double_click else null
	if _blocked_press == null or _blocked_press.device != event.device: return false
	if not event.pressed: _blocked_press = null
	return true
