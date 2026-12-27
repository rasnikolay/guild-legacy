extends Node

var profile_root := ""
var start_muted := false
var _home
var _route
var _ambience
var _muted := false


func _ready() -> void:
	if not ClassDB.class_exists(&"GuildRuntime"):
		push_error("Missing native library. Run tools/engine.py prepare.")
		get_tree().quit(1)
		return

	if "--verify-foundation" in OS.get_cmdline_user_args():
		await _verify_foundation()
		return

	_home = preload("res://features/home/home.tscn").instantiate()
	_ambience = preload("res://features/ambience/ambience.gd").new()
	add_child(_ambience)
	_set_muted(start_muted)
	_ambience.set_place("home")
	if not profile_root.is_empty():
		_home.profile_root = profile_root
	_home.battle_requested.connect(_enter_route)
	_home.equipment_changed.connect(_ambience.equipped)
	_home.get_node("%Mute").toggled.connect(_set_muted)
	add_child(_home)
	get_tree().auto_accept_quit = false
	get_tree().root.close_requested.connect(_close, CONNECT_ONE_SHOT)


func _close() -> void:
	# Даём аудиопотоку завершить воспроизведение до выгрузки ресурсов.
	_ambience.set_muted(true)
	_home.process_mode = Node.PROCESS_MODE_DISABLED
	if _route != null:
		_route.queue_free()
	await get_tree().create_timer(0.12, true, false, true).timeout
	get_tree().quit()


func _set_muted(value: bool) -> void:
	_muted = value
	_ambience.set_muted(value)
	_home.get_node("%Mute").set_pressed_no_signal(value)


func _enter_route(profiles, state: Dictionary) -> void:
	if _route != null:
		return
	_home.hide()
	_route = preload("res://features/battle/route.gd").new()
	_route.returned.connect(_return_home, CONNECT_ONE_SHOT)
	add_child(_route)
	_ambience.set_place("dungeon")
	_route.connect_audio(_ambience, _muted, _set_muted)
	_route.begin(profiles, state)


func _return_home(state: Dictionary, gear: bool, error: String) -> void:
	_route.queue_free()
	_route = null
	_ambience.set_paused(false)
	_ambience.set_place("home")
	_home.resume_after_battle(state, gear, error)


func _verify_foundation() -> void:
	for speed in [1, 2, 4]:
		var encounter = ClassDB.instantiate(&"GuildRuntime")
		var trace := PackedStringArray()
		for order in [1, 2]:
			encounter.probe_issue(order)
			await get_tree().physics_frame
			if not encounter.probe_pulse(0).is_empty():
				push_error("Pause advanced the encounter")
				get_tree().quit(2)
				return
			for i in range(0, 4, speed):
				await get_tree().physics_frame
				var events: PackedStringArray = encounter.probe_pulse(speed)
				if events.size() != speed:
					push_error("Unexpected event count")
					get_tree().quit(3)
					return
				trace.append_array(events)
		print("GL_TRACE ", speed, " ", ",".join(trace))
	get_tree().quit(0)
