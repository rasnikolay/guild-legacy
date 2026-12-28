extends Control

signal changed
const Interface := preload("res://r02/insignia/interface.gd")
const Opening := preload("res://r02/map/task_opening.gd")
const Divider := preload("res://r02/insignia/task_divider.gd")
const Navigator := preload("res://r02/map/navigator.gd")

var targets_available: Callable
var indices := []
var items := [0,0]
var side := 0
var tabs: Array[Button] = []
var picks: Array[Button] = []
var _frames := []
var _paging: Array[Label] = []
var _risk: Array[Label] = []
var _pay: Array[Label] = []
var _details: Array[Label] = []
var _counts := [0,0]


func _ready() -> void:
	hide()
	for i in 2:
		var panel := ColorRect.new()
		panel.position = Vector2(392*i,0)
		panel.size = Vector2(376,380)
		panel.color = Color("081824")
		add_child(panel)
		var frame := Divider.new()
		frame.position = Vector2(14,14)
		frame.size = Vector2(348,352)
		panel.add_child(frame)
		_frames.append(frame)
		var tab := _button(panel,14)
		tab.pressed.connect(select.bind(i))
		tabs.append(tab)
		_paging.append(_label(panel,64,24))
		_risk.append(_label(panel,64,116))
		_risk[i].vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_pay.append(_label(panel,200,50))
		var pick := _button(panel,254)
		pick.pressed.connect(cycle.bind(i))
		picks.append(pick)
		_details.append(_label(panel,302,66))


func _button(panel: Control, y: int) -> Button:
	var button := Button.new()
	panel.add_child(button)
	button.position = Vector2(14,y)
	button.size = Vector2(348,44)
	Interface.button(button,"secondary")
	button.add_theme_font_size_override("font_size",17)
	button.clip_text = true
	return button


func _label(panel: Control, y: int, height: int) -> Label:
	var label := Label.new()
	panel.add_child(label)
	label.position = Vector2(14,y)
	label.size = Vector2(348,height)
	Interface.label(label,"note")
	label.add_theme_font_size_override("font_size",16)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_PASS
	return label


static func partner(routes: Array, current: int) -> int:
	var row: Dictionary = routes[current]
	if not row.unlocked or not row.has_all(["grant_version","location_id"]) or row.get("loot",[]).is_empty() or not row.get("payout") is Dictionary:
		return -1
	for link in row.get("tasks",[]):
		for i in routes.size():
			var other: Dictionary = routes[i]
			if (other.unlocked and other.id != row.id and other.id == link.get("route_id")
					and other.difficulty == link.get("difficulty") and other.get("location_id") == row.location_id
					and other.has("grant_version") and not other.get("loot",[]).is_empty() and other.get("payout") is Dictionary):
				return i
	return -1


func select(index: int) -> void:
	side = index
	changed.emit()
	tabs[side].grab_focus()


func cycle(index: int) -> void:
	side = index
	items[side] = (items[side]+1) % _counts[side]
	changed.emit()
	picks[side].grab_focus()


func render(routes: Array, slots: Array) -> void:
	var checked: bool = targets_available.is_valid() and targets_available.call()
	for i in 2:
		var route: Dictionary = routes[indices[i]]
		_counts[i] = route.loot.size()
		var item: Dictionary = route.loot[items[i]]
		var forecast := Opening.forecast(route,slots,checked)
		_frames[i].present(forecast,i == side)
		var lines := Opening.lines(forecast)
		tabs[i].text = ("А" if i == 0 else "Б") + " · " + Navigator.titled(route)
		_risk[i].text = route.get("danger","") if lines.is_empty() else "Зал 1 · до защиты\n" + "\n".join(lines)
		if forecast.has("first_target") and not lines.is_empty():
			var target: Dictionary = forecast.first_target
			var place: String = preload("res://r02/map/party.gd").PLACES[int(target.slot)]
			_risk[i].text = "Зал 1 · замах на №%s · %s\n%s\nШаг %d · ударов %d · до защиты %d" % [
				target.hero_id,place,lines[0],forecast.contact_tick,forecast.hits,forecast.raw_damage]
		_risk[i].tooltip_text = _risk[i].text + ("\n" + route.get("danger","") if not lines.is_empty() else "")
		_pay[i].text = "При победе · %d золота\nКаждому %d опыта" % [route.payout.gold,route.payout.xp]
		picks[i].text = "%s · %s%s" % [item.name,item.chance,"  ›" if _counts[i] > 1 else ""]
		var paging: bool = _counts[i] > 1
		_paging[i].visible = paging
		_paging[i].text = "› Листать вещи без выбора цели · %d из %d" % [items[i]+1,_counts[i]] if paging else ""
		_risk[i].position.y = 90 if paging else 64
		_risk[i].size.y = 90 if paging else 116
		picks[i].tooltip_text = picks[i].text + (" · " + _paging[i].text if paging else "")
		picks[i].accessibility_description = _paging[i].text
		_details[i].text = (item.get("stat","") + " · " + item.get("detail","")).strip_edges()
		_details[i].tooltip_text = _details[i].text
		tabs[i].tooltip_text = tabs[i].text + "\n" + _risk[i].tooltip_text + "\n" + _pay[i].text
		tabs[i].accessibility_description = _risk[i].text + "\n" + _pay[i].text + "\nВариант поиска · " + picks[i].text


func clear() -> void:
	hide()
	indices = []
	items = [0,0]
	side = 0
	for frame in _frames:
		frame.present({},false)
