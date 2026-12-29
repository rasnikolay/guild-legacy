extends Control

signal home_requested()
signal retry_requested()
signal equipment_requested()

const VICTORY := preload("res://features/summary/victory.svg")
const DEFEAT := preload("res://features/summary/defeat.svg")
const GOLD := Color("ffdd9d")
const LOSS := Color("ffad94")
const GAIN := Color("90e0b7")
const MUTED := Color("b6c5c6")
const TICKS_PER_SECOND := 60

@onready var _home: Button = %Home
@onready var _retry: Button = %Retry
@onready var _equipment: Button = %Equipment


func _ready() -> void:
	_home.pressed.connect(home_requested.emit)
	_retry.pressed.connect(retry_requested.emit)
	_equipment.pressed.connect(equipment_requested.emit)
	visibility_changed.connect(_focus_action)


func present(data: Dictionary) -> void:
	if not is_node_ready():
		await ready
	var victory: bool = data["victory"]
	%WriteWarning.visible = data.get("write_unconfirmed", false)
	%Emblem.texture = VICTORY if victory else DEFEAT
	%Title.text = "Победа" if victory else "Поражение"
	%Title.modulate = GOLD if victory else LOSS
	_present_time(data["elapsed_ticks"], data["previous_ticks"])
	_present_amounts(data["gold"] if victory else 0, data["experience"] if victory else 0)
	_present_weapon(data["weapon"] if victory else {})
	_arrange_actions()
	if is_visible_in_tree():
		_focus_action()
	else:
		modulate.a = 0.25
		show()
		var reveal := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		reveal.tween_property(self, "modulate:a", 1.0, 0.16)


func _present_time(elapsed_ticks: int, previous_ticks: int) -> void:
	var elapsed := _centiseconds(elapsed_ticks)
	%Elapsed.text = _clock(elapsed)
	%PreviousColumn.visible = previous_ticks > 0
	%DifferenceColumn.visible = previous_ticks > 0
	if previous_ticks <= 0:
		return
	var previous := _centiseconds(previous_ticks)
	%Previous.text = _clock(previous)
	# Сравниваем показанные величины, чтобы сотые сходились при округлении.
	var difference := elapsed - previous
	%Difference.text = _sign_prefix(difference) + _clock(absi(difference))


func _sign_prefix(value: int) -> String:
	if value == 0:
		return ""
	return "−" if value < 0 else "+"


func _centiseconds(ticks: int) -> int:
	return roundi(ticks * 100.0 / TICKS_PER_SECOND)


func _clock(value: int) -> String:
	@warning_ignore("integer_division")
	return "%02d:%02d,%02d" % [value / 6000, value / 100 % 60, value % 100]


func _present_amounts(gold: int, experience: int) -> void:
	%Amounts.visible = gold > 0 or experience > 0
	%Coins.visible = gold > 0
	%ExperienceAmount.visible = experience > 0
	%Gold.text = "Золото  +%d" % gold if gold > 0 else ""
	%Experience.text = "Опыт  +%d" % experience if experience > 0 else ""


func _present_weapon(weapon: Dictionary) -> void:
	var has_weapon := not weapon.is_empty()
	%Weapon.visible = has_weapon
	_equipment.visible = has_weapon
	_equipment.disabled = not has_weapon
	if not has_weapon:
		return
	%WeaponName.text = weapon["name"]
	%WeaponName.tooltip_text = weapon["name"]
	%Damage.text = "Урон  %d" % weapon["damage"]
	var change: int = weapon["delta"]
	%Delta.text = _sign_prefix(change) + str(absi(change))
	%Delta.modulate = MUTED
	if change != 0:
		%Delta.modulate = GAIN if change > 0 else LOSS


func _arrange_actions() -> void:
	var buttons: Array[Button] = [_home, _retry]
	if _equipment.visible:
		buttons.append(_equipment)
	_retry.theme_type_variation = &"" if _equipment.visible else &"Primary"
	for i in buttons.size():
		var button := buttons[i]
		button.focus_previous = button.get_path_to(buttons[i - 1])
		button.focus_next = button.get_path_to(buttons[(i + 1) % buttons.size()])
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next
		button.focus_neighbor_top = NodePath(".")
		button.focus_neighbor_bottom = NodePath(".")


func _focus_action() -> void:
	if is_visible_in_tree():
		var action := _equipment if _equipment.visible else _retry
		action.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		home_requested.emit()
