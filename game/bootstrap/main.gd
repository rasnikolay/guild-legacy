extends Node

# Entry point for the technical build. Gameplay starts in a separate scene at R01.
func _ready() -> void:
	if not ClassDB.class_exists(&"GuildRuntime"):
		push_error("Missing native library. Run tools/engine.py prepare.")
		get_tree().quit(1)
		return

	if "--verify-foundation" in OS.get_cmdline_user_args():
		await _verify_foundation()
		return

	var label := Label.new()
	label.text = "Наследие гильдии\nТехническая сборка · Godot + Rust"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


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
