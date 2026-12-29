extends SceneTree

const Yard := preload("res://places/a/yard.gd")
var errors := preload("res://verification/desktop_entry.gd").Errors.new()


class Trace extends Yard:
	var bag := false
	var board := ""
	var bench := false

	func _draw() -> void:
		bag = false
		board = ""
		bench = false
		super()

	func _training_bag(shade: Color) -> void:
		bag = true
		super(shade)

	func _founder_board(shade: Color) -> void:
		board = _chalk
		super(shade)

	func _finishing_bench(shade: Color, day: float) -> void:
		bench = true
		super(shade, day)


func _initialize() -> void:
	OS.add_logger(errors)
	_run.call_deferred()


func _finalize() -> void:
	OS.remove_logger(errors)


func _frame() -> void:
	# Даём пройти отрисовке, даже если стойка больше не запросила обновление.
	await process_frame
	await process_frame


func _run() -> void:
	var yard := Trace.new()
	root.add_child(yard)
	yard.workshop = true
	for role: String in Yard.CHALK:
		yard.configure(false, true, true, role)
		yard.set_environment(0.6, Vector3(1,0,1))
		await _frame()
		if not yard.bag or yard.board != role or not yard.bench:
			push_error("При смене знака на доске мешок и станок должны остаться на месте")
	yard.configure(false, true, false, "swordsman")
	yard.set_environment(1.8, Vector3(0,1,-1))
	await _frame()
	if yard.bag or yard.board != "swordsman" or not yard.bench:
		push_error("Без мешка должны остаться доска и станок")
	yard.workshop = false
	yard.configure(false, true, true)
	await _frame()
	if not yard.bag or not yard.board.is_empty() or yard.bench:
		push_error("Без знака и мастерской должен остаться только мешок")
	yard.configure(false, false, true, "swordsman")
	await _frame()
	if yard.bag or not yard.board.is_empty():
		push_error("Вместе со стойкой должны исчезнуть мешок и доска")
	yard.free()
	if not errors.failed:
		print("GL_YARD_TRAINING_PROPS_OK")
	quit(1 if errors.failed else 0)
