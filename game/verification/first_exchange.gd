extends SceneTree

# Same inputs and time limit as crates/core/examples/first_exchange.rs.
const TICK_LIMIT := 360
const STARTING_DAMAGE := 3


func _initialize() -> void:
	if not ClassDB.class_exists(&"GuildBattle"):
		push_error("Missing GuildBattle. Run python3 tools/engine.py prepare.")
		quit(1)
		return

	var traces := {}
	for speed in [1, 2, 4]:
		var trace := _exchange(speed)
		if trace.is_empty():
			push_error("Invalid exchange at %dx" % speed)
			quit(1)
			return
		traces[str(speed)] = trace
	print("GL_EXCHANGE ", JSON.stringify(traces))
	quit(0)


func _exchange(speed: int) -> Array:
	var battle = ClassDB.instantiate(&"GuildBattle")
	var enemies := [{"id": 1, "hp": 2, "damage": 1}, {"id": 2, "hp": 2, "damage": 1}]
	if not battle.configure(10, STARTING_DAMAGE, enemies):
		return []
	if not battle.pulse(0).is_empty() or not battle.select_target(2):
		return []
	if not battle.pulse(0).is_empty():
		return []

	var trace := []
	var finished := false
	# Keep pulsing after the outcome to catch late or repeated events.
	for start in range(0, TICK_LIMIT, speed):
		for event in battle.pulse(speed):
			if finished or event.tick < start or event.tick >= start + speed:
				return []
			if event.kind == "contact":
				# target_id still names the enemy when the hero takes damage.
				event["recipient"] = "hero" if event.attack == "counter" else "enemy:%d" % event.target_id
			finished = event.kind == "finished"
			trace.append(event)
	return trace if finished else []
