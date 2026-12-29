extends RefCounted

# На физической клавиатуре положение клавиш одинаково в обеих раскладках.
const ROUTES := {KEY_I:"bag", KEY_M:"chapters", KEY_P:"progress"}
const HELP := [
	["I / Ш", "Инвентарь и склад", "", "сумка вещи"],
	["M / Ь", "Карта мира · Главы и земли"],
	["P / З", "Характеристики и Школы", "", "развитие героя бонусы"],
]

static func route(event: InputEvent, window: Window) -> String:
	if not event is InputEventKey or not event.pressed or event.echo or event.is_command_or_control_pressed() \
			or event.alt_pressed or event.shift_pressed or event.meta_pressed or event.ctrl_pressed:
		return ""
	var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
	var action: String = ROUTES.get(code, "")
	if action.is_empty() and not event.physical_keycode:
		var letter := String.chr(event.unicode if event.unicode else event.keycode).to_upper() if int(event.keycode) < 0x110000 else ""
		action = {"Ш":"bag", "Ь":"chapters", "З":"progress"}.get(letter,"")
	if action.is_empty(): return ""
	var focus := window.gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return ""
	for popup: Window in window.get_embedded_subwindows():
		if popup.visible: return ""
	return action
