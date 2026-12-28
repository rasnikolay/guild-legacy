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
